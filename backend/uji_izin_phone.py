"""
uji_izin_phone.py - bukti aturan izin tool `phone`.

Menguji langsung engine.Approvals (tanpa LLM):
  * risk_of: dump/find/notifications = low, tap/swipe/input_text/key = high
  * dump dijalankan OTOMATIS (tanpa permintaan izin)
  * tap MEMINTA izin; kalau ditolak, tool tidak dijalankan (device tidak menerima apa pun)
"""
from __future__ import annotations

import asyncio
import sys

import engine
from device import BRIDGE


class FakeSession(engine.Session):
    def __init__(self) -> None:
        super().__init__(id="uji-izin")


async def main() -> int:
    gagal: list[str] = []
    approvals = engine.Approvals()
    s = FakeSession()
    events: list[dict] = []

    async def emit(ev: dict) -> None:
        events.append(ev)

    # 1. pemetaan risiko
    kasus = {"dump": "low", "find": "low", "notifications": "low",
             "tap": "high", "swipe": "high", "input_text": "high", "key": "high"}
    for action, harap in kasus.items():
        dapat = engine.risk_of("phone", {"action": action})
        tanda = "ok" if dapat == harap else "SALAH"
        print(f"1. risk {action:12s} = {dapat:6s} (harap {harap}) {tanda}")
        if dapat != harap:
            gagal.append(f"risk {action} = {dapat}, harap {harap}")

    # 2. dump harus otomatis (tidak ada approval_request)
    ok = await approvals.ask(s, "phone", {"action": "dump"}, emit)
    print(f"2. izin otomatis untuk dump: {ok}, event={len(events)}")
    if not ok:
        gagal.append("dump seharusnya otomatis diizinkan")
    if any(e.get("type") == "approval_request" for e in events):
        gagal.append("dump tidak boleh memunculkan permintaan izin")

    # 3. tap harus meminta izin, dan penolakan -> False
    events.clear()

    async def tolak() -> None:
        await asyncio.sleep(.15)
        for aid in list(approvals.pending):
            approvals.resolve(aid, False, False)

    t = asyncio.create_task(tolak())
    izin = await approvals.ask(s, "phone", {"action": "tap", "x": 10, "y": 20}, emit)
    await t
    minta = [e for e in events if e.get("type") == "approval_request"]
    print(f"3. tap minta izin: {len(minta)} permintaan, hasil izin={izin}")
    if not minta:
        gagal.append("tap harus memunculkan approval_request")
    if izin:
        gagal.append("tap yang ditolak seharusnya False")

    # 4. HP tidak tersambung -> pesan jelas, bukan mengarang
    out = await BRIDGE.run("dump", {})
    print(f"4. tanpa HP: {out.splitlines()[0][:70]}")
    if "tidak tersambung" not in out:
        gagal.append("tanpa HP seharusnya 'tidak tersambung'")

    print()
    if gagal:
        print("GAGAL:")
        for g in gagal:
            print(" -", g)
        return 1
    print("SEMUA UJI IZIN PHONE LULUS")
    return 0


if __name__ == "__main__":
    sys.exit(asyncio.run(main()))
