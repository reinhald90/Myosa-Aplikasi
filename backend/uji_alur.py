"""Uji agent loop penuh: tool call, permintaan izin, setuju, dan tolak."""
import asyncio
import json
import os

import httpx
import websockets

BASE = "http://127.0.0.1:8787"
TOK = open(os.path.expanduser("~/.myosa-app/token.txt")).read().strip()
H = {"X-Token": TOK}


def set_mock():
    r = httpx.put(f"{BASE}/api/provider", headers=H, json={
        "name": "Mock", "base_url": "http://127.0.0.1:8999/v1",
        "api_key": "mock-key", "model": "mock-model"}, timeout=15)
    print("set provider mock:", r.status_code)


async def jalankan(izinkan: bool, label: str):
    print(f"\n=== {label} ===")
    url = f"ws://127.0.0.1:8787/ws/chat?token={TOK}&session_id=mock-{label}"
    async with websockets.connect(url) as ws:
        await ws.recv()  # ready
        await ws.send(json.dumps({"type": "message", "text": "cek folder"}))
        teks = ""
        while True:
            try:
                ev = json.loads(await asyncio.wait_for(ws.recv(), timeout=20))
            except asyncio.TimeoutError:
                print("TIMEOUT menunggu event")
                break
            t = ev.get("type")
            if t == "delta":
                teks += ev.get("text", "")
            elif t == "tool_call":
                print(f"  tool_call: {ev['name']} risk={ev['risk']} args={ev['args']}")
            elif t == "approval_request":
                print(f"  permintaan izin: {ev['tool']} risk={ev['risk']} id={ev['approval_id'][:6]}")
                await ws.send(json.dumps({"type": "approve", "approval_id": ev["approval_id"],
                                          "allow": izinkan, "always": False}))
            elif t == "tool_result":
                print(f"  hasil tool ok={ev['ok']}: {ev['output'][:80]!r}")
            elif t == "done":
                print(f"  SELESAI steps={ev['steps']} elapsed={ev['elapsed']}s")
                break
            elif t == "error":
                print("  ERROR:", ev.get("message"))
                break
        print("  jawaban akhir:", teks[:120].replace("\n", " ") or "(kosong)")


if __name__ == "__main__":
    set_mock()
    asyncio.run(jalankan(True, "setuju"))
    asyncio.run(jalankan(False, "tolak"))
    # kembalikan provider ke kosong
    httpx.put(f"{BASE}/api/provider", headers=H, json={"api_key": "hapus:"}, timeout=10)
    print("\nprovider dikosongkan lagi")
