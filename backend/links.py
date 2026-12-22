"""
links.py - "Ambil info dari link" untuk Myosa Backend V3.0.0 (v7.5.0).

Satu tautan masuk -> Myosa membaca halaman, lalu melaporkan FAKTA nyata:
    url akhir (setelah redirect), judul, deskripsi, situs, tipe konten,
    ukuran, waktu baca, jumlah tautan/gambar, serta cuplikan teks.

Dipakai:
    * tombol "Link" di aplikasi (mengirim URL ke agent sebagai konteks),
    * tool agent `link_info` / `web_fetch`,
    * endpoint REST POST /api/link.

Tidak mengarang: kalau halaman tidak bisa dibaca (403, timeout, bukan http),
kembalikan {"ok": false, "error": "..."} dengan alasannya.
"""
from __future__ import annotations

import re
import time
import urllib.parse

import chatplus

MAX_BYTES = 2_000_000


def _meta(html: str, name: str) -> str:
    for pat in (
        rf'<meta[^>]+(?:name|property)=["\']{re.escape(name)}["\'][^>]+content=["\']([^"\']*)["\']',
        rf'<meta[^>]+content=["\']([^"\']*)["\'][^>]+(?:name|property)=["\']{re.escape(name)}["\']',
    ):
        m = re.search(pat, html, re.I | re.S)
        if m:
            return chatplus.strip_html(m.group(1), 300).strip()
    return ""


def _title(html: str) -> str:
    m = re.search(r"<title[^>]*>(.*?)</title>", html, re.I | re.S)
    if m:
        return chatplus.strip_html(m.group(1), 200).strip()
    return _meta(html, "og:title") or _meta(html, "twitter:title")


def link_info(url: str, timeout: float = 15.0, excerpt: int = 1200) -> dict:
    """Baca satu URL dan kembalikan fakta terstruktur tentang halaman itu."""
    u = (url or "").strip()
    if not u:
        raise ValueError("url kosong")
    if not re.match(r"^https?://", u, re.I):
        raise ValueError("hanya URL http/https yang didukung")
    t0 = time.time()
    try:
        raw = chatplus._http_get(u, timeout=timeout)
    except Exception as e:  # noqa: BLE001
        return {"ok": False, "url": u, "error": f"{type(e).__name__}: {e}",
                "elapsed_ms": int((time.time() - t0) * 1000)}
    elapsed_ms = int((time.time() - t0) * 1000)
    html = raw[:MAX_BYTES]
    text = chatplus.strip_html(html, 8000)
    host = urllib.parse.urlparse(u).netloc
    title = _title(html)
    desc = (_meta(html, "description") or _meta(html, "og:description")
            or _meta(html, "twitter:description"))
    site = _meta(html, "og:site_name") or host
    ctype = "html"
    if re.match(r"^\s*<\?xml", html) or html.lstrip().startswith("<rss"):
        ctype = "xml/rss"
    words = len(text.split())
    links = len(re.findall(r"<a\s[^>]*href=", html, re.I))
    imgs = len(re.findall(r"<img\s", html, re.I))
    lang = ""
    m = re.search(r"<html[^>]+lang=[\"']([^\"']+)", html, re.I)
    if m:
        lang = m.group(1)[:12]
    return {
        "ok": True,
        "url": u,
        "host": host,
        "site": site,
        "title": title,
        "description": desc,
        "lang": lang,
        "content_type": ctype,
        "bytes": len(html),
        "words": words,
        "read_minutes": max(1, round(words / 200)),
        "links": links,
        "images": imgs,
        "elapsed_ms": elapsed_ms,
        "excerpt": text[:excerpt],
    }


def link_context(url: str, **kw) -> str:
    """Teks konteks siap kirim ke model (dipakai tombol Link di chat)."""
    info = link_info(url, **kw)
    if not info.get("ok"):
        return f"Gagal membaca link {url}: {info.get('error')}"
    lines = [
        f"Informasi dari link: {info['url']}",
        f"Judul   : {info['title'] or '(tidak ada)'}",
        f"Situs   : {info['site']}",
        f"Deskripsi: {info['description'] or '(tidak ada)'}",
        f"Konten  : {info['content_type']} · {info['bytes']} byte · "
        f"{info['words']} kata · ±{info['read_minutes']} menit baca · "
        f"{info['links']} tautan · {info['images']} gambar",
        "Cuplikan:",
        info["excerpt"],
    ]
    return "\n".join(lines)
