"""
terminal.py - Terminal Engine V3 (lokal VPS + remote VPS) untuk Myosa Backend V3.0.0.

Dua lingkungan eksekusi:

    1. LOCAL  : perintah di VPS ini (folder kerja sesi). Streaming keluaran
                baris per baris, batas waktu, bisa dibatalkan, riwayat.
    2. REMOTE : perintah ke host yang SUDAH terdaftar (~/.myosa/hosts.json)
                lewat ssh BatchMode (kunci saja, tanpa password). Hanya host
                terdaftar; tidak ada host bebas.

Keamanan (berlaku untuk keduanya):
    * Aturan keras Myosa (features.hard_hit) selalu diblokir.
    * Perintah dibatasi panjangnya (8000 karakter).
    * Ada timeout maksimum; proses dibunuh bila lewat.
    * Semua eksekusi punya task_id (tasks.py) + event (events.py) supaya
      chat dan terminal berbagi ID eksekusi yang sama.

API utama (dipakai WS /ws/terminal dan endpoint REST):
    start(env, cmd, session_id, host) -> task
    cancel(task_id)
    list_sessions() / history(session_id)
"""
from __future__ import annotations

import asyncio
import os
import shlex
import time
import uuid

import events
import features
import tasks

MAX_CMD = 8000
MAX_OUTPUT = 64 * 1024
DEFAULT_TIMEOUT = 30.0
MAX_TIMEOUT = 120.0

# task_id -> asyncio.Process (lokal) atau subprocess (remote)
_PROCS: dict[str, asyncio.subprocess.Process] = {}
# riwayat per sesi (terbaru dulu)
_HISTORY: dict[str, list[dict]] = {}


def _load_hosts() -> dict:
    path = os.path.expanduser("~/.myosa/hosts.json")
    if os.path.isfile(path):
        try:
            import json
            data = json.loads(open(path, "r", encoding="utf-8").read())
            if isinstance(data, dict):
                return data
        except Exception:
            pass
    return {}


def validate(env: str, cmd: str, host: str = "") -> str | None:
    """Kembalikan pesan error bila perintah tidak boleh jalan; None = boleh."""
    c = (cmd or "").strip()
    if not c:
        return "perintah kosong"
    if len(c) > MAX_CMD:
        return f"perintah terlalu panjang (maks {MAX_CMD} karakter)"
    blocked = features.hard_hit(c)
    if blocked:
        return f"DIBLOKIR aturan keras Myosa ({blocked})"
    if env not in ("local", "remote"):
        return "environment harus 'local' atau 'remote'"
    if env == "remote":
        hosts = _load_hosts()
        if host not in hosts:
            return (f"host '{host}' belum terdaftar. Yang ada: "
                    f"{', '.join(hosts) or '(kosong)'}")
    return None


def _remote_cmd(host: str, cmd: str) -> list[str]:
    hosts = _load_hosts()
    entry = hosts[host]
    target = entry.get("target") if isinstance(entry, dict) else str(entry)
    port = entry.get("port", 22) if isinstance(entry, dict) else 22
    key = entry.get("key") if isinstance(entry, dict) else None
    parts = ["ssh", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=accept-new",
             "-o", "ConnectTimeout=10", "-p", str(port)]
    if key:
        parts += ["-i", os.path.expanduser(key)]
    parts += [target, cmd]
    return parts


async def run(env: str, cmd: str, session_id: str = "default", host: str = "",
              workdir: str = "", timeout: float = DEFAULT_TIMEOUT,
              on_line=None, task_id: str = "") -> dict:
    """Jalankan perintah; `on_line(text)` dipanggil per baris keluaran.

    Mengembalikan {task_id, ok, exit, stdout, stderr, elapsed, cancelled}.
    """
    err = validate(env, cmd, host)
    if err:
        return {"ok": False, "error": err, "exit": -1, "task_id": task_id}

    timeout = max(1.0, min(float(timeout or DEFAULT_TIMEOUT), MAX_TIMEOUT))
    task = tasks.get(task_id) if task_id else None
    if not task:
        task = tasks.create("terminal", f"{env}: {cmd[:80]}",
                            {"cmd": cmd, "env": env, "host": host}, session_id=session_id)
    tid = task["id"]
    tasks.update(tid, status="running")
    events.emit("terminal.started", task_id=tid, env=env, host=host, cmd=cmd[:200])

    t0 = time.time()
    if env == "remote":
        argv = _remote_cmd(host, cmd)
    else:
        argv = ["/bin/sh", "-c", cmd]

    cwd = workdir or os.path.expanduser("~")
    try:
        proc = await asyncio.create_subprocess_exec(
            *argv,
            cwd=None if env == "remote" else cwd,
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.PIPE,
        )
    except Exception as e:  # noqa: BLE001
        tasks.update(tid, status="failed", error=f"{type(e).__name__}: {e}")
        return {"ok": False, "task_id": tid, "error": f"{type(e).__name__}: {e}", "exit": -1}

    _PROCS[tid] = proc
    out_chunks: list[str] = []
    err_chunks: list[str] = []

    async def pump(stream, buf, is_err: bool) -> None:
        while True:
            line = await stream.readline()
            if not line:
                break
            text = line.decode("utf-8", "replace")
            buf.append(text)
            if on_line:
                try:
                    r = on_line(text, is_err)
                    if asyncio.iscoroutine(r):
                        await r
                except Exception:
                    pass

    try:
        await asyncio.wait_for(
            asyncio.gather(pump(proc.stdout, out_chunks, False),
                           pump(proc.stderr, err_chunks, True)),
            timeout=timeout)
        exit_code = await proc.wait()
        cancelled = False
        error = ""
    except asyncio.TimeoutError:
        try:
            proc.kill()
        except Exception:
            pass
        exit_code = -1
        cancelled = False
        error = f"timeout {timeout:g}s: perintah dihentikan"
    except asyncio.CancelledError:
        try:
            proc.kill()
        except Exception:
            pass
        exit_code = -1
        cancelled = True
        error = "dibatalkan"
    finally:
        _PROCS.pop(tid, None)

    stdout = "".join(out_chunks)[:MAX_OUTPUT]
    stderr = "".join(err_chunks)[:MAX_OUTPUT]
    elapsed = round(time.time() - t0, 2)
    ok = exit_code == 0 and not error
    result = {"task_id": tid, "ok": ok, "exit": exit_code, "stdout": stdout,
              "stderr": stderr, "elapsed": elapsed, "cancelled": cancelled,
              "error": error}
    tasks.update(tid, status="cancelled" if cancelled else ("completed" if ok else "failed"),
                 result=stdout[:2000], error=error)
    events.emit("terminal.finished", task_id=tid, exit=exit_code, ok=ok, elapsed=elapsed)
    hist = _HISTORY.setdefault(session_id, [])
    hist.insert(0, {"ts": time.time(), "env": env, "host": host, "cmd": cmd,
                    "exit": exit_code, "elapsed": elapsed})
    del hist[50:]
    return result


def cancel(tid: str) -> bool:
    """Batalkan perintah yang sedang berjalan (kill proses)."""
    proc = _PROCS.get(tid)
    if not proc:
        return False
    try:
        proc.kill()
    except Exception:
        pass
    return True


def history(session_id: str = "default", limit: int = 30) -> list[dict]:
    return _HISTORY.get(session_id, [])[:limit]


def stats() -> dict:
    return {"running": len(_PROCS), "sessions": len(_HISTORY),
            "hosts": sorted(_load_hosts().keys())}
