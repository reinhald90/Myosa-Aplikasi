"""Uji end-to-end: kirim pesan ke agent nyata lewat WS, tunggu jawaban."""
import asyncio
import json
import os
import sys
from pathlib import Path

import websockets

TOKEN = Path(os.path.expanduser("~/.myosa-app/token.txt")).read_text().strip()
WS = f"ws://127.0.0.1:8787/ws/chat?token={TOKEN}&session_id=uji-e2e"


async def main():
    teks = ""
    alat = []
    jenis = []
    async with websockets.connect(WS, max_size=2**22) as ws:
        first = json.loads(await asyncio.wait_for(ws.recv(), timeout=10))
        print("ready:", first.get("type"), "| model:", first.get("model"))
        if first.get("type") != "ready":
            return 1
        if not first.get("model"):
            print("GAGAL: model belum dipilih di provider")
            return 1

        await ws.send(json.dumps({
            "type": "message",
            "text": "Tanpa memakai tool, jawab satu kalimat: kamu siapa dan mode apa "
                    "yang aktif sekarang?",
        }))

        while True:
            raw = await asyncio.wait_for(ws.recv(), timeout=180)
            ev = json.loads(raw)
            t = ev.get("type")
            jenis.append(t)
            if t == "delta":
                teks += ev.get("text") or ""
            elif t == "tool_call":
                alat.append(ev.get("name"))
            elif t == "error":
                print("ERROR dari backend:", ev.get("message"))
                return 1
            elif t == "approval_request":
                print("butuh izin untuk:", ev.get("tool"))
                await ws.send(json.dumps({"type": "approve", "approval_id":
                                          ev.get("approval_id"), "allow": False}))
            elif t == "done":
                print("selesai dalam", ev.get("elapsed"), "s,", ev.get("steps"), "langkah")
                break

    print("event:", sorted(set(jenis)))
    print("tool dipakai:", alat or "(tidak ada)")
    print("jawaban:", teks.strip()[:400])
    ok = bool(teks.strip()) and "error" not in jenis
    print("\nLULUS" if ok else "\nGAGAL")
    return 0 if ok else 1


sys.exit(asyncio.run(main()))
