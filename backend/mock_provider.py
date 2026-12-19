"""
mock_provider.py - server OpenAI-compatible tiruan untuk menguji agent loop.

Skenario:
  * panggilan pertama  -> membalas tool_call "bash" (butuh izin user)
  * panggilan kedua    -> membalas teks final berisi hasil tool

Jalankan: python mock_provider.py 8999
"""
import json
import sys
import time

from fastapi import FastAPI, Request
import uvicorn

app = FastAPI()
STATE = {"n": 0}


@app.get("/v1/models")
def models():
    return {"object": "list", "data": [{"id": "mock-model", "object": "model"}]}


@app.post("/v1/chat/completions")
async def completions(req: Request):
    body = await req.json()
    msgs = body.get("messages", [])
    stream = body.get("stream", False)
    has_tool_result = any(m.get("role") == "tool" for m in msgs)

    if not has_tool_result:
        # ronde 1: minta izin menjalankan bash
        chunks = [
            {"choices": [{"delta": {"content": "Saya cek isi folder dulu."}}]},
            {"choices": [{"delta": {"tool_calls": [{
                "index": 0, "id": "call_abc", "type": "function",
                "function": {"name": "bash", "arguments": json.dumps({"cmd": "ls /root | head -3"})}
            }]}}]},
        ]
    else:
        # ronde 2: balasan final memakai hasil tool
        tool_out = ""
        for m in msgs:
            if m.get("role") == "tool":
                tool_out = str(m.get("content"))[:300]
        chunks = [
            {"choices": [{"delta": {"content": "Hasil perintah:\n\n```\n"}}]},
            {"choices": [{"delta": {"content": tool_out + "\n```\n\nSelesai."}}]},
        ]

    if not stream:
        content = "".join(c["choices"][0]["delta"].get("content", "") for c in chunks)
        calls = [tc for c in chunks for tc in c["choices"][0]["delta"].get("tool_calls", [])]
        msg = {"role": "assistant", "content": content}
        if calls:
            msg["tool_calls"] = [{k: v for k, v in c.items() if k != "index"} for c in calls]
        return {"id": "mock", "object": "chat.completion", "model": "mock-model",
                "choices": [{"index": 0, "message": msg, "finish_reason": "stop"}]}

    def _chunk(delta, finish=None):
        return "data: " + json.dumps({
            "id": "mock", "object": "chat.completion.chunk", "created": int(time.time()),
            "model": "mock-model",
            "choices": [{"index": 0, "delta": delta, "finish_reason": finish}],
        }) + "\n\n"

    async def gen():
        yield _chunk({"role": "assistant"})
        for c in chunks:
            yield _chunk(c["choices"][0]["delta"])
            time.sleep(0.01)
        yield _chunk({}, "stop")
        yield "data: [DONE]\n\n"

    from fastapi.responses import StreamingResponse
    return StreamingResponse(gen(), media_type="text/event-stream")


if __name__ == "__main__":
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8999
    uvicorn.run(app, host="127.0.0.1", port=port, log_level="warning")
