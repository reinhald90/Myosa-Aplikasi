"""Uji integrasi backend: auth, settings, doctor, WS chat, WS phone, tim, logs."""
import asyncio
import json
import os
import urllib.error
import urllib.request
from pathlib import Path

import websockets

BASE = "http://127.0.0.1:8787"
TOKEN = Path(os.path.expanduser("~/.myosa-app/token.txt")).read_text().strip()
hasil = []


def cek(nama, ok, detail=""):
    hasil.append((nama, ok, detail))
    print(f"{'ok  ' if ok else 'FAIL'} {nama}{(' — ' + str(detail)) if detail else ''}")


def call(path, method="GET", body=None, token=TOKEN):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method)
    if token:
        req.add_header("X-Token", token)
    req.add_header("Content-Type", "application/json")
    with urllib.request.urlopen(req, timeout=25) as r:
        return r.status, json.loads(r.read().decode())


def call_status(path, method="GET", body=None, token=TOKEN):
    try:
        return call(path, method, body, token)[0]
    except urllib.error.HTTPError as e:
        return e.code


async def main():
    # ---- auth
    cek("health tanpa token", call_status("/health", token="") == 200)
    cek("api tanpa token ditolak", call_status("/api/info", token="") == 401)
    cek("api token salah ditolak", call_status("/api/info", token="salah") == 401)
    cek("api dengan token", call_status("/api/info") == 200)

    # ---- settings / mode / izin
    _, s = call("/api/settings")
    cek("settings default", s["mode"] == "dev" and s["perm"] == 1 and s["deep"] == "normal",
        f"{s['mode']}/{s['perm']}/{s['deep']}")
    cek("6 mode tersedia", len(s["modes"]) == 6, sorted(s["modes"]))
    _, r = call("/api/settings", "PUT", {"mode": "ops", "perm": 2, "deep": "dalam"})
    cek("settings tersimpan", r["mode"] == "ops" and r["perm"] == 2 and r["deep"] == "dalam")
    _, s = call("/api/settings")
    cek("settings terbaca ulang", s["mode"] == "ops" and s["perm"] == 2)
    cek("mode ngawur ditolak",
        call_status("/api/settings", "PUT", {"mode": "ngawur"}) == 400)
    cek("izin di luar 0-3 ditolak",
        call_status("/api/settings", "PUT", {"perm": 9}) == 422)
    call("/api/settings", "PUT", {"mode": "dev", "perm": 1, "deep": "normal"})

    # ---- doctor / shield / usage / services / logs
    _, d = call("/api/doctor")
    cek("doctor jalan", d["total"] >= 8 and d["ok"] >= 5, f"{d['ok']}/{d['total']}")
    _, sh = call("/api/shield")
    cek("shield melaporkan fail2ban", "fail2ban" in sh, sh.get("fail2ban"))
    _, u = call("/api/usage")
    cek("usage nyata", u["cpu"] > 0 and u["mem_total"] > 0, f"{u['mem_used']}/{u['mem_total']}")
    _, sv = call("/api/services?name=myosa-backend")
    cek("services nyata", sv["active"] == "active", sv["active"])
    _, lg = call("/api/logs?service=myosa-backend&lines=2")
    cek("logs terbaca", len(lg["output"]) > 0, len(lg["output"]))
    cek("log di luar /var/log ditolak",
        call_status("/api/logs?file=/etc/passwd") == 400)

    # ---- notes
    _, n = call("/api/notes", "POST", {"text": "uji integrasi backend"})
    cek("notes simpan", n["ok"] is True)
    _, n = call("/api/notes?limit=3")
    cek("notes baca", len(n["notes"]) >= 1)

    # ---- WS chat handshake + auth
    try:
        async with websockets.connect(BASE.replace("http", "ws") + "/ws/chat?token=salah") as ws:
            await asyncio.wait_for(ws.recv(), timeout=3)
        cek("WS chat token salah ditutup", False)
    except Exception:
        cek("WS chat token salah ditutup", True)

    async with websockets.connect(BASE.replace("http", "ws") + f"/ws/chat?token={TOKEN}") as ws:
        first = json.loads(await asyncio.wait_for(ws.recv(), timeout=5))
        cek("WS chat ready", first.get("type") == "ready", first.get("type"))

    # ---- WS phone (kanal device) + RTT perintah
    async def fake_phone():
        async with websockets.connect(BASE.replace("http", "ws") + f"/ws/phone?token={TOKEN}") as ws:
            hello = json.loads(await asyncio.wait_for(ws.recv(), timeout=5))
            cek("WS phone hello", hello.get("channel") == "phone")
            await ws.send(json.dumps({"type": "info", "info": {"model": "uji"}}))
            while True:
                msg = json.loads(await ws.recv())
                if msg.get("type") != "cmd":
                    continue
                await ws.send(json.dumps({
                    "type": "result", "id": msg["id"], "ok": True,
                    "result": f"echo:{msg['action']}",
                }))

    task = asyncio.create_task(fake_phone())
    await asyncio.sleep(1)
    _, st = await asyncio.to_thread(call, "/api/device")
    cek("device tersambung", st["connected"] is True)
    _, run = await asyncio.to_thread(
        call, "/api/device/run", "POST", {"action": "termux:battery"})
    cek("perintah HP bolak-balik", run["ok"] is True, run["output"][:40])
    _, bad = await asyncio.to_thread(
        call, "/api/device/run", "POST", {"action": "termux:;;rm"})
    cek("preset shell ditolak", bad.get("ok") is False, str(bad.get("output"))[:50])
    task.cancel()
    await asyncio.sleep(0.4)

    gagal = [n for n, ok, _ in hasil if not ok]
    print(f"\n{len(hasil) - len(gagal)}/{len(hasil)} lulus")
    return 1 if gagal else 0


raise SystemExit(asyncio.run(main()))
