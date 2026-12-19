"""Uji riwayat percakapan: simpan, daftar, buka, cari, ganti judul, hapus."""
import asyncio
import json
import os
import urllib.error
import urllib.request
from pathlib import Path

import websockets

BASE = "http://127.0.0.1:8787"
TOKEN = Path(os.path.expanduser("~/.myosa-app/token.txt")).read_text().strip()
hasil = []


def cek(n, ok, d=""):
    hasil.append((n, ok, d))
    print(f"{'ok  ' if ok else 'FAIL'} {n}{(' — ' + str(d)) if d else ''}")


def call(path, method="GET", body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method)
    req.add_header("X-Token", TOKEN)
    req.add_header("Content-Type", "application/json")
    with urllib.request.urlopen(req, timeout=30) as r:
        return json.loads(r.read().decode())


async def main():
    # sesi baru
    s = call("/api/sessions", "POST")
    sid = s["id"]
    cek("buat sesi", bool(sid), sid)
    cek("judul awal", s["title"] == "Percakapan baru", s["title"])

    # chat nyata lewat WS supaya riwayat tersimpan
    async with websockets.connect(
            f"ws://127.0.0.1:8787/ws/chat?token={TOKEN}&session_id={sid}") as ws:
        await asyncio.wait_for(ws.recv(), timeout=10)
        await ws.send(json.dumps({"type": "message",
                                 "text": "Sebut satu kata saja: halo"}))
        while True:
            ev = json.loads(await asyncio.wait_for(ws.recv(), timeout=200))
            if ev.get("type") == "error":
                cek("chat tanpa error", False, ev.get("message"))
                return 1
            if ev.get("type") == "approval_request":
                await ws.send(json.dumps({"type": "approve",
                                          "approval_id": ev.get("approval_id"),
                                          "allow": False}))
            if ev.get("type") == "done":
                break

    # daftar & detail
    lst = call("/api/sessions")
    ids = [r["id"] for r in lst["sessions"]]
    cek("sesi masuk daftar", sid in ids, f"{len(ids)} sesi")
    row = next(r for r in lst["sessions"] if r["id"] == sid)
    cek("preview terisi", bool(row["preview"]), row["preview"][:40])
    cek("judul dari pesan user", "halo" in row["title"].lower(), row["title"])

    det = call(f"/api/sessions/{sid}")
    roles = [m["role"] for m in det["messages"]]
    cek("riwayat user+assistant tersimpan", "user" in roles and "assistant" in roles, roles)

    # cari
    found = call("/api/sessions?q=halo")
    cek("pencarian menemukan sesi", any(r["id"] == sid for r in found["sessions"]),
        found["count"])
    none = call("/api/sessions?q=zzz-tidak-ada")
    cek("pencarian kosong", none["count"] == 0)

    # ganti judul
    call(f"/api/sessions/{sid}?title=Ringkasan%20uji", "PATCH")
    det = call(f"/api/sessions/{sid}")
    cek("judul bisa diganti", det["title"] == "Ringkasan uji", det["title"])

    # konteks terjaga saat dibuka ulang
    call("/api/sessions", "POST")  # sesi lain
    det2 = call(f"/api/sessions/{sid}")
    cek("buka ulang tetap lengkap", len(det2["messages"]) == len(det["messages"]),
        len(det2["messages"]))

    # hapus
    d = call(f"/api/sessions/{sid}", "DELETE")
    cek("hapus sesi", d["deleted"] is True)
    try:
        call(f"/api/sessions/{sid}")
        cek("sesi terhapus tidak bisa dibuka", False)
    except urllib.error.HTTPError as e:
        cek("sesi terhapus tidak bisa dibuka", e.code == 404, e.code)

    gagal = [n for n, ok, _ in hasil if not ok]
    print(f"\n{len(hasil) - len(gagal)}/{len(hasil)} lulus")
    return 1 if gagal else 0


raise SystemExit(asyncio.run(main()))
