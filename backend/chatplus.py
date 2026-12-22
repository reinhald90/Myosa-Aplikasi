"""
chatplus.py - 5 fitur ala ChatGPT untuk Myosa App v4.0.0.

    1. Canvas / Artifacts : deteksi blok kode, HTML, dan Mermaid di jawaban
                            model lalu jadikan kartu artifact yang bisa
                            dipratinjau, disalin, dan diekspor.
    2. Branch / Fork      : cabangkan percakapan dari pesan tertentu (edit &
                            kirim ulang ala ChatGPT) menjadi sesi baru.
    3. Voice / Read Aloud : daftar suara TTS (dipakai aplikasi Android),
                            plus simpan preferensi auto-speak.
    4. Web Search         : cari web (DuckDuckGo HTML) + baca halaman,
                            hasilnya diberi sitasi bernomor [1], [2], ...
    5. Projects           : folder percakapan dengan instruksi bersama dan
                            berkas referensi; sesi bisa dimasukkan ke project.

Semua penyimpanan di ~/.myosa-app/*.json, tulis atomik.
"""
from __future__ import annotations

import html
import json
import os
import re
import time
import urllib.parse
import urllib.request
from pathlib import Path

APP_HOME = Path(os.path.expanduser("~/.myosa-app"))
PROJECTS_FILE = APP_HOME / "projects.json"
VOICE_FILE = APP_HOME / "voice.json"


def _load(path: Path, default):
    if path.exists():
        try:
            return json.loads(path.read_text("utf-8"))
        except Exception:
            pass
    return default


def _save(path: Path, obj) -> None:
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(obj, indent=2, ensure_ascii=False), "utf-8")
    try:
        os.chmod(tmp, 0o600)
    except OSError:
        pass
    os.replace(tmp, path)


# ================================================================= 1. Canvas

FENCE_RE = re.compile(r"```([A-Za-z0-9_+#.-]*)\s*\n(.*?)```", re.S)


def extract_artifacts(text: str) -> list[dict]:
    """Temukan blok kode yang layak jadi artifact (Canvas)."""
    out: list[dict] = []
    for i, m in enumerate(FENCE_RE.finditer(text or "")):
        lang = (m.group(1) or "").strip().lower()
        code = m.group(2).rstrip()
        if not code.strip():
            continue
        lines = code.count("\n") + 1
        kind = "code"
        if lang in ("html", "htm", "svg"):
            kind = "html"
        elif lang in ("mermaid", "mmd"):
            kind = "mermaid"
        elif lang in ("markdown", "md"):
            kind = "markdown"
        elif lines >= 8:
            kind = "code"
        else:
            # potongan pendek tetap artifact bila bahasanya jelas
            if lang not in ("", "text", "txt"):
                kind = "code"
            else:
                continue
        title = _artifact_title(lang, code, i)
        out.append({
            "id": f"a{i}-{abs(hash(code)) % 10**8}",
            "lang": lang or "text",
            "kind": kind,
            "title": title,
            "code": code,
            "lines": lines,
            "chars": len(code),
            "previewable": kind in ("html", "mermaid"),
        })
    return out


def _artifact_title(lang: str, code: str, idx: int) -> str:
    first = code.strip().splitlines()[0][:60] if code.strip() else ""
    if lang in ("html", "htm"):
        m = re.search(r"<title>(.*?)</title>", code, re.I | re.S)
        if m:
            return m.group(1).strip()[:60]
        return "Halaman HTML"
    if lang in ("mermaid", "mmd"):
        head = first.split()[0] if first else ""
        return f"Diagram {head}" if head else "Diagram Mermaid"
    if lang in ("python", "py"):
        m = re.search(r'^\s*def\s+(\w+)', code, re.M)
        if m:
            return f"{m.group(1)}.py"
    if lang in ("js", "javascript", "ts", "typescript"):
        m = re.search(r'function\s+(\w+)', code)
        if m:
            return f"{m.group(1)}.{lang}"
    return f"Artifact {idx + 1} ({lang or 'kode'})"


# ================================================================= 2. Branch

def fork_session(src_id: str, at_index: int | None = None,
                 new_title: str = "", keep_after: bool = False) -> dict:
    """Cabangkan percakapan. Salin pesan sampai `at_index` ke sesi baru.

    at_index: indeks pesan (0-based) di messages; None = salin semua.
    keep_after=False -> potong di at_index (inklusif); True -> salin semua
    dan tandai cabang dari at_index (untuk edit & kirim ulang).
    """
    import history
    rec = history.load(src_id)
    if not rec:
        raise ValueError("percakapan tidak ada")
    msgs = rec.get("messages") or []
    if at_index is None or at_index >= len(msgs):
        cut = list(msgs)
    else:
        cut = list(msgs[: at_index + 1]) if not keep_after else list(msgs)
    new_id = history.new_id()
    title = (new_title or "").strip() or f"{rec.get('title') or 'Percakapan'} (cabang)"
    child = history.create(new_id, mode=rec.get("mode", "dev"),
                           perm=int(rec.get("perm", 1)))
    child["title"] = history.title_from(title)
    child["messages"] = cut
    child["parent_id"] = src_id
    child["branched_at"] = at_index
    child["project_id"] = rec.get("project_id")
    history.save(child)
    return {"id": new_id, "title": child["title"], "messages": len(cut),
            "parent_id": src_id, "branched_at": at_index}


def branch_tree(sid: str) -> dict:
    """Tampilkan keluarga percakapan (induk + semua cabang)."""
    import history
    rec = history.load(sid)
    if not rec:
        raise ValueError("percakapan tidak ada")
    root = sid
    seen = set()
    while True:
        r = history.load(root)
        pid = (r or {}).get("parent_id")
        if not pid or pid in seen:
            break
        seen.add(pid)
        root = pid
    rows = []
    for r in history.all_records():
        if r.get("id") == root or r.get("parent_id") == root:
            rows.append({"id": r["id"], "title": r.get("title"),
                         "parent_id": r.get("parent_id"),
                         "branched_at": r.get("branched_at"),
                         "updated": r.get("updated", 0)})
    return {"root": root, "current": sid, "branches": rows}


# ================================================================= 3. Voice

DEFAULT_VOICE = {"auto_speak": False, "rate": 1.0, "pitch": 1.0,
                 "locale": "id-ID", "voice": ""}


def voice_get() -> dict:
    data = _load(VOICE_FILE, None)
    if not isinstance(data, dict):
        data = dict(DEFAULT_VOICE)
        _save(VOICE_FILE, data)
    for k, v in DEFAULT_VOICE.items():
        data.setdefault(k, v)
    return data


def voice_set(patch: dict) -> dict:
    data = voice_get()
    if "auto_speak" in patch:
        data["auto_speak"] = bool(patch["auto_speak"])
    if "rate" in patch:
        data["rate"] = max(0.5, min(2.0, float(patch["rate"])))
    if "pitch" in patch:
        data["pitch"] = max(0.5, min(2.0, float(patch["pitch"])))
    if patch.get("locale"):
        data["locale"] = str(patch["locale"])[:16]
    if "voice" in patch:
        data["voice"] = str(patch["voice"])[:64]
    _save(VOICE_FILE, data)
    return data


# ================================================================= 4. Web Search

UA = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) MyosaApp/4.0"
DDG = "https://html.duckduckgo.com/html/"


def _http_get(url: str, timeout: float = 15.0) -> str:
    req = urllib.request.Request(url, headers={"User-Agent": UA,
                                               "Accept-Language": "id,en;q=0.8"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        raw = r.read(2_000_000)
        charset = "utf-8"
        ct = r.headers.get("content-type", "")
        m = re.search(r"charset=([\w-]+)", ct)
        if m:
            charset = m.group(1)
        return raw.decode(charset, "replace")


def strip_html(page: str, limit: int = 4000) -> str:
    page = re.sub(r"(?is)<(script|style|noscript|svg)[^>]*>.*?</\1>", " ", page)
    page = re.sub(r"(?is)<br\s*/?>|</p>|</div>|</li>|</h\d>", "\n", page)
    page = re.sub(r"(?s)<[^>]+>", " ", page)
    page = html.unescape(page)
    page = re.sub(r"[ \t]+", " ", page)
    page = re.sub(r"\n\s*\n+", "\n\n", page).strip()
    return page[:limit]


def _browser_search(query: str, n: int, fetch_top: int, engine: str = "") -> dict | None:
    """Cari lewat browser sungguhan (browser.py). None bila browser tidak tersedia."""
    try:
        import browser as _browser
    except Exception:  # noqa: BLE001
        return None
    if not _browser.available().get("ok"):
        return None
    try:
        d = _browser.search(query, n=n, fetch_top=fetch_top, engine=engine)
        if d.get("results"):
            return d
    except Exception:  # noqa: BLE001
        pass
    return None


def web_search(query: str, n: int = 5, fetch_top: int = 2, engine: str = "") -> dict:
    """Cari di web dengan browser sungguhan (Chromium), jatuh ke HTTP bila gagal.

    v3.1.0: urutan sumber:
        1. browser.py (Playwright + Chromium) — mesin Yahoo/Bing/Marginalia,
           hasil dirender dan halaman teratas dibaca dengan browser yang sama.
        2. HTTP biasa ke DuckDuckGo HTML (cadangan lama).
    Field `engine` di hasil menyebut sumber yang benar-benar dipakai:
    "browser:yahoo", "browser:bing", "browser:marginalia", "http:duckduckgo",
    atau "" bila tidak ada hasil.
    """
    q = (query or "").strip()
    if not q:
        raise ValueError("kata kunci kosong")
    d = _browser_search(q, n, fetch_top, engine)
    if d is not None:
        d["engine"] = "browser:" + (d.get("engine") or "chromium")
        d["browser"] = True
        return d
    try:
        page = _http_get(DDG + "?" + urllib.parse.urlencode({"q": q}))
    except Exception as e:  # noqa: BLE001
        raise RuntimeError(f"pencarian gagal: {type(e).__name__}: {e}") from e
    results: list[dict] = []
    # hasil DDG html: <a class="result__a" href="...">judul</a> ... snippet
    for m in re.finditer(r'<a[^>]+class="[^"]*result__a[^"]*"[^>]+href="([^"]+)"[^>]*>(.*?)</a>',
                         page, re.S):
        href = html.unescape(m.group(1))
        title = strip_html(m.group(2), 200).strip()
        if "duckduckgo.com" in href or not href.startswith("http"):
            # link redirect uddg=...
            mm = re.search(r"uddg=([^&]+)", href)
            if mm:
                href = urllib.parse.unquote(mm.group(1))
            else:
                continue
        if any(r["url"] == href for r in results):
            continue
        results.append({"title": title, "url": href, "snippet": "", "content": ""})
        if len(results) >= max(1, min(n, 10)):
            break
    # snippet setelah tiap hasil
    for r in results:
        idx = page.find(r["url"]) if r["url"] in page else -1
        window = page[max(0, idx): idx + 3000] if idx >= 0 else ""
        ms = re.search(r'class="[^"]*result__snippet[^"]*"[^>]*>(.*?)</a>', window, re.S)
        if ms:
            r["snippet"] = strip_html(ms.group(1), 400).strip()
    for i, r in enumerate(results[:max(0, fetch_top)]):
        try:
            body = strip_html(_http_get(r["url"], timeout=12.0), 3500)
            r["content"] = body
        except Exception as e:  # noqa: BLE001
            r["content"] = f"(gagal membaca halaman: {type(e).__name__})"
        r["index"] = i + 1
    for i, r in enumerate(results):
        r.setdefault("index", i + 1)
    return {"query": q, "count": len(results), "results": results,
            "engine": "http:duckduckgo" if results else "", "browser": False}


def web_context(query: str, n: int = 5, fetch_top: int = 2) -> str:
    """Teks konteks bersitasi untuk disuntik ke prompt model."""
    data = web_search(query, n=n, fetch_top=fetch_top)
    if not data["results"]:
        return f"(pencarian web untuk '{query}' tidak memberi hasil)"
    lines = [f"Hasil pencarian web untuk: {query}",
             "Gunakan sitasi bernomor [1], [2] sesuai sumbernya saat mengutip."]
    for r in data["results"]:
        lines.append(f"\n[{r['index']}] {r['title']}\n{r['url']}\n"
                     f"{r.get('snippet') or ''}\n{r.get('content') or ''}".strip())
    return "\n".join(lines)


# ================================================================= 5. Projects

def projects_list() -> list[dict]:
    data = _load(PROJECTS_FILE, [])
    return data if isinstance(data, list) else []


def project_get(pid: str) -> dict | None:
    for p in projects_list():
        if p.get("id") == pid:
            return p
    return None


def project_save(p: dict) -> dict:
    name = re.sub(r"\s+", " ", (p.get("name") or "").strip())[:60]
    if not name:
        raise ValueError("nama project wajib")
    rows = projects_list()
    pid = p.get("id") or f"p{int(time.time())}{os.getpid() % 1000}"
    entry = {
        "id": pid,
        "name": name,
        "desc": (p.get("desc") or "").strip()[:300],
        "instructions": (p.get("instructions") or "").strip()[:4000],
        "color": (p.get("color") or "#7C6CF0")[:9],
        "created": time.time(),
    }
    rows = [r for r in rows if r.get("id") != pid]
    rows.append(entry)
    _save(PROJECTS_FILE, rows)
    return entry


def project_delete(pid: str) -> bool:
    rows = projects_list()
    before = len(rows)
    rows = [r for r in rows if r.get("id") != pid]
    _save(PROJECTS_FILE, rows)
    # lepaskan sesi dari project
    import history
    for rec in history.all_records():
        if rec.get("project_id") == pid:
            rec["project_id"] = None
            history.save(rec)
    return len(rows) != before


def project_assign(sid: str, pid: str | None) -> dict:
    import history
    rec = history.load(sid)
    if not rec:
        raise ValueError("percakapan tidak ada")
    if pid and not project_get(pid):
        raise ValueError("project tidak ada")
    rec["project_id"] = pid
    history.save(rec)
    return {"ok": True, "session_id": sid, "project_id": pid}


def project_sessions(pid: str) -> list[dict]:
    import history
    out = []
    for rec in history.all_records():
        if rec.get("project_id") == pid:
            out.append(history.summary(rec))
    return out


def project_prompt(pid: str) -> str:
    p = project_get(pid) if pid else None
    if not p:
        return ""
    text = p.get("instructions") or ""
    if not text:
        return ""
    return f"## Project: {p['name']}\n{text}".strip()
