"""Uji Terminal Engine V3: local, remote (host terdaftar), keamanan, WS streaming."""
import asyncio
import json
import os
import sys
import urllib.error
import urllib.request
from pathlib import Path

BASE = "http://127.0.0.1:8787"
TOKEN = Path(os.path.expanduser("~/.myosa-app/token.txt")).read_text().strip()
hasil = []


def cek(nama, ok, detail=""):
    hasil.append((nama, ok, detail))
    print(("ok   " if ok else "FAIL ") + nama + ((" — " + str(detail)) if detail else ""))


def call(path, method="GET", body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method)
    req.add_header("X-Token", TOKEN)
    req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req, timeout=40) as r:
            return r.status, json.loads(r.read().decode())
    except urllib.error.HTTPError as e:
        try:
            return e.code, json.loads(e.read().decode())
        except Exception:
            return e.code, {}


async def ws_test():
    import websockets
    async with websockets.connect(f"ws://127.0.0.1:8787/ws/terminal?token={TOKEN}&session_id=uji-term") as ws:
        ready = json.loads(await ws.recv())
        cek("ws terminal ready + envs", ready.get("type") == "ready"
            and "local" in ready.get("envs", []), ready.get("hosts"))
        await ws.send(json.dumps({"type": "run", "cmd": "echo satu; echo dua; echo tiga",
                                  "env": "local"}))
        started = None
        lines = []
        done = None
        for _ in range(30):
            ev = json.loads(await asyncio.wait_for(ws.recv(), timeout=10))
            if ev["type"] == "started":
                started = ev
            elif ev["type"] == "stdout":
                lines.append(ev["text"].strip())
            elif ev["type"] == "done":
                done = ev
                break
        cek("ws terminal: started + task_id", bool(started and started.get("task_id")))
        cek("ws terminal: streaming stdout baris per baris",
            lines == ["satu", "dua", "tiga"], lines)
        cek("ws terminal: done exit 0", bool(done and done.get("exit") == 0))
        cek("ws terminal: task_id sama dengan task store",
            bool(started and done and started["task_id"] == done["task_id"]))

        # cancel: perintah tidur lalu dibatalkan
        await ws.send(json.dumps({"type": "run", "cmd": "sleep 30", "env": "local"}))
        st = json.loads(await asyncio.wait_for(ws.recv(), timeout=10))
        await ws.send(json.dumps({"type": "cancel", "task_id": st["task_id"]}))
        cancelled = False
        for _ in range(20):
            ev = json.loads(await asyncio.wait_for(ws.recv(), timeout=10))
            if ev["type"] in ("cancelled", "done") and ev.get("task_id") == st["task_id"]:
                cancelled = True
                break
        cek("ws terminal: cancel menghentikan perintah", cancelled)


def main():
    # ---- local
    st, r = call("/api/terminal/run", "POST", {"cmd": "echo halo; pwd", "env": "local"})
    cek("local: echo jalan", st == 200 and r.get("ok") and "halo" in r.get("stdout", ""))
    cek("local: punya task_id", bool(r.get("task_id")))
    st, r = call("/api/terminal/run", "POST", {"cmd": "ls -la /root > /dev/null; echo ok"})
    cek("local: default env local", st == 200 and r.get("ok"))
    st, r = call("/api/terminal/run", "POST", {"cmd": "exit 3", "env": "local"})
    cek("local: exit code jujur", r.get("exit") == 3 and not r.get("ok"), r.get("exit"))
    st, r = call("/api/terminal/run", "POST", {"cmd": "sleep 3", "env": "local", "timeout": 1})
    cek("local: timeout dihentikan", not r.get("ok") and "timeout" in (r.get("error") or ""),
        r.get("error"))

    # ---- keamanan
    st, r = call("/api/terminal/run", "POST", {"cmd": "rm -rf /", "env": "local"})
    cek("keamanan: aturan keras diblokir", not r.get("ok")
        and "DIBLOKIR" in (r.get("error") or ""), r.get("error"))
    st, r = call("/api/terminal/run", "POST", {"cmd": "ls", "env": "remote", "host": "ngawur"})
    cek("remote: host tak terdaftar ditolak", not r.get("ok")
        and "belum terdaftar" in (r.get("error") or ""))
    st, r = call("/api/terminal/run", "POST", {"cmd": "x" * 9000, "env": "local"})
    cek("keamanan: perintah terlalu panjang ditolak", not r.get("ok"))

    # ---- remote (host terdaftar vps2)
    st, r = call("/api/terminal/run", "POST", {"cmd": "uname -s", "env": "remote",
                                               "host": "vps2", "timeout": 20})
    cek("remote: vps2 menjalankan uname", st == 200 and r.get("ok")
        and "Linux" in (r.get("stdout") or ""), (r.get("stdout") or r.get("error"))[:60])

    # ---- history + stats + auth
    st, h = call("/api/terminal/history?session_id=uji-term")
    cek("history terminal tercatat", st == 200 and "history" in h)
    st, s = call("/api/terminal/stats")
    cek("stats terminal + hosts", st == 200 and "vps2" in s.get("hosts", []))
    req = urllib.request.Request(BASE + "/api/terminal/run",
                                 data=json.dumps({"cmd": "echo x"}).encode(), method="POST")
    req.add_header("Content-Type", "application/json")
    try:
        urllib.request.urlopen(req, timeout=10)
        cek("terminal tanpa token ditolak", False)
    except urllib.error.HTTPError as e:
        cek("terminal tanpa token ditolak", e.code == 401, e.code)

    # ---- WS streaming
    asyncio.run(ws_test())

    ok = sum(1 for _, o, _ in hasil if o)
    print(f"\n{ok}/{len(hasil)} lulus")
    return 0 if ok == len(hasil) else 1


if __name__ == "__main__":
    sys.exit(main())
