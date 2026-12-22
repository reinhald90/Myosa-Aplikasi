"""Uji media v8.0.0: batas lampiran 60 MB + MIME video/audio/pdf diterima."""
import io
import json
import os
import urllib.error
import urllib.request
from pathlib import Path

BASE = "http://127.0.0.1:8787"
TOKEN = Path(os.path.expanduser("~/.myosa-app/token.txt")).read_text().strip()
hasil = []


def cek(nama, ok, detail=""):
    hasil.append((nama, ok, detail))
    print(("ok   " if ok else "FAIL ") + nama + ((" — " + str(detail)) if detail else ""))


def upload(name: str, mime: str, data: bytes):
    boundary = "----myosaTest"
    body = b""
    body += f"--{boundary}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"{name}\"\r\n".encode()
    body += f"Content-Type: {mime}\r\n\r\n".encode()
    body += data + b"\r\n"
    body += f"--{boundary}--\r\n".encode()
    req = urllib.request.Request(BASE + "/api/attachments?session_id=uji-media",
                                 data=body, method="POST")
    req.add_header("X-Token", TOKEN)
    req.add_header("Content-Type", f"multipart/form-data; boundary={boundary}")
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            return r.status, json.loads(r.read().decode())
    except urllib.error.HTTPError as e:
        return e.code, {"error": e.read().decode()[:200]}


def main():
    # PNG kecil valid (1x1)
    png = bytes.fromhex(
        "89504e470d0a1a0a0000000d49484452000000010000000108060000001f15c4"
        "890000000a49444154789c6360000002000100" "05fe02fe" "0000000049454e44ae426082")
    st, r = upload("uji.png", "image/png", png)
    cek("gambar PNG diterima", st == 200 and r.get("ok") is True,
        (r.get("attachment") or {}).get("attachment_id"))

    # MP4: header ftyp
    mp4 = b"\x00\x00\x00\x18ftypmp42" + b"\x00" * 200
    st, r = upload("klip.mp4", "video/mp4", mp4)
    cek("video MP4 diterima", st == 200 and r.get("ok") is True,
        (r.get("attachment") or {}).get("mime_type"))

    # MP3: ID3 header
    mp3 = b"ID3\x03\x00\x00\x00\x00\x00\x00" + b"\x00" * 200
    st, r = upload("lagu.mp3", "audio/mpeg", mp3)
    cek("audio MP3 diterima", st == 200 and r.get("ok") is True)

    # PDF
    pdf = b"%PDF-1.4\n" + b"\x00" * 100
    st, r = upload("dok.pdf", "application/pdf", pdf)
    cek("PDF diterima", st == 200 and r.get("ok") is True)

    # teks
    st, r = upload("catatan.txt", "text/plain", b"halo dari uji media")
    cek("teks diterima", st == 200 and r.get("ok") is True)

    # batas ukuran baru: 60 MB (unggah 25 MB harus lolos; > 60 MB ditolak)
    big = b"\x00" * (25 * 1024 * 1024)
    st, r = upload("besar.bin", "video/mp4", b"\x00\x00\x00\x18ftypmp42" + big)
    cek("25 MB lolos (batas 60 MB)", st == 200 and r.get("ok") is True,
        st if st != 200 else "ok")

    # jenis tidak dikenal ditolak
    st, r = upload("aneh.exe", "application/octet-stream", b"MZ" + b"\x00" * 50)
    cek("jenis tidak dikenal ditolak", st in (415, 400), st)

    # statistik
    req = urllib.request.Request(BASE + "/api/attachments")
    req.add_header("X-Token", TOKEN)
    with urllib.request.urlopen(req, timeout=20) as r:
        stats = json.loads(r.read().decode())
    cek("statistik max_bytes = 60 MB", stats.get("max_bytes") == 60 * 1024 * 1024,
        stats.get("max_bytes"))

    ok = sum(1 for _, o, _ in hasil if o)
    print(f"\n{ok}/{len(hasil)} lulus")
    return 0 if ok == len(hasil) else 1


if __name__ == "__main__":
    raise SystemExit(main())
