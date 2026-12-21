"""Uji adaptor provider v3.0.0: konversi pesan Anthropic/Gemini + stream tiruan.

Jalankan: /root/myosa-app/backend/.venv/bin/python uji_v300_provider.py
Tidak memanggil API berbayar: server tiruan httpx dipakai untuk streaming.
"""
import asyncio
import json
import sys

sys.path.insert(0, "/root/myosa-app/backend")
import httpx
import providers

ok_all = True


def cek(nama, ok, detail=""):
    global ok_all
    ok_all = ok_all and ok
    print(("ok   " if ok else "FAIL ") + nama + ((" — " + str(detail)) if detail else ""))


# ---------------- konversi pesan
msgs = [
    {"role": "system", "content": "sys"},
    {"role": "user", "content": "halo"},
    {"role": "assistant", "content": "", "tool_calls": [
        {"id": "t1", "type": "function",
         "function": {"name": "ls", "arguments": "{\"path\":\".\"}"}}]},
    {"role": "tool", "tool_call_id": "t1", "content": "isi"},
    {"role": "user", "content": "lanjut"},
]
a = providers.to_anthropic_messages(msgs, "sys")
roles = [m["role"] for m in a]
cek("anthropic: user->assistant->user", roles == ["user", "assistant", "user"], roles)
cek("anthropic: tool_use masuk",
    any(b.get("type") == "tool_use" for b in a[1]["content"]))
cek("anthropic: tool_result masuk",
    any(b.get("type") == "tool_result" for b in a[2]["content"]))
cek("anthropic: user berurutan digabung", len(a) == 3, len(a))

g = providers.to_gemini_contents(msgs)
cek("gemini: model berisi functionCall",
    any("functionCall" in p for p in g[1]["parts"]))
cek("gemini: functionResponse ada", any("functionResponse" in p for p in g[2]["parts"]))

tools = [{"type": "function", "function": {"name": "ls", "description": "d",
                                           "parameters": {"type": "object",
                                                          "properties": {}}}}]
cek("anthropic: skema tool -> input_schema",
    providers.to_anthropic_tools(tools)[0]["input_schema"]["type"] == "object")
cek("gemini: skema tool -> functionDeclarations",
    "functionDeclarations" in providers.to_gemini_tools(tools)[0])


# ---------------- stream tiruan
class FakeResp:
    def __init__(self, lines, status=200):
        self.lines = lines
        self.status_code = status

    async def aread(self):
        return b""

    async def aiter_lines(self):
        for ln in self.lines:
            yield ln

    async def __aenter__(self):
        return self

    async def __aexit__(self, *a):
        return False


class FakeClient:
    lines = []

    def __init__(self, *a, **k):
        pass

    def stream(self, *a, **k):
        return FakeResp(FakeClient.lines)

    async def __aenter__(self):
        return self

    async def __aexit__(self, *a):
        return False


async def run_stream(kind, lines, prov):
    FakeClient.lines = lines
    old = httpx.AsyncClient
    httpx.AsyncClient = FakeClient
    out = []
    try:
        async for ev in providers.stream(prov, [{"role": "user", "content": "hi"}],
                                          "sys", tools, "m"):
            out.append(ev)
    finally:
        httpx.AsyncClient = old
    return out


async def main():
    ant_lines = [
        'data: {"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}',
        'data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Halo "}}',
        'data: {"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":"pikir"}}',
        'data: {"type":"content_block_start","index":1,"content_block":{"type":"tool_use","id":"tu1","name":"ls"}}',
        'data: {"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"{\\"path\\":\\".\\"}"}}',
        'data: {"type":"message_stop"}',
    ]
    ev = await run_stream("anthropic", ant_lines,
                          {"kind": "anthropic", "api_key": "x", "base_url": "https://api.anthropic.com"})
    text = "".join(e.get("text", "") for e in ev if e["type"] == "delta")
    calls = [c for e in ev if e["type"] == "tool_calls" for c in e["calls"]]
    cek("anthropic stream: teks terkumpul", text == "Halo ", text)
    cek("anthropic stream: thinking diteruskan",
        any(e["type"] == "thinking" for e in ev))
    cek("anthropic stream: tool_call terdeteksi",
        calls and calls[0]["name"] == "ls" and json.loads(calls[0]["args"]) == {"path": "."}, calls)

    gem_lines = [
        'data: {"candidates":[{"content":{"parts":[{"text":"Hai "}]}}]}',
        'data: {"candidates":[{"content":{"parts":[{"functionCall":{"name":"ls","args":{"path":"."}}}]}}]}',
    ]
    ev = await run_stream("gemini", gem_lines,
                          {"kind": "gemini", "api_key": "x",
                           "base_url": "https://generativelanguage.googleapis.com/v1beta"})
    text = "".join(e.get("text", "") for e in ev if e["type"] == "delta")
    calls = [c for e in ev if e["type"] == "tool_calls" for c in e["calls"]]
    cek("gemini stream: teks", text == "Hai ", text)
    cek("gemini stream: functionCall -> tool_calls",
        calls and calls[0]["name"] == "ls", calls)

    # error HTTP -> event error, bukan crash
    ev = await run_stream("anthropic", [], {"kind": "anthropic", "api_key": "x"})
    cek("stream selalu diakhiri done", any(e["type"] == "done" for e in ev))

    print("\nSEMUA LULUS" if ok_all else "\nADA YANG GAGAL")
    return 0 if ok_all else 1


if __name__ == "__main__":
    sys.exit(asyncio.run(main()))
