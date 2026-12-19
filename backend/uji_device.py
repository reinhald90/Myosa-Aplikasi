"""
uji_device.py - bukti jembatan /ws/device bekerja tanpa HP sungguhan.

Menjalankan backend sebagai subprocess sementara (port 8799, token uji),
menyambung sebagai "HP tiruan", lalu memeriksa:
    1. token salah ditolak
    2. perintah dikirim ke perangkat dan hasilnya diterjemahkan ke teks OK
    3. perangkat mati -> pesan ERROR jelas
    4. /api/info melaporkan status perangkat
"""
from __future__ import annotations

import asyncio
import json
import os
import sys

import httpx
import websockets

PORT = 8799
TOKEN = "token-uji-device"
BASE = f"http://127.0.0.1:{PORT}"
WS = f"ws://127.0.0.1:{PORT}/ws/device?token={TOKEN}"


async def fake_phone(stop: asyncio.Event, seen: list) -> None:
    async with websockets.connect(WS) as ws:
        await ws.send(json.dumps({"type": "info",
                                  "info": {"model": "Fake Phone", "android": 14}}))
        while not stop.is_set():
            try:
                msg = await asyncio.wait_for(ws.recv(), timeout=0.3)
            except asyncio.TimeoutError:
                continue
            data = json.loads(msg)
            if data.get("type") != "cmd":
                continue
            seen.append(data)
            action = data.get("action")
            ok = action != "boom"
            await ws.send(json.dumps({
                "type": "result",
                "id": data["id"],
                "ok": ok,
                "result": {"echo": action, "args": data.get("args")} if ok else None,
                "error": None if ok else "aksi gagal disengaja",
            }))


async def main() -> int:
    proc = await asyncio.create_subprocess_exec(
        sys.executable, "-m", "uvicorn", "main:app",
        "--host", "127.0.0.1", "--port", str(PORT),
        cwd=os.path.dirname(os.path.abspath(__file__)),
        env={**os.environ, "MYOSA_TOKEN": TOKEN},
        stdout=asyncio.subprocess.DEVNULL, stderr=asyncio.subprocess.DEVNULL,
    )
    gagal = []
    try:
        # tunggu server siap
        async with httpx.AsyncClient() as c:
            for _ in range(60):
                try:
                    r = await c.get(f"{BASE}/health", timeout=1)
                    if r.status_code == 200:
                        break
                except Exception:
                    pass
                await asyncio.sleep(.25)
            else:
                print("GAGAL: backend tidak siap")
                return 1

            # 1. token salah harus ditolak
            try:
                async with websockets.connect(f"ws://127.0.0.1:{PORT}/ws/device?token=salah"):
                    gagal.append("token salah DITERIMA (seharusnya ditolak)")
            except Exception as e:
                print(f"1. token salah ditolak: {type(e).__name__}")
        # 2. perintah sukses
        stop = asyncio.Event()
        seen: list = []
        phone = asyncio.create_task(fake_phone(stop, seen))
        await asyncio.sleep(.6)

        async with httpx.AsyncClient() as c:
            r = await c.get(f"{BASE}/api/info", headers={"X-Token": TOKEN})
            dev = r.json().get("device", {})
            print(f"4. /api/info device.connected={dev.get('connected')} info={dev.get('info')}")
            if not dev.get("connected"):
                gagal.append("/api/info tidak melihat perangkat tersambung")

        async def run_action(action: str, **args) -> str:
            async with httpx.AsyncClient(timeout=40) as c:
                r = await c.post(f"{BASE}/api/device/run",
                                 headers={"X-Token": TOKEN},
                                 json={"action": action, **args})
                return r.json().get("output", "")

        out = await run_action("dump")
        print(f"2. hasil dump: {out.splitlines()[0]}")
        if not out.startswith("OK"):
            gagal.append(f"dump seharusnya OK, dapat: {out}")
        if not seen:
            gagal.append("perintah tidak pernah sampai ke perangkat")

        out_err = await run_action("boom")
        print(f"   hasil gagal: {out_err.splitlines()[0]}")
        if not out_err.startswith("ERROR"):
            gagal.append(f"aksi gagal seharusnya ERROR, dapat: {out_err}")

        # 3. perangkat mati
        stop.set()
        await phone
        await asyncio.sleep(.3)
        out_dead = await run_action("tap", x=1, y=2)
        print(f"3. setelah HP putus: {out_dead.splitlines()[0]}")
        if "tidak tersambung" not in out_dead:
            gagal.append(f"HP putus seharusnya 'tidak tersambung', dapat: {out_dead}")
    finally:
        proc.terminate()
        await proc.wait()

    print()
    if gagal:
        print("GAGAL:")
        for g in gagal:
            print(" -", g)
        return 1
    print("SEMUA UJI DEVICE LULUS")
    return 0


if __name__ == "__main__":
    sys.exit(asyncio.run(main()))
