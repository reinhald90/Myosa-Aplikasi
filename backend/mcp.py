"""
mcp.py - klien MCP (Model Context Protocol) untuk Myosa App.

Mendukung dua transport:
    * stdio : menjalankan server MCP sebagai subprocess, bicara JSON-RPC 2.0
              lewat stdin/stdout (baris per pesan). Cocok untuk server lokal
              seperti `npx -y @modelcontextprotocol/server-filesystem /root`.
    * http  : server MCP remote (Streamable HTTP / SSE) lewat POST JSON-RPC.

Server terdaftar disimpan di ~/.myosa-app/mcp.json:
    {"servers": [{"name": "fs", "transport": "stdio",
                  "command": "npx", "args": ["-y", "..."], "env": {},
                  "url": "", "headers": {}, "enabled": true}]}

Tool MCP yang ditemukan (tools/list) otomatis didaftarkan ke engine dengan
nama "mcp__<server>__<tool>" sehingga agent bisa memanggilnya seperti tool
biasa. Semua panggilan tool MCP tetap lewat gerbang izin engine.
"""
from __future__ import annotations

import asyncio
import json
import os
import shlex
import time
import uuid
from pathlib import Path
from typing import Any

CFG_DIR = Path(os.path.expanduser("~/.myosa-app"))
MCP_FILE = CFG_DIR / "mcp.json"
MCP_FILE.parent.mkdir(parents=True, exist_ok=True)

TIMEOUT = float(os.environ.get("MYOSA_MCP_TIMEOUT", "30") or 30)


# ------------------------------------------------------------------ penyimpanan

def load() -> dict:
    if MCP_FILE.exists():
        try:
            data = json.loads(MCP_FILE.read_text("utf-8"))
            if isinstance(data, dict):
                data.setdefault("servers", [])
                return data
        except Exception:
            pass
    return {"servers": []}


def save(data: dict) -> None:
    tmp = MCP_FILE.with_suffix(".tmp")
    tmp.write_text(json.dumps(data, indent=2), "utf-8")
    try:
        os.chmod(tmp, 0o600)
    except OSError:
        pass
    os.replace(tmp, MCP_FILE)


def list_servers() -> list[dict]:
    out = []
    for s in load().get("servers", []):
        row = dict(s)
        # jangan bocorkan header rahasia ke klien
        if row.get("headers"):
            row["headers"] = {k: ("***" if v else "") for k, v in row["headers"].items()}
        out.append(row)
    return out


def get_server(name: str) -> dict | None:
    for s in load().get("servers", []):
        if s.get("name") == name:
            return s
    return None


def add_server(cfg: dict) -> dict:
    name = (cfg.get("name") or "").strip()
    if not name or not re_ok(name):
        raise ValueError("nama server tidak valid (huruf, angka, - _ .)")
    transport = (cfg.get("transport") or "stdio").strip().lower()
    if transport not in ("stdio", "http"):
        raise ValueError("transport harus stdio atau http")
    if transport == "stdio" and not (cfg.get("command") or "").strip():
        raise ValueError("command wajib untuk transport stdio")
    if transport == "http" and not (cfg.get("url") or "").startswith(("http://", "https://")):
        raise ValueError("url http/https wajib untuk transport http")
    data = load()
    data["servers"] = [s for s in data.get("servers", []) if s.get("name") != name]
    entry = {
        "name": name,
        "transport": transport,
        "command": (cfg.get("command") or "").strip(),
        "args": [str(a) for a in (cfg.get("args") or [])],
        "env": {str(k): str(v) for k, v in (cfg.get("env") or {}).items()},
        "url": (cfg.get("url") or "").strip(),
        "headers": {str(k): str(v) for k, v in (cfg.get("headers") or {}).items()},
        "enabled": bool(cfg.get("enabled", True)),
        "added_at": time.time(),
    }
    data["servers"].append(entry)
    save(data)
    return entry


def remove_server(name: str) -> bool:
    data = load()
    before = len(data.get("servers", []))
    data["servers"] = [s for s in data.get("servers", []) if s.get("name") != name]
    save(data)
    return len(data["servers"]) != before


def re_ok(name: str) -> bool:
    import re
    return bool(re.fullmatch(r"[A-Za-z0-9_.-]{1,48}", name))


# ------------------------------------------------------------------ klien stdio

class StdioClient:
    """Satu proses server MCP. Bicara JSON-RPC 2.0 baris-per-pesan."""

    def __init__(self, srv: dict) -> None:
        self.srv = srv
        self.proc: asyncio.subprocess.Process | None = None
        self.pending: dict[str, asyncio.Future] = {}
        self.reader_task: asyncio.Task | None = None
        self.seq = 0

    async def start(self) -> None:
        if self.proc and self.proc.returncode is None:
            return
        env = dict(os.environ)
        env.update(self.srv.get("env") or {})
        cmd = self.srv.get("command") or ""
        args = self.srv.get("args") or []
        if not cmd:
            raise ValueError("command kosong")
        try:
            self.proc = await asyncio.create_subprocess_exec(
                cmd, *args,
                stdin=asyncio.subprocess.PIPE, stdout=asyncio.subprocess.PIPE,
                stderr=asyncio.subprocess.PIPE, env=env,
                limit=8 * 1024 * 1024,
            )
        except FileNotFoundError as e:
            raise RuntimeError(f"perintah tidak ditemukan: {cmd}") from e
        self.reader_task = asyncio.create_task(self._read_loop())

    async def _read_loop(self) -> None:
        assert self.proc and self.proc.stdout
        while True:
            line = await self.proc.stdout.readline()
            if not line:
                break
            try:
                msg = json.loads(line.decode("utf-8", "replace"))
            except Exception:
                continue
            mid = str(msg.get("id") or "")
            fut = self.pending.pop(mid, None)
            if fut and not fut.done():
                if "error" in msg:
                    fut.set_exception(RuntimeError(str(msg["error"])))
                else:
                    fut.set_result(msg.get("result") or {})
        for fut in list(self.pending.values()):
            if not fut.done():
                fut.set_exception(RuntimeError("server MCP menutup koneksi"))

    async def request(self, method: str, params: dict | None = None) -> dict:
        await self.start()
        assert self.proc and self.proc.stdin
        self.seq += 1
        mid = f"m{self.seq}-{uuid.uuid4().hex[:6]}"
        payload = {"jsonrpc": "2.0", "id": mid, "method": method,
                   "params": params or {}}
        fut: asyncio.Future = asyncio.get_event_loop().create_future()
        self.pending[mid] = fut
        self.proc.stdin.write((json.dumps(payload) + "\n").encode())
        await self.proc.stdin.drain()
        try:
            return await asyncio.wait_for(fut, timeout=TIMEOUT)
        except asyncio.TimeoutError as e:
            self.pending.pop(mid, None)
            raise RuntimeError(f"timeout {TIMEOUT:g}s menunggu {method}") from e

    async def notify(self, method: str, params: dict | None = None) -> None:
        await self.start()
        assert self.proc and self.proc.stdin
        self.proc.stdin.write((json.dumps(
            {"jsonrpc": "2.0", "method": method, "params": params or {}}) + "\n").encode())
        await self.proc.stdin.drain()

    async def close(self) -> None:
        if self.proc and self.proc.returncode is None:
            try:
                self.proc.terminate()
                await asyncio.wait_for(self.proc.wait(), timeout=3)
            except Exception:
                try:
                    self.proc.kill()
                except Exception:
                    pass
        if self.reader_task:
            self.reader_task.cancel()


# ------------------------------------------------------------------ klien http

class HttpClient:
    def __init__(self, srv: dict) -> None:
        self.srv = srv
        self.seq = 0
        self.session_id = ""

    def _headers(self) -> dict:
        h = {"Content-Type": "application/json",
             "Accept": "application/json, text/event-stream"}
        h.update(self.srv.get("headers") or {})
        if self.session_id:
            h["Mcp-Session-Id"] = self.session_id
        return h

    async def request(self, method: str, params: dict | None = None) -> dict:
        import httpx
        self.seq += 1
        payload = {"jsonrpc": "2.0", "id": self.seq, "method": method,
                   "params": params or {}}
        url = self.srv.get("url") or ""
        async with httpx.AsyncClient(timeout=httpx.Timeout(TIMEOUT, connect=10.0)) as cl:
            r = await cl.post(url, headers=self._headers(), json=payload)
            sid = r.headers.get("mcp-session-id")
            if sid:
                self.session_id = sid
            if r.status_code >= 400:
                raise RuntimeError(f"HTTP {r.status_code}: {r.text[:300]}")
            ctype = r.headers.get("content-type", "")
            if "text/event-stream" in ctype:
                # ambil data JSON terakhir dari SSE
                last: dict = {}
                for line in r.text.splitlines():
                    if line.startswith("data:"):
                        try:
                            last = json.loads(line[5:].strip())
                        except Exception:
                            continue
                msg = last
            else:
                msg = r.json()
        if "error" in msg:
            raise RuntimeError(str(msg["error"]))
        return msg.get("result") or {}

    async def notify(self, method: str, params: dict | None = None) -> None:
        import httpx
        async with httpx.AsyncClient(timeout=httpx.Timeout(TIMEOUT, connect=10.0)) as cl:
            await cl.post(self.srv.get("url") or "", headers=self._headers(),
                          json={"jsonrpc": "2.0", "method": method, "params": params or {}})

    async def close(self) -> None:
        self.session_id = ""


# ------------------------------------------------------------------ registry

class Registry:
    """Kelola koneksi server MCP dan cache daftar tool."""

    def __init__(self) -> None:
        self.clients: dict[str, Any] = {}
        self.tools: dict[str, list[dict]] = {}  # server -> tool list

    async def _client(self, srv: dict):
        name = srv["name"]
        c = self.clients.get(name)
        if c is not None:
            return c
        c = StdioClient(srv) if (srv.get("transport") or "stdio") == "stdio" else HttpClient(srv)
        await c.start() if hasattr(c, "start") else None
        self.clients[name] = c
        return c

    async def _handshake(self, srv: dict) -> Any:
        c = await self._client(srv)
        try:
            await c.request("initialize", {
                "protocolVersion": "2024-11-05",
                "capabilities": {},
                "clientInfo": {"name": "myosa-app", "version": "3.0.0"},
            })
            await c.notify("notifications/initialized", {})
        except Exception:
            # server mungkin tidak butuh handshake lengkap; lanjut saja
            pass
        return c

    async def list_tools(self, name: str) -> list[dict]:
        srv = get_server(name)
        if not srv:
            raise ValueError(f"server MCP tidak ada: {name}")
        c = await self._handshake(srv)
        res = await c.request("tools/list", {})
        tools = res.get("tools") or []
        self.tools[name] = tools
        return tools

    async def call_tool(self, name: str, tool: str, args: dict | None = None) -> str:
        srv = get_server(name)
        if not srv:
            return f"ERROR: server MCP tidak ada: {name}"
        try:
            c = await self._handshake(srv)
            res = await c.request("tools/call", {"name": tool, "arguments": args or {}})
        except Exception as e:  # noqa: BLE001
            return f"ERROR: MCP {name}/{tool}: {type(e).__name__}: {e}"
        return _render_result(res)

    async def all_tools(self) -> list[dict]:
        """Semua tool dari semua server yang enabled, dalam bentuk skema OpenAI."""
        out: list[dict] = []
        for srv in load().get("servers", []):
            if not srv.get("enabled", True):
                continue
            try:
                tools = await self.list_tools(srv["name"])
            except Exception:
                continue
            for t in tools:
                out.append({
                    "type": "function",
                    "function": {
                        "name": f"mcp__{srv['name']}__{t.get('name')}",
                        "description": (t.get("description") or "")[:500],
                        "parameters": t.get("inputSchema") or
                        {"type": "object", "properties": {}},
                    },
                })
        return out

    async def status(self) -> list[dict]:
        rows = []
        for srv in load().get("servers", []):
            row = {"name": srv.get("name"), "transport": srv.get("transport"),
                   "enabled": srv.get("enabled", True), "ok": False,
                   "tools": [], "error": ""}
            if not row["enabled"]:
                row["error"] = "nonaktif"
                rows.append(row)
                continue
            try:
                tools = await self.list_tools(srv["name"])
                row["ok"] = True
                row["tools"] = [t.get("name") for t in tools]
            except Exception as e:  # noqa: BLE001
                row["error"] = f"{type(e).__name__}: {e}"
            rows.append(row)
        return rows

    async def close_all(self) -> None:
        for c in self.clients.values():
            try:
                await c.close()
            except Exception:
                pass
        self.clients.clear()
        self.tools.clear()


def _render_result(res: dict) -> str:
    """Ubah hasil tools/call MCP menjadi teks untuk agent."""
    parts: list[str] = []
    for item in (res.get("content") or []):
        if not isinstance(item, dict):
            continue
        if item.get("type") == "text":
            parts.append(item.get("text") or "")
        elif item.get("type") == "image":
            parts.append("[gambar dari MCP]")
        elif item.get("type") == "resource":
            r = item.get("resource") or {}
            parts.append(r.get("text") or f"[resource {r.get('uri','')}]")
    if not parts and res.get("structuredContent"):
        parts.append(json.dumps(res["structuredContent"], ensure_ascii=False))
    if res.get("isError"):
        return "ERROR: " + "\n".join(parts or ["MCP melaporkan kesalahan"])
    return "\n".join(parts) or "(kosong)"


REGISTRY = Registry()


def parse_command_line(text: str) -> tuple[str, list[str]]:
    """Pecah baris perintah (mis. 'npx -y server') jadi command + args."""
    parts = shlex.split(text or "")
    if not parts:
        return "", []
    return parts[0], parts[1:]
