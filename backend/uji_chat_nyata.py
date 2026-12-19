"""Uji chat SUNGGUHAN ke provider nyata lewat WebSocket backend."""
import asyncio
import json
import os

import websockets

TOK = open(os.path.expanduser("~/.myosa-app/token.txt")).read().strip()


async def main():
    url = f"ws://127.0.0.1:8787/ws/chat?token={TOK}&session_id=uji-nyata"
    async with websockets.connect(url) as ws:
        ready = json.loads(await ws.recv())
        print("ready:", ready)

        await ws.send(json.dumps({
            "type": "message",
            "text": "Jawab singkat: siapa kamu dan satu kalimat saja.",
        }))

        teks = ""
        while True:
            try:
                ev = json.loads(await asyncio.wait_for(ws.recv(), timeout=90))
            except asyncio.TimeoutError:
                print("TIMEOUT 90s — provider tidak menjawab")
                break
            t = ev.get("type")
            if t == "delta":
                teks += ev.get("text", "")
            elif t == "tool_call":
                print(f"  tool: {ev['name']} risk={ev['risk']}")
            elif t == "approval_request":
                print(f"  izin diminta: {ev['tool']} -> diizinkan otomatis untuk uji")
                await ws.send(json.dumps({"type": "approve",
                                          "approval_id": ev["approval_id"], "allow": True}))
            elif t == "tool_result":
                print(f"  hasil tool: {ev['output'][:100]!r}")
            elif t == "done":
                print(f"\nSELESAI steps={ev['steps']} elapsed={ev['elapsed']}s model={ev['model']}")
                break
            elif t == "error":
                print("ERROR:", ev.get("message"))
                break
        print("\n--- jawaban model ---")
        print(teks or "(kosong)")


asyncio.run(main())
