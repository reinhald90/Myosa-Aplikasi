"""
attachments.py - penyimpanan lampiran Myosa (gambar, PDF, teks, audio, video).

Prinsip:
    * Gambar TIDAK disimpan sebagai Base64 di riwayat percakapan. Yang masuk
      riwayat hanya metadata ringkas (attachment_id, nama, mime, ukuran).
    * Jenis file ditentukan dari isi file (magic bytes), bukan dari header
      MIME yang dikirim klien. MIME klien hanya jadi petunjuk.
    * Setiap lampiran punya id unik dan hanya bisa diakses dengan token
      backend (endpoint dijaga `auth`), bukan lewat path folder.
    * Ukuran dibatasi satu konstanta, dicek sebelum file ditulis penuh.
    * Thumbnail dibuat bila alat pembuatnya ada (Pillow); kalau tidak ada,
      thumbnail = None dan aplikasi memuat gambar aslinya. Tidak ada klaim
      palsu bahwa thumbnail sudah dibuat.
    * Pembersihan: lampiran yang tidak dipakai percakapan mana pun dan lebih
      tua dari RETENTION_DAYS dihapus saat pemeriksaan retensi dijalankan.

Struktur disk (~/.myosa-app/attachments):
    <id>/meta.json   metadata (tanpa isi file)
    <id>/file        isi asli
    <id>/thumb.jpg   thumbnail (opsional)
"""
from __future__ import annotations

import io
import json
import os
import re
import secrets
import struct
import time
import zlib
from dataclasses import asdict, dataclass, field
from typing import Any

HOME = os.path.expanduser("~/.myosa-app")
ROOT = os.path.join(HOME, "attachments")

# Batas ukuran: 60 MB per file (v8.0.0). Cukup untuk video pendek, audio, PDF;
# file lebih besar ditolak dengan pesan jelas sebelum ditulis penuh.
MAX_BYTES = 60 * 1024 * 1024
MAX_FILES_PER_MESSAGE = 6

# Retensi: lampiran yatim (tidak dipakai percakapan) dihapus setelah ini.
RETENTION_DAYS = 30

# MIME yang boleh diterima -> ekstensi penyimpanan.
ALLOWED = {
    "image/png": ".png",
    "image/jpeg": ".jpg",
    "image/webp": ".webp",
    "image/gif": ".gif",
    "application/pdf": ".pdf",
    "text/plain": ".txt",
    "audio/mpeg": ".mp3",
    "audio/mp4": ".m4a",
    "audio/wav": ".wav",
    "video/mp4": ".mp4",
}

IMAGE_MIMES = {m for m in ALLOWED if m.startswith("image/")}


def _sig(data: bytes) -> str | None:
    """Tentukan MIME dari beberapa byte pertama file."""
    if data.startswith(b"\x89PNG\r\n\x1a\n"):
        return "image/png"
    if data.startswith(b"\xff\xd8\xff"):
        return "image/jpeg"
    if data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return "image/webp"
    if data[:6] in (b"GIF87a", b"GIF89a"):
        return "image/gif"
    if data.startswith(b"%PDF-"):
        return "application/pdf"
    if data[:4] == b"\x1aE\xdf\xa3":  # WebM/MKV (termasuk beberapa audio)
        return None
    if data[:4] == b"OggS":
        return None
    if data[:4] == b"fLaC":
        return None
    if data[:4] == b"RIFF" and data[8:12] == b"WAVE":
        return "audio/wav"
    if data[4:8] == b"ftyp":
        brand = data[8:12]
        if brand in (b"M4A ", b"M4B ", b"mp42"):
            # mp42 dipakai MP4 video maupun M4A; bedakan lewat petunjuk klien
            return "audio/mp4" if brand in (b"M4A ", b"M4B ") else "video/mp4"
    if data[:3] == b"ID3":
        return "audio/mpeg"
    if len(data) >= 2 and data[0] == 0xFF and (data[1] & 0xE0) == 0xE0:
        return "audio/mpeg"
    # teks: tanpa byte NUL dan bisa di-decode UTF-8
    if b"\x00" not in data[:8192]:
        try:
            data[:8192].decode("utf-8")
            return "text/plain"
        except UnicodeDecodeError:
            return None
    return None


def _thumb(file_path: str, mime: str, dest: str) -> bool:
    """Buat thumbnail JPEG (maks 512 px). False bila Pillow tidak tersedia."""
    if mime not in IMAGE_MIMES:
        return False
    try:
        from PIL import Image  # type: ignore
    except ImportError:
        return False
    try:
        with Image.open(file_path) as im:
            im = im.convert("RGB")
            im.thumbnail((512, 512))
            im.save(dest, "JPEG", quality=82)
        return True
    except Exception:
        return False


@dataclass
class Attachment:
    attachment_id: str
    file_name: str
    mime_type: str
    file_size: int
    session_id: str = ""
    sha256: str = ""
    width: int = 0
    height: int = 0
    has_thumb: bool = False
    created_at: float = field(default_factory=time.time)
    source: str = "upload"  # upload | camera | screenshot | tool

    def public(self) -> dict[str, Any]:
        """Metadata yang aman dikirim ke aplikasi (tanpa path server)."""
        d = asdict(self)
        d["image_url"] = f"/api/attachments/{self.attachment_id}"
        d["thumbnail_url"] = (f"/api/attachments/{self.attachment_id}/thumb"
                              if self.has_thumb else None)
        return d


def _dims(data: bytes) -> tuple[int, int]:
    """Baca lebar x tinggi langsung dari header gambar (tanpa dependensi)."""
    try:
        if data.startswith(b"\x89PNG\r\n\x1a\n") and len(data) >= 24:
            w, h = struct.unpack(">II", data[16:24])
            return int(w), int(h)
        if data.startswith(b"\xff\xd8"):  # JPEG: cari SOF0..SOF3
            i = 2
            while i + 9 < len(data):
                if data[i] != 0xFF:
                    i += 1
                    continue
                marker = data[i + 1]
                if marker in (0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7,
                              0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF):
                    h, w = struct.unpack(">HH", data[i + 5:i + 9])
                    return int(w), int(h)
                seg_len = struct.unpack(">H", data[i + 2:i + 4])[0]
                i += 2 + seg_len
        if data[:6] in (b"GIF87a", b"GIF89a") and len(data) >= 10:
            w, h = struct.unpack("<HH", data[6:10])
            return int(w), int(h)
        if data[:4] == b"RIFF" and data[8:12] == b"WEBP" and len(data) >= 30:
            if data[12:16] == b"VP8X":
                w = 1 + int.from_bytes(data[24:27], "little")
                h = 1 + int.from_bytes(data[27:30], "little")
                return w, h
            if data[12:16] == b"VP8 ":
                w, h = struct.unpack("<HH", data[26:30])
                return int(w & 0x3FFF), int(h & 0x3FFF)
            if data[12:16] == b"VP8L":
                b0, b1, b2, b3 = data[21:25]
                w = 1 + (((b1 & 0x3F) << 8) | b0)
                h = 1 + (((b3 & 0x0F) << 10) | (b2 << 2) | ((b1 & 0xC0) >> 6))
                return w, h
    except Exception:
        pass
    return 0, 0


def _mini_thumbnail(data: bytes, dest: str) -> bool:
    """Thumbnail PNG kecil tanpa Pillow: skala nearest-neighbor piksel mentah.

    Hanya untuk PNG 8-bit non-interlaced (RGB/RGBA/gray). Selain itu False,
    dan aplikasi memuat gambar aslinya.
    """
    try:
        if not data.startswith(b"\x89PNG\r\n\x1a\n"):
            return False
        w, h = _dims(data)
        pos, idat, ihdr = 8, b"", b""
        while pos + 8 <= len(data):
            ln = struct.unpack(">I", data[pos:pos + 4])[0]
            tag = data[pos + 4:pos + 8]
            body = data[pos + 8:pos + 8 + ln]
            if tag == b"IHDR":
                ihdr = body
            elif tag == b"IDAT":
                idat += body
            elif tag == b"IEND":
                break
            pos += 12 + ln
        if len(ihdr) < 13:
            return False
        bit, color, _, _, interlace = ihdr[8], ihdr[9], ihdr[10], ihdr[11], ihdr[12]
        if bit != 8 or interlace != 0 or color not in (0, 2, 4, 6):
            return False
        ch = {0: 1, 2: 3, 4: 2, 6: 4}[color]
        stride = w * ch
        raw = zlib.decompress(idat)
        prev = bytearray(stride)
        rows: list[bytearray] = []
        p = 0
        for _ in range(h):
            f = raw[p]
            p += 1
            line = bytearray(raw[p:p + stride])
            p += stride
            for i in range(stride):
                a = line[i - ch] if i >= ch else 0
                b = prev[i]
                c = prev[i - ch] if i >= ch else 0
                if f == 1:
                    line[i] = (line[i] + a) & 0xFF
                elif f == 2:
                    line[i] = (line[i] + b) & 0xFF
                elif f == 3:
                    line[i] = (line[i] + ((a + b) >> 1)) & 0xFF
                elif f == 4:
                    pa, pb, pc = abs(b - c), abs(a - c), abs(a + b - 2 * c)
                    pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                    line[i] = (line[i] + pr) & 0xFF
            rows.append(line)
            prev = line
        tw = min(160, w)
        th = max(1, round(h * tw / w))
        out = bytearray()
        for y in range(th):
            out.append(0)
            sy = min(h - 1, y * h // th)
            src = rows[sy]
            for x in range(tw):
                sx = min(w - 1, x * w // tw)
                o = sx * ch
                if ch >= 3:
                    out += bytes((src[o], src[o + 1], src[o + 2]))
                else:
                    g = src[o]
                    out += bytes((g, g, g))

        def chunk(tag: bytes, body: bytes) -> bytes:
            return (struct.pack(">I", len(body)) + tag + body
                    + struct.pack(">I", zlib.crc32(tag + body) & 0xFFFFFFFF))

        ih = struct.pack(">IIBBBBB", tw, th, 8, 2, 0, 0, 0)
        with open(dest, "wb") as f:
            f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ih)
                    + chunk(b"IDAT", zlib.compress(bytes(out), 6)) + chunk(b"IEND", b""))
        return True
    except Exception:
        return False


_ID_RX = re.compile(r"^[a-f0-9]{16,32}$")


def _dir(aid: str) -> str:
    if not _ID_RX.match(aid or ""):
        raise ValueError("attachment id tidak valid")
    return os.path.join(ROOT, aid)


def meta(aid: str) -> dict | None:
    try:
        d = _dir(aid)
    except ValueError:
        return None
    try:
        with open(os.path.join(d, "meta.json"), "r", encoding="utf-8") as f:
            return json.load(f)
    except (OSError, json.JSONDecodeError):
        return None


def path_of(aid: str) -> str | None:
    try:
        p = os.path.join(_dir(aid), "file")
    except ValueError:
        return None
    return p if os.path.isfile(p) else None


def thumb_of(aid: str) -> str | None:
    try:
        d = _dir(aid)
    except ValueError:
        return None
    for name in ("thumb.jpg", "thumb.png"):
        p = os.path.join(d, name)
        if os.path.isfile(p):
            return p
    return None


def save(data: bytes, file_name: str, mime_hint: str = "", session_id: str = "",
         source: str = "upload") -> Attachment:
    """Simpan satu lampiran. Melempar ValueError dengan pesan jelas bila ditolak."""
    import hashlib

    if not data:
        raise ValueError("file kosong")
    if len(data) > MAX_BYTES:
        raise ValueError(f"file terlalu besar ({len(data)} byte, maks {MAX_BYTES})")

    mime = _sig(data[:64]) or ""
    if mime not in ALLOWED:
        # petunjuk klien hanya dipakai kalau isinya teks (tidak bisa dibedakan)
        if mime == "text/plain" and mime_hint in ALLOWED:
            mime = mime_hint
        else:
            raise ValueError(
                f"jenis file tidak didukung (terdeteksi: {mime or 'tidak dikenal'}). "
                f"Yang diterima: {', '.join(sorted(ALLOWED))}")

    name = os.path.basename(file_name or "lampiran").replace("\x00", "")[:120] or "lampiran"
    if not os.path.splitext(name)[1]:
        name += ALLOWED[mime]

    aid = secrets.token_hex(12)
    d = os.path.join(ROOT, aid)
    os.makedirs(d, mode=0o700, exist_ok=True)
    file_path = os.path.join(d, "file")
    with open(file_path, "wb") as f:
        f.write(data)
    os.chmod(file_path, 0o600)

    a = Attachment(
        attachment_id=aid, file_name=name, mime_type=mime, file_size=len(data),
        session_id=session_id, sha256=hashlib.sha256(data).hexdigest(), source=source,
    )
    if mime in IMAGE_MIMES:
        a.width, a.height = _dims(data)
        thumb_path = os.path.join(d, "thumb.jpg")
        a.has_thumb = _thumb(file_path, mime, thumb_path)
        if not a.has_thumb:
            # tanpa Pillow: thumbnail PNG kecil dari header (JPEG tetap asli)
            thumb_path = os.path.join(d, "thumb.png")
            a.has_thumb = _mini_thumbnail(data, thumb_path)
        if not a.has_thumb:
            try:
                os.remove(thumb_path)
            except OSError:
                pass

    with open(os.path.join(d, "meta.json"), "w", encoding="utf-8") as f:
        json.dump(asdict(a), f, ensure_ascii=False)
    os.chmod(os.path.join(d, "meta.json"), 0o600)
    return a


def used_ids() -> set[str]:
    """Kumpulkan semua attachment_id yang dirujuk percakapan tersimpan."""
    used: set[str] = set()
    sdir = os.path.join(HOME, "sessions")
    try:
        names = os.listdir(sdir)
    except OSError:
        return used
    for n in names:
        if not n.endswith(".json"):
            continue
        try:
            with open(os.path.join(sdir, n), "r", encoding="utf-8") as f:
                rec = json.load(f)
        except (OSError, json.JSONDecodeError):
            continue
        for m in rec.get("messages") or []:
            for a in m.get("attachments") or []:
                aid = (a or {}).get("attachment_id")
                if aid:
                    used.add(str(aid))
    return used


def sweep(days: int = RETENTION_DAYS, dry_run: bool = False) -> dict:
    """Hapus lampiran yatim yang lebih tua dari `days`. Kembalikan ringkasan."""
    used = used_ids()
    cutoff = time.time() - days * 86400
    removed, kept, freed = 0, 0, 0
    try:
        names = os.listdir(ROOT)
    except OSError:
        return {"removed": 0, "kept": 0, "freed_bytes": 0, "used": len(used)}
    for aid in names:
        m = meta(aid)
        if m is None:
            continue
        created = float(m.get("created_at") or 0)
        if aid in used or created > cutoff:
            kept += 1
            continue
        size = int(m.get("file_size") or 0)
        if not dry_run:
            import shutil
            shutil.rmtree(os.path.join(ROOT, aid), ignore_errors=True)
        removed += 1
        freed += size
    return {"removed": removed, "kept": kept, "freed_bytes": freed, "used": len(used)}


def stats() -> dict:
    count, total = 0, 0
    try:
        for aid in os.listdir(ROOT):
            m = meta(aid)
            if m:
                count += 1
                total += int(m.get("file_size") or 0)
    except OSError:
        pass
    return {"count": count, "bytes": total, "max_bytes": MAX_BYTES,
            "retention_days": RETENTION_DAYS, "allowed": sorted(ALLOWED)}
