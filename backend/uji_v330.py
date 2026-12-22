"""Uji regresi ROOT CAUSE: tool device/app/terminal dipanggil dari event loop
yang sudah berjalan (seperti run_turn) tidak boleh gagal 'another loop'."""
import asyncio
import json
import os
import sys
import urllib.request
from pathlib import Path

sys.path.insert(0, "/root/myosa-app/backend")
import engine  # noqa: E402
from device import BRIDGE  # noqa: E402

BASE = "http://127.0.0.1:8787"
TOKEN = Path(os.path.expanduser("~/.myosa-app/token.txt")).read_text().strip()
hasil = []


def cek(nama, ok, detail=""):
    hasil.append((nama, ok, detail))
    print(("ok   " if ok else "FAIL ") + nama + ((" — " + str(detail)) if detail else ""))


async def main():
    s = engine.Session(id="uji-v330")

    # 1. terminal di dalam loop berjalan: harus sukses (dulu: RuntimeError loop)
    out = await engine.run_tool_async(s, "terminal", '{"cmd":"echo dari-loop"}')
    cek("terminal dari event loop berjalan", "dari-loop" in out and "ERROR" not in out,
        out[:60].replace("\n", " "))

    # 2. device.info tanpa HP: harus pesan jujur 'HP tidak tersambung', bukan crash
    out = await engine.run_tool_async(s, "device.info", "{}")
    cek("device.info tanpa HP -> pesan jujur", "HP tidak tersambung" in out, out[:50])

    # 3. app tanpa HP: sama
    out = await engine.run_tool_async(s, "app", '{"action":"open","package":"x"}')
    cek("app tanpa HP -> pesan jujur", "HP tidak tersambung" in out, out[:50])

    # 4. sinkron dari thread tanpa loop tetap jalan (kompatibilitas uji lama)
    out = engine.run_tool(s, "device.info", "{}")
    cek("run_tool sinkron (tanpa loop) tetap jalan", "HP tidak tersambung" in out, out[:50])

    # 5. BRIDGE.run dipanggil dari dalam loop -> tidak error 'another loop'
    try:
        r = await BRIDGE.run("native:info", {})
        cek("BRIDGE.run dari loop berjalan", "HP tidak tersambung" in str(r), str(r)[:40])
    except RuntimeError as e:
        cek("BRIDGE.run dari loop berjalan", False, str(e))

    # 6. run_turn memakai run_tool_async (bukan run_tool sinkron)
    src = Path("/root/myosa-app/backend/engine.py").read_text(encoding="utf-8")
    cek("run_turn memakai run_tool_async",
        'out = await run_tool_async(session, name, c["args"])' in src)

    # 7. backend hidup dan versi konsisten
    req = urllib.request.Request(BASE + "/health")
    with urllib.request.urlopen(req, timeout=10) as r:
        h = json.loads(r.read().decode())
    cek("health backend >= 3.0.0", str(h.get("version", "")).startswith("3."), h.get("version"))

    ok = sum(1 for _, o, _ in hasil if o)
    print(f"\n{ok}/{len(hasil)} lulus")
    return 0 if ok == len(hasil) else 1


if __name__ == "__main__":
    sys.exit(asyncio.run(main()))
