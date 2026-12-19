"""Uji backend: error tanpa key, WebSocket, dan agent loop dengan provider palsu."""
import asyncio
import json
import os
import sys

import httpx

BASE = "http://127.0.0.1:8787"
TOK = open(os.path.expanduser("~/.myosa-app/token.txt")).read().strip()
H = {"X-Token": TOK}


def step(t):
    print(f"\n=== {t} ===")


def test_errors():
    step("chat tanpa API key (harus 400)")
    r = httpx.post(f"{BASE}/api/chat", headers=H,
                   json={"session_id": "t1", "message": "halo"}, timeout=20)
    print("http=", r.status_code, r.text[:200])

    step("model tanpa key (harus 400)")
    r = httpx.get(f"{BASE}/api/models", headers=H, timeout=20)
    print("http=", r.status_code, r.text[:150])

    step("file list /root")
    r = httpx.get(f"{BASE}/api/files", headers=H, params={"path": "/root"}, timeout=20)
    d = r.json()
    print("http=", r.status_code, "| jumlah item:", len(d.get("items", [])))
    print("contoh:", [i["name"] for i in d.get("items", [])[:5]])

    step("run perintah")
    r = httpx.post(f"{BASE}/api/run", headers=H,
                   json={"cmd": "echo halo-dari-myosa; pwd", "session_id": "t1"}, timeout=30)
    print("http=", r.status_code, json.dumps(r.json())[:200])


async def test_ws():
    step("websocket: koneksi + token salah")
    import websockets
    try:
        async with websockets.connect(f"ws://127.0.0.1:8787/ws/chat?token=salah") as ws:
            await ws.recv()
    except Exception as e:
        print("ditolak seperti diharapkan:", type(e).__name__)

    step("websocket: token benar")
    async with websockets.connect(f"ws://127.0.0.1:8787/ws/chat?token={TOK}&session_id=wstest") as ws:
        ready = json.loads(await ws.recv())
        print("ready:", ready)
        await ws.send(json.dumps({"type": "ping"}))
        print("ping:", json.loads(await ws.recv()))
        await ws.send(json.dumps({"type": "message", "text": "tes"}))
        try:
            ev = json.loads(await asyncio.wait_for(ws.recv(), timeout=15))
            print("event:", json.dumps(ev)[:300])
        except asyncio.TimeoutError:
            print("TIDAK ADA BALASAN (timeout)")


if __name__ == "__main__":
    test_errors()
    asyncio.run(test_ws())
