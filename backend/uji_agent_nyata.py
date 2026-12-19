"""Uji agent dengan model NYATA: apakah dia memanggil tool dan memakai hasilnya."""
import asyncio
import json
import os

import websockets

TOK = open(os.path.expanduser("~/.myosa-app/token.txt")).read().strip()


async def main():
    url = f"ws://127.0.0.1:8787/ws/chat?token={TOK}&session_id=uji-tool"
    async with websockets.connect(url) as ws:
        await ws.recv()
        await ws.send(json.dumps({
            "type": "message",
            "text": "Jalankan perintah 'ls /root | head -5' memakai tool bash, "
                    "lalu sebutkan nama file yang kamu lihat.",
        }))
        teks, tool_dipakai, hasil = "", [], ""
        while True:
            try:
                ev = json.loads(await asyncio.wait_for(ws.recv(), timeout=120))
            except asyncio.TimeoutError:
                print("TIMEOUT")
                break
            t = ev.get("type")
            if t == "delta":
                teks += ev.get("text", "")
            elif t == "tool_call":
                tool_dipakai.append(ev["name"])
                print(f"  tool dipanggil: {ev['name']} risk={ev['risk']} args={ev['args']}")
            elif t == "approval_request":
                print(f"  izin diminta untuk {ev['tool']} -> diizinkan")
                await ws.send(json.dumps({"type": "approve",
                                          "approval_id": ev["approval_id"], "allow": True}))
            elif t == "tool_result":
                hasil = ev.get("output", "")
                print(f"  hasil tool: {hasil[:120]!r}")
            elif t == "done":
                print(f"SELESAI steps={ev['steps']} elapsed={ev['elapsed']}s")
                break
            elif t == "error":
                print("ERROR:", ev.get("message"))
                break
        print("\ntool dipakai:", tool_dipakai or "(tidak ada)")
        print("--- jawaban akhir ---")
        print(teks[:500] or "(kosong)")


asyncio.run(main())
