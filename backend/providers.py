"""
providers.py - adaptor multi-provider untuk Myosa App.

Backend dulu hanya bicara OpenAI-compatible (AsyncOpenAI). Modul ini
menambahkan dukungan native untuk:

    * Anthropic  (POST {base}/v1/messages, header x-api-key + anthropic-version)
    * Google Gemini (POST {base}/models/{model}:streamGenerateContent?alt=sse)
    * OpenAI-compatible (OpenRouter, Groq, DeepSeek, Together, Ollama, LM Studio, ...)

Semua adaptor menghasilkan event yang sama seperti engine.run_turn harapkan:

    {"type": "delta", "text": ...}
    {"type": "thinking", "text": ...}
    {"type": "tool_calls", "calls": [{"id","name","args"}]}
    {"type": "error", "message": ...}
    {"type": "done", "finish": ...}

Sehingga engine tidak perlu tahu provider mana yang dipakai.

Deteksi jenis provider:
    1. field "kind" di config provider ("anthropic" | "gemini" | "openai")
    2. kalau kosong/auto: dari base_url dan nama model (claude -> anthropic,
       gemini -> gemini, selain itu openai-compatible).
"""
from __future__ import annotations

import json
import os
import re
from typing import Any, AsyncIterator

import httpx

ANTHROPIC_VERSION = "2023-06-01"
DEFAULT_BASE = {
    "anthropic": "https://api.anthropic.com",
    "gemini": "https://generativelanguage.googleapis.com/v1beta",
    "openai": "https://api.openai.com/v1",
}

# Preset provider yang dikenali (dipakai UI & deteksi otomatis).
PRESETS: list[dict[str, str]] = [
    {"name": "Anthropic", "kind": "anthropic", "base_url": "https://api.anthropic.com",
     "model": "claude-sonnet-4-5"},
    {"name": "OpenAI", "kind": "openai", "base_url": "https://api.openai.com/v1",
     "model": "gpt-4.1"},
    {"name": "Google Gemini", "kind": "gemini",
     "base_url": "https://generativelanguage.googleapis.com/v1beta", "model": "gemini-2.5-pro"},
    {"name": "OpenRouter", "kind": "openai", "base_url": "https://openrouter.ai/api/v1",
     "model": "anthropic/claude-sonnet-4.5"},
    {"name": "Groq", "kind": "openai", "base_url": "https://api.groq.com/openai/v1",
     "model": "llama-3.3-70b-versatile"},
    {"name": "DeepSeek", "kind": "openai", "base_url": "https://api.deepseek.com/v1",
     "model": "deepseek-chat"},
    {"name": "Together", "kind": "openai", "base_url": "https://api.together.xyz/v1",
     "model": "meta-llama/Llama-3.3-70B-Instruct-Turbo"},
    {"name": "xAI Grok", "kind": "openai", "base_url": "https://api.x.ai/v1",
     "model": "grok-3"},
    {"name": "Mistral", "kind": "openai", "base_url": "https://api.mistral.ai/v1",
     "model": "mistral-large-latest"},
    {"name": "Ollama (lokal)", "kind": "openai", "base_url": "http://127.0.0.1:11434/v1",
     "model": "llama3.2"},
    {"name": "LM Studio (lokal)", "kind": "openai", "base_url": "http://127.0.0.1:1234/v1",
     "model": "local-model"},
    {"name": "Responses API (relay)", "kind": "responses", "base_url": "", "model": ""},
    {"name": "Custom", "kind": "openai", "base_url": "", "model": ""},
]



# ------------------------------------------------------------------ Responses API
# Sebagian provider (terutama relay China) mematikan /v1/chat/completions dan
# hanya melayani /v1/responses (OpenAI Responses API, dipakai Codex CLI).
# Adaptor ini memetakan riwayat + tool ke bentuk Responses dan membaca event
# SSE-nya (response.output_text.delta, response.function_call_arguments.delta,
# response.reasoning_summary_text.delta, response.output_item.done).

def to_responses_input(messages: list[dict]) -> list[dict]:
    """Konversi riwayat OpenAI chat ke item 'input' Responses API."""
    items: list[dict] = []
    for m in messages:
        role = m.get("role")
        if role == "system":
            continue
        if role == "user":
            content = m.get("content")
            imgs = _images_of(content)
            text = _text_of(content)
            parts: list[dict] = []
            if text:
                parts.append({"type": "input_text", "text": text})
            for i in imgs:
                parts.append({"type": "input_image",
                              "image_url": f"data:{i['media_type']};base64,{i['data']}"})
            items.append({"role": "user", "content": parts or text})
        elif role == "assistant":
            if (m.get("content") or "").strip():
                items.append({"role": "assistant", "content": _text_of(m.get("content"))})
            for tc in (m.get("tool_calls") or []):
                fn = tc.get("function") or {}
                items.append({"type": "function_call", "call_id": tc.get("id") or "call_0",
                              "name": fn.get("name") or "",
                              "arguments": fn.get("arguments") or "{}"})
        elif role == "tool":
            items.append({"type": "function_call_output",
                          "call_id": m.get("tool_call_id") or "",
                          "output": _text_of(m.get("content"))})
    return items


def to_responses_tools(tools: list[dict]) -> list[dict]:
    out = []
    for t in tools:
        fn = t.get("function") or {}
        out.append({"type": "function", "name": fn.get("name"),
                    "description": fn.get("description") or "",
                    "parameters": fn.get("parameters") or {"type": "object", "properties": {}}})
    return out


async def stream_responses(prov: dict, messages: list[dict], system: str,
                           tools: list[dict], model: str) -> AsyncIterator[dict]:
    base = (prov.get("base_url") or DEFAULT_BASE["openai"]).rstrip("/")
    url = f"{base}/responses"
    body: dict[str, Any] = {
        "model": model,
        "input": to_responses_input(messages),
        "stream": True,
    }
    if system:
        body["instructions"] = system
    if tools:
        body["tools"] = to_responses_tools(tools)

    calls: dict[int, dict] = {}
    text = ""
    try:
        async with httpx.AsyncClient(timeout=httpx.Timeout(600.0, connect=20.0)) as cl:
            async with cl.stream("POST", url, json=body,
                                 headers={"Authorization": f"Bearer {prov.get('api_key') or ''}",
                                          "Content-Type": "application/json"}) as r:
                if r.status_code >= 400:
                    err = (await r.aread()).decode("utf-8", "replace")[:500]
                    yield {"type": "error",
                           "message": f"Responses API HTTP {r.status_code}: {err}"}
                    return
                async for line in r.aiter_lines():
                    if not line.startswith("data:"):
                        continue
                    raw = line[5:].strip()
                    if not raw or raw == "[DONE]":
                        continue
                    try:
                        ev = json.loads(raw)
                    except Exception:
                        continue
                    kind = ev.get("type") or ""
                    if kind == "response.output_text.delta":
                        d = ev.get("delta") or ""
                        text += d
                        yield {"type": "delta", "text": d}
                    elif kind == "response.reasoning_summary_text.delta" or kind == "response.reasoning_text.delta":
                        yield {"type": "thinking", "text": ev.get("delta") or ""}
                    elif kind == "response.output_item.added":
                        item = ev.get("item") or {}
                        if item.get("type") == "function_call":
                            idx = int(ev.get("output_index") or len(calls))
                            calls[idx] = {"id": item.get("call_id") or item.get("id") or f"call_{idx}",
                                          "name": item.get("name") or "", "args": ""}
                    elif kind == "response.function_call_arguments.delta":
                        idx = int(ev.get("output_index") or 0)
                        cur = calls.setdefault(idx, {"id": f"call_{idx}", "name": "", "args": ""})
                        cur["args"] += ev.get("delta") or ""
                    elif kind == "response.output_item.done":
                        item = ev.get("item") or {}
                        if item.get("type") == "function_call":
                            idx = int(ev.get("output_index") or 0)
                            cur = calls.setdefault(idx, {"id": item.get("call_id") or f"call_{idx}",
                                                         "name": item.get("name") or "", "args": ""})
                            if item.get("arguments"):
                                cur["args"] = item.get("arguments")
                    elif kind in ("response.failed", "response.error"):
                        err = ev.get("error") or (ev.get("response") or {}).get("error") or ev
                        yield {"type": "error", "message": f"Responses API: {str(err)[:300]}"}
                        return
                    elif kind == "response.completed":
                        resp = ev.get("response") or {}
                        u = resp.get("usage") or {}
                        if u:
                            yield {"type": "usage",
                                   "in": int(u.get("input_tokens") or 0),
                                   "out": int(u.get("output_tokens") or 0)}
                        break
    except Exception as e:  # noqa: BLE001
        yield {"type": "error", "message": f"{type(e).__name__}: {e}"}
        return

    if calls:
        yield {"type": "tool_calls", "calls": [calls[i] for i in sorted(calls)]}
    yield {"type": "done", "finish": "stop"}


def kind_is_responses(prov: dict) -> bool:
    return (prov.get("kind") or "").strip().lower() in ("responses", "openai-responses")


def detect_kind(prov: dict) -> str:
    """Tentukan jenis provider dari config (kind eksplisit atau tebakan cerdas)."""
    kind = (prov.get("kind") or "").strip().lower()
    if kind in ("responses", "openai-responses"):
        return "responses"
    if kind in ("anthropic", "gemini", "openai"):
        return kind
    base = (prov.get("base_url") or "").lower()
    model = (prov.get("model") or "").lower()
    name = (prov.get("name") or "").lower()
    if "anthropic.com" in base or "claude" in model or "anthropic" in name:
        return "anthropic"
    if "generativelanguage" in base or "gemini" in model or "googleapis.com/v1beta" in base:
        return "gemini"
    return "openai"


# ------------------------------------------------------------------ konversi pesan

def _text_of(content: Any) -> str:
    """Ambil teks dari content (string atau list bagian multimodal)."""
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        out = []
        for part in content:
            if isinstance(part, dict):
                if part.get("type") == "text":
                    out.append(part.get("text") or "")
                elif part.get("type") == "image_url":
                    out.append("[gambar]")
        return "\n".join(x for x in out if x)
    return str(content or "")


def _images_of(content: Any) -> list[dict]:
    """Ambil bagian gambar (data URI base64) dari content multimodal OpenAI."""
    out = []
    if isinstance(content, list):
        for part in content:
            if isinstance(part, dict) and part.get("type") == "image_url":
                url = (part.get("image_url") or {}).get("url") or ""
                m = re.match(r"data:([^;]+);base64,(.*)", url, re.S)
                if m:
                    out.append({"media_type": m.group(1), "data": m.group(2)})
    return out


def to_anthropic_messages(messages: list[dict], system: str) -> list[dict]:
    """Konversi riwayat OpenAI-style ke format Anthropic Messages API."""
    out: list[dict] = []
    for m in messages:
        role = m.get("role")
        if role == "system":
            continue
        if role == "user":
            content = m.get("content")
            imgs = _images_of(content)
            text = _text_of(content)
            if imgs:
                blocks: list[dict] = [
                    {"type": "image", "source": {"type": "base64",
                                                 "media_type": i["media_type"],
                                                 "data": i["data"]}} for i in imgs]
                if text:
                    blocks.append({"type": "text", "text": text})
                out.append({"role": "user", "content": blocks})
            else:
                out.append({"role": "user", "content": text})
        elif role == "assistant":
            blocks = []
            if (m.get("content") or "").strip():
                blocks.append({"type": "text", "text": _text_of(m.get("content"))})
            for tc in (m.get("tool_calls") or []):
                fn = tc.get("function") or {}
                try:
                    inp = json.loads(fn.get("arguments") or "{}")
                except Exception:
                    inp = {}
                blocks.append({"type": "tool_use", "id": tc.get("id") or "toolu_0",
                               "name": fn.get("name") or "", "input": inp})
            if blocks:
                out.append({"role": "assistant", "content": blocks})
        elif role == "tool":
            out.append({"role": "user", "content": [{
                "type": "tool_result",
                "tool_use_id": m.get("tool_call_id") or "",
                "content": _text_of(m.get("content")),
            }]})
    # Anthropic menolak dua pesan user berurutan -> gabung.
    merged: list[dict] = []
    for m in out:
        if merged and merged[-1]["role"] == m["role"] == "user":
            a, b = merged[-1]["content"], m["content"]
            if isinstance(a, str):
                a = [{"type": "text", "text": a}]
            if isinstance(b, str):
                b = [{"type": "text", "text": b}]
            merged[-1]["content"] = a + b
        else:
            merged.append(m)
    return merged


def to_anthropic_tools(tools: list[dict]) -> list[dict]:
    out = []
    for t in tools:
        fn = t.get("function") or {}
        out.append({
            "name": fn.get("name"),
            "description": fn.get("description") or "",
            "input_schema": fn.get("parameters") or {"type": "object", "properties": {}},
        })
    return out


def to_gemini_contents(messages: list[dict]) -> list[dict]:
    """Konversi riwayat ke format Gemini generateContent."""
    out: list[dict] = []
    for m in messages:
        role = m.get("role")
        if role == "system":
            continue
        if role == "user":
            parts = [{"text": _text_of(m.get("content"))}]
            for i in _images_of(m.get("content")):
                parts.append({"inline_data": {"mime_type": i["media_type"], "data": i["data"]}})
            out.append({"role": "user", "parts": parts})
        elif role == "assistant":
            parts = []
            if (m.get("content") or "").strip():
                parts.append({"text": _text_of(m.get("content"))})
            for tc in (m.get("tool_calls") or []):
                fn = tc.get("function") or {}
                try:
                    args = json.loads(fn.get("arguments") or "{}")
                except Exception:
                    args = {}
                parts.append({"functionCall": {"name": fn.get("name"), "args": args}})
            if parts:
                out.append({"role": "model", "parts": parts})
        elif role == "tool":
            out.append({"role": "user", "parts": [{"functionResponse": {
                "name": m.get("name") or "tool",
                "response": {"result": _text_of(m.get("content"))}}}]})
    return out


def to_gemini_tools(tools: list[dict]) -> list[dict]:
    decls = []
    for t in tools:
        fn = t.get("function") or {}
        decls.append({
            "name": fn.get("name"),
            "description": fn.get("description") or "",
            "parameters": fn.get("parameters") or {"type": "object", "properties": {}},
        })
    return [{"functionDeclarations": decls}]


# ------------------------------------------------------------------ streaming

async def stream_anthropic(prov: dict, messages: list[dict], system: str,
                           tools: list[dict], model: str) -> AsyncIterator[dict]:
    base = (prov.get("base_url") or DEFAULT_BASE["anthropic"]).rstrip("/")
    if base.endswith("/v1"):
        base = base[:-3]
    url = f"{base}/v1/messages"
    headers = {
        "x-api-key": prov.get("api_key") or "",
        "anthropic-version": ANTHROPIC_VERSION,
        "content-type": "application/json",
    }
    body: dict[str, Any] = {
        "model": model,
        "max_tokens": int(prov.get("max_tokens") or 8192),
        "messages": to_anthropic_messages(messages, system),
        "stream": True,
    }
    if system:
        body["system"] = system
    if tools:
        body["tools"] = to_anthropic_tools(tools)

    calls: dict[int, dict] = {}
    try:
        async with httpx.AsyncClient(timeout=httpx.Timeout(600.0, connect=20.0)) as cl:
            async with cl.stream("POST", url, headers=headers, json=body) as r:
                if r.status_code >= 400:
                    err = (await r.aread()).decode("utf-8", "replace")[:500]
                    yield {"type": "error", "message": f"Anthropic HTTP {r.status_code}: {err}"}
                    return
                async for line in r.aiter_lines():
                    if not line.startswith("data:"):
                        continue
                    raw = line[5:].strip()
                    if not raw or raw == "[DONE]":
                        continue
                    try:
                        ev = json.loads(raw)
                    except Exception:
                        continue
                    kind = ev.get("type")
                    if kind == "content_block_start":
                        cb = ev.get("content_block") or {}
                        if cb.get("type") == "tool_use":
                            idx = int(ev.get("index") or 0)
                            calls[idx] = {"id": cb.get("id") or f"toolu_{idx}",
                                          "name": cb.get("name") or "", "args": ""}
                    elif kind == "content_block_delta":
                        d = ev.get("delta") or {}
                        if d.get("type") == "text_delta":
                            yield {"type": "delta", "text": d.get("text") or ""}
                        elif d.get("type") == "thinking_delta":
                            yield {"type": "thinking", "text": d.get("thinking") or ""}
                        elif d.get("type") == "input_json_delta":
                            idx = int(ev.get("index") or 0)
                            cur = calls.setdefault(idx, {"id": f"toolu_{idx}", "name": "", "args": ""})
                            cur["args"] += d.get("partial_json") or ""
                    elif kind == "message_start":
                        u = (ev.get("message") or {}).get("usage") or {}
                        if u.get("input_tokens") or u.get("output_tokens"):
                            yield {"type": "usage", "in": int(u.get("input_tokens") or 0),
                                   "out": int(u.get("output_tokens") or 0)}
                    elif kind == "message_delta":
                        u = ev.get("usage") or {}
                        if u.get("output_tokens") or u.get("input_tokens"):
                            yield {"type": "usage", "in": int(u.get("input_tokens") or 0),
                                   "out": int(u.get("output_tokens") or 0)}
                    elif kind == "message_stop":
                        break
    except Exception as e:  # noqa: BLE001
        yield {"type": "error", "message": f"{type(e).__name__}: {e}"}
        return

    if calls:
        yield {"type": "tool_calls", "calls": [calls[i] for i in sorted(calls)]}
    yield {"type": "done", "finish": "stop"}


async def stream_gemini(prov: dict, messages: list[dict], system: str,
                        tools: list[dict], model: str) -> AsyncIterator[dict]:
    base = (prov.get("base_url") or DEFAULT_BASE["gemini"]).rstrip("/")
    key = prov.get("api_key") or ""
    url = f"{base}/models/{model}:streamGenerateContent?alt=sse&key={key}"
    body: dict[str, Any] = {"contents": to_gemini_contents(messages)}
    if system:
        body["systemInstruction"] = {"parts": [{"text": system}]}
    if tools:
        body["tools"] = to_gemini_tools(tools)

    calls: list[dict] = []
    try:
        async with httpx.AsyncClient(timeout=httpx.Timeout(600.0, connect=20.0)) as cl:
            async with cl.stream("POST", url, json=body) as r:
                if r.status_code >= 400:
                    err = (await r.aread()).decode("utf-8", "replace")[:500]
                    yield {"type": "error", "message": f"Gemini HTTP {r.status_code}: {err}"}
                    return
                async for line in r.aiter_lines():
                    if not line.startswith("data:"):
                        continue
                    raw = line[5:].strip()
                    if not raw or raw == "[DONE]":
                        continue
                    try:
                        ev = json.loads(raw)
                    except Exception:
                        continue
                    um = ev.get("usageMetadata") or {}
                    if um:
                        yield {"type": "usage",
                               "in": int(um.get("promptTokenCount") or 0),
                               "out": int(um.get("candidatesTokenCount") or 0)}
                    for cand in ev.get("candidates") or []:
                        for part in (cand.get("content") or {}).get("parts") or []:
                            if part.get("text"):
                                yield {"type": "delta", "text": part["text"]}
                            if part.get("thought"):
                                yield {"type": "thinking", "text": part["text"]}
                            fc = part.get("functionCall")
                            if fc:
                                calls.append({
                                    "id": f"gem_{len(calls)}",
                                    "name": fc.get("name") or "",
                                    "args": json.dumps(fc.get("args") or {}),
                                })
    except Exception as e:  # noqa: BLE001
        yield {"type": "error", "message": f"{type(e).__name__}: {e}"}
        return

    if calls:
        yield {"type": "tool_calls", "calls": calls}
    yield {"type": "done", "finish": "stop"}


async def stream_openai(prov: dict, messages: list[dict], system: str,
                        tools: list[dict], model: str) -> AsyncIterator[dict]:
    """OpenAI-compatible (dipakai AsyncOpenAI dari server.py lewat objek client)."""
    from openai import AsyncOpenAI  # impor lokal: modul ini tetap bisa dipakai tanpa openai

    base = (prov.get("base_url") or DEFAULT_BASE["openai"]).rstrip("/")
    client = AsyncOpenAI(api_key=prov.get("api_key") or "", base_url=base)
    calls: dict[int, dict] = {}
    try:
        kwargs = dict(model=model,
                      messages=[{"role": "system", "content": system}] + messages,
                      tools=tools or None, stream=True)
        try:
            stream = await client.chat.completions.create(
                **kwargs, stream_options={"include_usage": True})
        except Exception:
            # sebagian provider menolak stream_options -> coba tanpa itu
            stream = await client.chat.completions.create(**kwargs)
        async for ch in stream:
            u = getattr(ch, "usage", None)
            if u is not None:
                yield {"type": "usage",
                       "in": int(getattr(u, "prompt_tokens", 0) or 0),
                       "out": int(getattr(u, "completion_tokens", 0) or 0)}
            if not ch.choices:
                continue
            d = ch.choices[0].delta
            if d is None:
                continue
            r = getattr(d, "reasoning_content", None)
            if r:
                yield {"type": "thinking", "text": r}
            if d.content:
                yield {"type": "delta", "text": d.content}
            for tc in (d.tool_calls or []):
                cur = calls.setdefault(tc.index, {"id": "", "name": "", "args": ""})
                if tc.id:
                    cur["id"] = tc.id
                if tc.function:
                    cur["name"] = tc.function.name or cur["name"]
                    cur["args"] += tc.function.arguments or ""
    except Exception as e:  # noqa: BLE001
        yield {"type": "error", "message": f"{type(e).__name__}: {e}"}
        return

    if calls:
        yield {"type": "tool_calls", "calls": [calls[i] for i in sorted(calls)]}
    yield {"type": "done", "finish": "stop"}


async def stream(prov: dict, messages: list[dict], system: str,
                 tools: list[dict], model: str) -> AsyncIterator[dict]:
    """Pilih adaptor sesuai jenis provider lalu stream event seragam."""
    kind = detect_kind(prov)
    if kind == "responses":
        async for ev in stream_responses(prov, messages, system, tools, model):
            yield ev
    elif kind == "anthropic":
        async for ev in stream_anthropic(prov, messages, system, tools, model):
            yield ev
    elif kind == "gemini":
        async for ev in stream_gemini(prov, messages, system, tools, model):
            yield ev
    else:
        async for ev in stream_openai(prov, messages, system, tools, model):
            yield ev


# ------------------------------------------------------------------ daftar model

async def list_models(prov: dict) -> list[dict]:
    kind = detect_kind(prov)
    key = prov.get("api_key") or ""
    base = (prov.get("base_url") or DEFAULT_BASE.get(kind, DEFAULT_BASE["openai"])).rstrip("/")
    out: list[dict] = []
    try:
        async with httpx.AsyncClient(timeout=httpx.Timeout(60.0, connect=10.0)) as cl:
            if kind == "anthropic":
                if base.endswith("/v1"):
                    base = base[:-3]
                r = await cl.get(f"{base}/v1/models?limit=100",
                                 headers={"x-api-key": key, "anthropic-version": ANTHROPIC_VERSION})
                r.raise_for_status()
                for m in r.json().get("data") or []:
                    out.append({"id": m.get("id") or "", "kind": kind})
            elif kind == "gemini":
                r = await cl.get(f"{base}/models?key={key}&pageSize=100")
                r.raise_for_status()
                for m in r.json().get("models") or []:
                    mid = (m.get("name") or "").replace("models/", "")
                    if mid:
                        out.append({"id": mid, "kind": kind})
            else:
                r = await cl.get(f"{base}/models",
                                 headers={"Authorization": f"Bearer {key}"})
                r.raise_for_status()
                for m in r.json().get("data") or []:
                    mid = m.get("id") or ""
                    if mid and "embedding" not in mid.lower():
                        out.append({"id": mid, "kind": kind})
    except Exception as e:  # noqa: BLE001
        raise RuntimeError(f"{type(e).__name__}: {e}") from e
    out = [m for m in out if m["id"]]
    out.sort(key=lambda m: m["id"])
    return out



# ------------------------------------------------------------------ cek model hidup/mati

async def ping_model(prov: dict, model: str, timeout: float = 20.0) -> dict:
    """Uji cepat satu model: hidup (bisa menjawab) atau mati (gagal).

    Kembalikan {"model", "ok", "status", "latency_ms", "error"}.
    Permintaan seminimal mungkin: max_tokens 1-8, tanpa tools.
    """
    import time as _t
    kind = detect_kind(prov)
    base = (prov.get("base_url") or DEFAULT_BASE.get(kind, DEFAULT_BASE["openai"])).rstrip("/")
    key = prov.get("api_key") or ""
    t0 = _t.time()
    status = 0
    err = ""
    try:
        async with httpx.AsyncClient(timeout=httpx.Timeout(timeout, connect=8.0)) as cl:
            if kind == "anthropic":
                b = base[:-3] if base.endswith("/v1") else base
                r = await cl.post(f"{b}/v1/messages",
                                  headers={"x-api-key": key,
                                           "anthropic-version": ANTHROPIC_VERSION,
                                           "content-type": "application/json"},
                                  json={"model": model, "max_tokens": 4,
                                        "messages": [{"role": "user", "content": "hi"}]})
            elif kind == "gemini":
                r = await cl.post(f"{base}/models/{model}:generateContent?key={key}",
                                  json={"contents": [{"role": "user", "parts": [{"text": "hi"}]}],
                                        "generationConfig": {"maxOutputTokens": 4}})
            elif kind == "responses":
                r = await cl.post(f"{base}/responses",
                                  headers={"Authorization": f"Bearer {key}"},
                                  json={"model": model, "input": "hi", "max_output_tokens": 8})
            else:
                r = await cl.post(f"{base}/chat/completions",
                                  headers={"Authorization": f"Bearer {key}"},
                                  json={"model": model, "max_tokens": 4,
                                        "messages": [{"role": "user", "content": "hi"}]})
            status = r.status_code
            if status >= 400:
                err = r.text[:240]
    except Exception as e:  # noqa: BLE001
        err = f"{type(e).__name__}: {e}"
        status = status or 0
    ms = int((_t.time() - t0) * 1000)
    ok = (200 <= status < 300) and not err
    return {"model": model, "ok": ok, "status": status, "latency_ms": ms, "error": err}


def check_env() -> dict:
    """Laporan kecil untuk doctor: provider apa yang tersedia di lingkungan."""
    return {
        "anthropic": bool(os.environ.get("ANTHROPIC_API_KEY")),
        "gemini": bool(os.environ.get("GEMINI_API_KEY") or os.environ.get("GOOGLE_API_KEY")),
        "openai": bool(os.environ.get("OPENAI_API_KEY")),
    }
