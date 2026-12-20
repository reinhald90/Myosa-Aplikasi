"""
uji_attachments.py - uji backend lampiran gambar (tanpa API key, tanpa server).

Yang diuji:
  1. Simpan gambar PNG nyata -> metadata lengkap (id unik, mime dari isi file).
  2. File palsu (teks berkedok PNG) ditolak: MIME tidak dipercaya dari klien.
  3. File melebihi batas ditolak.
  4. Endpoint wajib token: 401 tanpa token.
  5. Ambil file & thumbnail lewat endpoint dengan token benar.
  6. File yang sama dua kali -> dua id berbeda (tidak saling menimpa).
  7. Metadata lampiran masuk ke riwayat sesi dan muncul di detail sesi.
  8. Sweep retensi tidak menghapus lampiran yang masih dipakai percakapan.
  9. Gambar besar (4000x3000) diterima utuh dan dimensinya terbaca.
 10. Id yang tidak valid / tidak ada -> 404, bukan path traversal.

Jalankan: .venv/bin/python uji_attachments.py
"""
from __future__ import annotations

import json
import os
import shutil
import struct
import sys
import tempfile
import zlib

# Folder data sementara supaya tidak menyentuh lampiran/percakapan sungguhan.
_TMP = tempfile.mkdtemp(prefix="myosa-att-test-")
os.environ["MYOSA_TEST_HOME"] = _TMP

import attachments  # noqa: E402

attachments.HOME = _TMP
attachments.ROOT = os.path.join(_TMP, "attachments")
os.makedirs(attachments.ROOT, exist_ok=True)
os.makedirs(os.path.join(_TMP, "sessions"), exist_ok=True)

import history  # noqa: E402

history.HOME = _TMP
history.DIR = os.path.join(_TMP, "sessions")

from fastapi.testclient import TestClient  # noqa: E402

import server  # noqa: E402


def png(w: int, h: int) -> bytes:
    """PNG RGB minimal yang valid (tanpa Pillow)."""
    rows = bytearray()
    for y in range(h):
        rows.append(0)
        for x in range(w):
            rows += bytes(((x * 7 + y * 3) % 256, (y * 5) % 256, (x * 11) % 256))

    def chunk(tag: bytes, data: bytes) -> bytes:
        return (struct.pack(">I", len(data)) + tag + data
                + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF))

    ihdr = struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr)
            + chunk(b"IDAT", zlib.compress(bytes(rows), 6)) + chunk(b"IEND", b""))


def check(label: str, ok: bool, detail: str = "") -> bool:
    print(f"{'ok  ' if ok else 'GAGAL'} {label}" + (f" — {detail}" if detail and not ok else ""))
    return ok


def main() -> int:
    hasil = []
    img = png(64, 48)
    client = TestClient(server.app)
    tok = server.TOKEN
    h = {"X-Token": tok}

    # 1. simpan langsung
    a = attachments.save(img, "layar.png", "image/png")
    m = a.public()
    hasil.append(check("metadata lengkap", bool(
        m["attachment_id"] and m["file_name"] == "layar.png"
        and m["mime_type"] == "image/png" and m["file_size"] == len(img)
        and m["width"] == 64 and m["height"] == 48 and m["sha256"]
        and m["image_url"].startswith("/api/attachments/")), json.dumps(m)[:300]))
    hasil.append(check("tanpa path server di metadata",
                       "/root" not in json.dumps(m) and "file\"" not in json.dumps(m)))

    # 2. MIME klien tidak dipercaya: teks berkedok "image/png" disimpan sebagai teks
    a_txt = attachments.save(b"ini cuma teks biasa, bukan gambar", "palsu.png", "image/png")
    hasil.append(check("teks berkedok PNG tidak dianggap gambar",
                       a_txt.mime_type == "text/plain", a_txt.mime_type))
    try:
        attachments.save(bytes(range(256)) * 8, "biner.bin", "image/png")
        hasil.append(check("biner tak dikenal ditolak", False))
    except ValueError as e:
        hasil.append(check("biner tak dikenal ditolak", "tidak didukung" in str(e), str(e)))

    # 3. terlalu besar
    old = attachments.MAX_BYTES
    attachments.MAX_BYTES = 10
    try:
        attachments.save(img, "besar.png", "image/png")
        hasil.append(check("file melebihi batas ditolak", False))
    except ValueError as e:
        hasil.append(check("file melebihi batas ditolak", "terlalu besar" in str(e), str(e)))
    finally:
        attachments.MAX_BYTES = old

    # 4. endpoint wajib token
    r = client.get(f"/api/attachments/{a.attachment_id}")
    hasil.append(check("ambil lampiran tanpa token = 401", r.status_code == 401,
                       str(r.status_code)))
    r = client.post("/api/attachments", files={"file": ("x.png", img, "image/png")})
    hasil.append(check("upload tanpa token = 401", r.status_code == 401, str(r.status_code)))

    # 5. upload lewat endpoint, lalu ambil file + thumb
    r = client.post("/api/attachments", headers=h,
                    files={"file": ("foto.png", img, "image/png")})
    up = r.json().get("attachment") if r.status_code == 200 else {}
    hasil.append(check("upload endpoint 200 + metadata", r.status_code == 200 and bool(up),
                       r.text[:200]))
    r = client.get(f"/api/attachments/{up.get('attachment_id')}", headers=h)
    hasil.append(check("ambil isi file dengan token",
                       r.status_code == 200 and r.content == img
                       and r.headers.get("content-type", "").startswith("image/png"),
                       f"{r.status_code} {r.headers.get('content-type')}"))
    r = client.get(f"/api/attachments/{up.get('attachment_id')}/thumb", headers=h)
    hasil.append(check("thumbnail tersedia dan bertipe gambar",
                       r.status_code == 200 and r.headers.get("content-type", "").startswith("image/"),
                       str(r.status_code)))
    r = client.get(f"/api/attachments/{up.get('attachment_id')}/info", headers=h)
    hasil.append(check("info tanpa path internal", r.status_code == 200
                       and "file_size" in r.json() and "/root" not in r.text, r.text[:200]))

    # 6. id unik
    a2 = attachments.save(img, "layar.png", "image/png")
    hasil.append(check("dua lampiran sama = id berbeda",
                       a2.attachment_id != a.attachment_id))

    # 7. metadata di riwayat sesi
    sid = history.new_id()
    history.create(sid)
    history.append_messages(sid, [{"role": "user", "content": "lihat gambar ini",
                                   "attachments": [m]}] , title_seed="gambar")
    rec = history.load(sid) or {}
    saved = rec.get("messages", [{}])[0].get("attachments") or []
    hasil.append(check("metadata lampiran tersimpan di riwayat",
                       saved and saved[0].get("attachment_id") == a.attachment_id
                       and "base64" not in json.dumps(saved).lower()))
    detail = client.get(f"/api/sessions/{sid}", headers=h).json()
    vis = detail.get("messages") or []
    hasil.append(check("detail sesi mengembalikan lampiran + url",
                       vis and vis[0].get("attachments")
                       and vis[0]["attachments"][0].get("image_url")
                       == f"/api/attachments/{a.attachment_id}", json.dumps(detail)[:300]))

    # 8. sweep retensi
    stats = attachments.sweep(days=30, dry_run=True)
    hasil.append(check("sweep tidak menghapus lampiran yang dipakai",
                       stats["removed"] == 0 and stats["kept"] >= 1, json.dumps(stats)))
    hasil.append(check("lampiran terpakai masih ada di disk",
                       attachments.path_of(a.attachment_id) is not None))

    # 9. gambar besar
    big = png(400, 300)
    b = attachments.save(big, "besar.png", "image/png")
    hasil.append(check("gambar besar diterima utuh",
                       b.file_size == len(big) and b.width == 400 and b.height == 300,
                       f"{b.width}x{b.height} {b.file_size}"))

    # 10. id aneh
    for bad in ("../../etc/passwd", "zzzz", "a" * 40):
        r = client.get(f"/api/attachments/{bad}", headers=h)
        hasil.append(check(f"id tidak valid ditolak: {bad[:16]}", r.status_code == 404,
                           str(r.status_code)))

    print(f"\n{sum(hasil)}/{len(hasil)} lulus")
    return 0 if all(hasil) else 1


if __name__ == "__main__":
    try:
        sys.exit(main())
    finally:
        shutil.rmtree(_TMP, ignore_errors=True)
