"""
browser.py — browser web sungguhan untuk Myosa (v3.1.0 / app v8.2.0).

Kenapa ada modul ini
--------------------
Sebelumnya pencarian web (`chatplus.web_search`) hanya memakai urllib ke
html.duckduckgo.com. Itu sering gagal: DDG memblokir bot, halaman hasil
butuh JavaScript, dan halaman modern tidak bisa dibaca tanpa render.

Modul ini memakai Chromium sungguhan lewat Playwright:
    1. Buka mesin pencari (Bing, lalu DuckDuckGo sebagai cadangan) di browser
       headless, tunggu hasil dirender, ambil tautan + cuplikan.
    2. Buka halaman hasil teratas di browser yang sama, tunggu render,
       ambil judul + teks bersih.
    3. Kalau Playwright/Chromium tidak tersedia atau gagal, JATUH ke HTTP
       biasa (chatplus) — hasil tetap ada, dan `engine` melaporkan jalur mana
       yang dipakai (tidak mengarang).

Semua fungsi di sini sinkron (dipakai tool agent yang berjalan di thread
executor). Setiap panggilan membuka & menutup browser sendiri supaya tidak
ada state yang bocor antar-permintaan.
"""
from __future__ import annotations

import asyncio
import glob
import os
import re
import time
import urllib.parse

UA = ("Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) "
      "Chrome/131.0.0.0 Safari/537.36")

# Mesin pencari diuji langsung dari VPS ini (v3.1.0):
#   bing   -> kadang halaman tanpa hasil (rate limit)
#   ddg    -> 403 untuk IP server
#   brave  -> 429, ecosia -> 403, yandex -> captcha
#   yahoo  -> 200 dan hasilnya lengkap  <-- mesin utama
#   marginalia -> 200 (indeks kecil, cadangan terakhir)
ENGINES = {
    "yahoo": "https://search.yahoo.com/search?p={q}",
    "bing": "https://www.bing.com/search?q={q}",
    "marginalia": "https://search.marginalia.nu/search?query={q}",
}

# Parameter `setlang/cc` membuat Bing mengembalikan halaman kosong tanpa hasil
# (terbukti saat uji: b_algo=0). Pakai URL polos + tunggu hasil dirender.
def _decode_bing_url(url: str) -> str:
    """Bing membungkus tautan di /ck/a?...&u=a1<base64url>. Buka tautan aslinya."""
    import base64
    m = re.search(r"[?&]u=a1([A-Za-z0-9_\-]+)", url or "")
    if not m:
        return url
    raw = m.group(1)
    raw += "=" * (-len(raw) % 4)
    try:
        return base64.urlsafe_b64decode(raw).decode("utf-8", "replace")
    except Exception:  # noqa: BLE001
        return url

# Batas teks halaman yang dikembalikan (cukup untuk konteks model, tidak raksasa).
PAGE_CHARS = 6000
SEARCH_TIMEOUT_MS = 25000
PAGE_TIMEOUT_MS = 20000

_last_engine = ""
_last_error = ""


def _find_chromium() -> str | None:
    """Cari biner Chromium yang sudah terpasang di mesin ini (tanpa unduh)."""
    env = os.environ.get("MYOSA_CHROMIUM", "").strip()
    if env and os.path.isfile(env):
        return env
    home = os.path.expanduser("~")
    patterns = [
        os.path.join(home, ".cache/ms-playwright/chromium_headless_shell-*/"
                           "chrome-headless-shell-linux64/chrome-headless-shell"),
        os.path.join(home, ".cache/ms-playwright/chromium-*/chrome-linux64/chrome"),
        "/usr/bin/chromium", "/usr/bin/chromium-browser", "/usr/bin/google-chrome",
    ]
    for pat in patterns:
        hits = sorted(glob.glob(pat))
        if hits:
            return hits[-1]
    return None


def available() -> dict:
    """Apakah browser sungguhan bisa dipakai di mesin ini (bukan tebakan)."""
    try:
        import playwright  # noqa: F401
    except Exception as e:  # noqa: BLE001
        return {"ok": False, "reason": f"playwright tidak terpasang: {type(e).__name__}"}
    exe = _find_chromium()
    if not exe:
        return {"ok": False, "reason": "biner Chromium tidak ditemukan"}
    return {"ok": True, "chromium": exe, "engine": "playwright+chromium"}


def _clean(text: str, limit: int = PAGE_CHARS) -> str:
    text = re.sub(r"[ \t]+", " ", text or "")
    text = re.sub(r"\n\s*\n+", "\n\n", text)
    return text.strip()[:limit]


async def _extract(page, limit: int = PAGE_CHARS) -> str:
    """Ambil teks bersih dari halaman yang sudah dirender browser."""
    # innerText bisa kosong pada elemen tak terlihat; textContent selalu ada.
    js = """() => {
        const drop = ['script','style','noscript','svg','nav','footer','header'];
        const clone = document.body ? document.body.cloneNode(true) : null;
        if (!clone) return '';
        drop.forEach(t => clone.querySelectorAll(t).forEach(n => n.remove()));
        const it = (clone.innerText || '').trim();
        return it.length > 40 ? it : (clone.textContent || '');
    }"""
    txt = ""
    for _ in range(3):
        try:
            txt = await page.evaluate(js)
        except Exception:  # noqa: BLE001
            txt = ""
        if (txt or "").strip():
            break
        # bingkai (iframe) kadang memuat isi utama
        try:
            for fr in page.frames[1:]:
                t = await fr.evaluate(js)
                if (t or "").strip():
                    txt = t
                    break
        except Exception:  # noqa: BLE001
            pass
        if (txt or "").strip():
            break
        await page.wait_for_timeout(700)
    return _clean(txt or "", limit)


async def _yahoo(page, q: str, n: int) -> list[dict]:
    await page.goto(ENGINES["yahoo"].format(q=urllib.parse.quote_plus(q)),
                    timeout=SEARCH_TIMEOUT_MS, wait_until="domcontentloaded")
    try:
        await page.wait_for_selector("div.algo", timeout=10000)
    except Exception:  # noqa: BLE001
        pass
    await page.wait_for_timeout(800)
    rows = await page.evaluate(
        """() => Array.from(document.querySelectorAll('div.algo')).map(d => {
            const a = d.querySelector('h3 a') || d.querySelector('a');
            const p = d.querySelector('.compText') || d.querySelector('p');
            return {title: a ? a.innerText : '', url: a ? a.href : '',
                    snippet: p ? p.innerText : ''};
        })"""
    )
    out: list[dict] = []
    for r in rows or []:
        url = (r.get("url") or "").strip()
        if not url.startswith("http") or "search.yahoo.com" in url:
            continue
        if any(x["url"] == url for x in out):
            continue
        title = _clean((r.get("title") or "").split("\n")[-1], 200)
        out.append({"title": title, "url": url,
                    "snippet": _clean(r.get("snippet") or "", 400)})
        if len(out) >= n:
            break
    return out


async def _marginalia(page, q: str, n: int) -> list[dict]:
    await page.goto(ENGINES["marginalia"].format(q=urllib.parse.quote_plus(q)),
                    timeout=SEARCH_TIMEOUT_MS, wait_until="domcontentloaded")
    await page.wait_for_timeout(1200)
    rows = await page.evaluate(
        """() => Array.from(document.querySelectorAll('a[href^="http"]')).map(a => ({
            title: a.innerText || '', url: a.href,
            snippet: (a.closest('div') ? a.closest('div').innerText : '')}))"""
    )
    out: list[dict] = []
    for r in rows or []:
        url = (r.get("url") or "").strip()
        if not url.startswith("http") or "marginalia.nu" in url:
            continue
        if any(x["url"] == url for x in out):
            continue
        out.append({"title": _clean(r.get("title") or url, 200), "url": url,
                    "snippet": _clean(r.get("snippet") or "", 400)})
        if len(out) >= n:
            break
    return out


async def _bing(page, q: str, n: int) -> list[dict]:
    await page.goto(ENGINES["bing"].format(q=urllib.parse.quote(q)),
                    timeout=SEARCH_TIMEOUT_MS, wait_until="domcontentloaded")
    try:
        await page.wait_for_selector("li.b_algo", timeout=12000)
    except Exception:  # noqa: BLE001
        pass
    await page.wait_for_timeout(1200)
    rows = await page.evaluate(
        """() => Array.from(document.querySelectorAll('li.b_algo')).map(li => {
            const a = li.querySelector('h2 a');
            const p = li.querySelector('.b_caption p, p');
            return {title: a ? a.innerText : '', url: a ? a.href : '',
                    snippet: p ? p.innerText : ''};
        })"""
    )
    out: list[dict] = []
    for r in rows or []:
        url = (r.get("url") or "").strip()
        if not url.startswith("http"):
            continue
        url = _decode_bing_url(url)
        if "bing.com/ck/a" in url or any(x["url"] == url for x in out):
            continue
        out.append({"title": _clean(r.get("title") or "", 200),
                    "url": url,
                    "snippet": _clean(r.get("snippet") or "", 400)})
        if len(out) >= n:
            break
    return out


async def _run(query: str, n: int, fetch_top: int, engine: str) -> dict:
    global _last_engine
    from playwright.async_api import async_playwright

    exe = _find_chromium()
    results: list[dict] = []
    used = ""
    async with async_playwright() as p:
        b = await p.chromium.launch(
            headless=True, executable_path=exe,
            args=["--no-sandbox", "--disable-dev-shm-usage", "--disable-gpu"],
        )
        try:
            ctx = await b.new_context(user_agent=UA, locale="id-ID",
                                      viewport={"width": 1280, "height": 900})
            page = await ctx.new_page()
            order = [engine] if engine in ENGINES else ["yahoo", "bing", "marginalia"]
            for attempt in range(2):
                for name in order:
                    try:
                        fn = {"yahoo": _yahoo, "bing": _bing,
                              "marginalia": _marginalia}[name]
                        results = await fn(page, query, n)
                        if results:
                            used = name
                            break
                    except Exception:  # noqa: BLE001
                        continue
                if results:
                    break
                # Bing kadang mengembalikan halaman tanpa hasil (rate limit).
                # Beri jeda lalu coba sekali lagi, halaman baru.
                await page.wait_for_timeout(1500)
                try:
                    await page.goto("about:blank")
                except Exception:  # noqa: BLE001
                    pass
            if not results:
                return {"query": query, "count": 0, "results": [], "engine": "",
                        "browser": True}
            for i, r in enumerate(results):
                r["index"] = i + 1
                r["content"] = ""
            # Baca halaman teratas dengan browser yang sama (render JS ikut).
            for r in results[:max(0, min(fetch_top, len(results)))]:
                try:
                    await page.goto(r["url"], timeout=PAGE_TIMEOUT_MS,
                                    wait_until="domcontentloaded")
                    await page.wait_for_timeout(900)
                    r["content"] = await _extract(page)
                    if not r["title"]:
                        r["title"] = _clean(await page.title(), 200)
                except Exception as e:  # noqa: BLE001
                    r["content"] = f"(gagal membaca halaman: {type(e).__name__})"
            return {"query": query, "count": len(results), "results": results,
                    "engine": used, "browser": True}
        finally:
            try:
                await b.close()
            except Exception:  # noqa: BLE001
                pass


def search(query: str, n: int = 5, fetch_top: int = 2, engine: str = "") -> dict:
    """Cari di web dengan browser sungguhan. Raise RuntimeError bila gagal total."""
    global _last_engine, _last_error
    q = (query or "").strip()
    if not q:
        raise ValueError("kata kunci kosong")
    n = max(1, min(int(n or 5), 10))
    fetch_top = max(0, min(int(fetch_top or 0), 4))
    eng = (engine or "").strip().lower()
    if eng == "auto":
        eng = ""
    t0 = time.time()
    try:
        data = asyncio.run(_run(q, n, fetch_top, eng))
        _last_engine = data.get("engine") or ""
        data["elapsed"] = round(time.time() - t0, 2)
        _last_error = ""
        return data
    except ValueError:
        raise
    except Exception as e:  # noqa: BLE001
        _last_error = f"{type(e).__name__}: {e}"
        raise RuntimeError(f"browser gagal: {_last_error}") from e


def open_page(url: str, limit: int = PAGE_CHARS) -> dict:
    """Buka satu halaman di browser sungguhan, kembalikan judul + teks."""
    if not re.match(r"^https?://", url or ""):
        raise ValueError("url harus http/https")
    t0 = time.time()

    async def _go() -> dict:
        from playwright.async_api import async_playwright
        async with async_playwright() as p:
            b = await p.chromium.launch(headless=True, executable_path=_find_chromium(),
                                        args=["--no-sandbox", "--disable-dev-shm-usage"])
            try:
                ctx = await b.new_context(user_agent=UA, locale="id-ID")
                page = await ctx.new_page()
                resp = await page.goto(url, timeout=PAGE_TIMEOUT_MS,
                                       wait_until="domcontentloaded")
                await page.wait_for_timeout(900)
                text = await _extract(page, limit)
                if len(text) < 200:
                    # situs berat JS: tunggu jaringan tenang lalu coba lagi
                    try:
                        await page.wait_for_load_state("networkidle", timeout=8000)
                    except Exception:  # noqa: BLE001
                        pass
                    await page.wait_for_timeout(800)
                    text = await _extract(page, limit)
                return {"ok": True, "url": page.url, "title": await page.title(),
                        "status": resp.status if resp else 0, "text": text,
                        "words": len(text.split())}
            finally:
                try:
                    await b.close()
                except Exception:  # noqa: BLE001
                    pass

    data = asyncio.run(_go())
    data["elapsed"] = round(time.time() - t0, 2)
    return data


def stats() -> dict:
    return {"available": available(), "last_engine": _last_engine,
            "last_error": _last_error}
