import asyncio
import json
import os
import subprocess
import sys
import time
import urllib.request
from pathlib import Path

import websockets

BASE = "http://127.0.0.1:8787"
TOKEN = Path(os.path.expanduser("~/.myosa-app/token.txt")).read_text().strip()
WS = "ws://127.0.0.1:8787/ws/phone?token=" + TOKEN
FAKE_STATE = Path("/tmp/myosa-fake-phone.json")

results = []


def check(name, ok, detail=""):
    results.append((name, ok, detail))
    print(f"{'ok  ' if ok else 'FAIL'} {name}{(' — ' + detail) if detail else ''}")


def http(path, method="GET", body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method)
    req.add_header("X-Token", TOKEN)
    req.add_header("Content-Type", "application/json")
    with urllib.request.urlopen(req, timeout=20) as r:
        return json.loads(r.read().decode())


async def fake_phone(stop: asyncio.Event):
    """Berpura-pura jadi HP: menjalankan preset lewat skrip lokal."""
    async with websockets.connect(WS) as ws:
        hello = json.loads(await ws.recv())
        check("phone handshake", hello.get("type") == "hello", hello.get("channel", ""))
        await ws.send(json.dumps({"type": "info", "info": {"model": "uji", "android": 34}}))
        while not stop.is_set():
            try:
                raw = await asyncio.wait_for(ws.recv(), timeout=0.5)
            except asyncio.TimeoutError:
                continue
            msg = json.loads(raw)
            if msg.get("type") != "cmd":
                continue
            action = msg.get("action", "")
            args = msg.get("args") or {}
            print(f"  HP menerima: {action} {args}")
            try:
                FAKE_STATE.write_text(json.dumps({"action": action, "args": args}))
                ok = True
                out = "preset palsu dijalankan"
                err = None
            except Exception as e:
                ok, out, err = False, "", str(e)
            await ws.send(json.dumps({
                "type": "result", "id": msg.get("id"), "ok": ok,
                "result": out, "error": err,
            }))


async def main():
    stop = asyncio.Event()
    task = asyncio.create_task(fake_phone(stop))
    await asyncio.sleep(1.0)

    st = await asyncio.to_thread(http, "/api/device")
    check("device terdeteksi", st.get("connected") is True, f"channel={st.get('channel')}")
    check("preset termux terekspos", "battery" in (st.get("presets") or []) and
          "camera_photo" in (st.get("presets") or []),
          f"{len(st.get('presets') or [])} preset")

    r = await asyncio.to_thread(http, "/api/device/run", "POST", {"action": "termux:battery"})
    check("termux:battery lewat REST", r.get("ok") is True, str(r.get("output"))[:60])
    sent = json.loads(FAKE_STATE.read_text())
    check("aksi diteruskan ke HP", sent["action"] == "termux:battery", sent["action"])

    r = await asyncio.to_thread(http, "/api/device/run", "POST", {"action": "termux:rm"})
    check("preset tak dikenal ditolak", r.get("ok") is False, str(r.get("output"))[:70])

    r = await asyncio.to_thread(http, "/api/device/run", "POST", {"action": "tap", "x": 10, "y": 20})
    check("aksi aksesibilitas tetap jalan", r.get("ok") is True)

    stop.set()
    await asyncio.sleep(0.3)
    task.cancel()
    await asyncio.sleep(0.5)
    st = await asyncio.to_thread(http, "/api/device")
    check("status putus setelah WS tutup", st.get("connected") is False)

    bad = [n for n, ok, _ in results if not ok]
    print(f"\n{len(results) - len(bad)}/{len(results)} lulus")
    return 1 if bad else 0


sys.exit(asyncio.run(main()))
