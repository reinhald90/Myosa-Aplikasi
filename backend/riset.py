"""
riset.py — Deep Research, Perpustakaan Pengetahuan (RAG lokal), Bandingkan Model.

Myosa Backend v3.2.0 / Android v8.3.0. Semua fungsi memakai data NYATA:

  1. Deep Research (/api/research)
     - Susun sub-pertanyaan dari query (tanpa model: template kata tanya).
     - Cari web dengan browser sungguhan (browser.search -> Chromium/Yahoo).
     - Baca halaman teratas (browser.search sudah mengembalikan teks halaman).
     - Petakan temuan ke sub-pertanyaan (skor kata kunci nyata).
     - Susun laporan Markdown dengan sitasi [n] + daftar sumber.
     - Bila provider AI tersedia, laporan bisa diperkaya model (opsional,
       `use_model=True`); kalau gagal, laporan template tetap jadi.
     - Berjalan sebagai task latar: status bisa dipantau (queued/running/done/
       failed), hasil disimpan di ~/.myosa-app/research/<id>.json.

  2. Perpustakaan Pengetahuan (/api/knowledge)
     - Ingest: teks, file teks di server, atau seluruh pesan sesi chat.
     - Pecah jadi potongan ~800 karakter (batas kalimat).
     - Indeks BM25 nyata (frekuensi kata + panjang dokumen + IDF), disimpan
       di ~/.myosa-app/knowledge/<id>.json dan dimuat ulang saat cari.
     - Cari: skor BM25, cuplikan, sumber. Hapus dokumen.

  3. Bandingkan Model (/api/compare)
     - Satu prompt dikirim paralel ke 2-4 model lewat provider yang sama
       (OpenAI-compatible / Anthropic / Gemini lewat providers.stream).
     - Hasil: jawaban, waktu (ms), token (bila dilaporkan), galat per model.
     - Tidak ada pemenang yang dikarang: yang ditampilkan hanya fakta
       (jawaban, durasi, panjang).
"""
from __future__ import annotations

import asyncio
import json
import os
import re
import time
import uuid
from pathlib import Path

HOME = Path(os.path.expanduser("~/.myosa-app"))
RESEARCH_DIR = HOME / "research"
KNOW_DIR = HOME / "knowledge"

MAX_PAGES_PER_SUBQ = 3
MAX_SOURCES = 12
CHUNK_CHARS = 800
CHUNK_OVERLAP = 120

# ------------------------------------------------------------------ util


def _load(path: Path, default):
    try:
        return json.loads(path.read_text("utf-8"))
    except Exception:  # noqa: BLE001
        return default


def _save(path: Path, obj) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(obj, ensure_ascii=False, indent=2), "utf-8")
    tmp.replace(path)


def _words(text: str) -> list[str]:
    return re.findall(r"[a-zA-Z0-9À-ÿ]+", (text or "").lower())


STOP = {
    "yang", "dan", "di", "ke", "dari", "untuk", "dengan", "pada", "adalah", "itu",
    "ini", "atau", "juga", "akan", "tidak", "bisa", "dalam", "oleh", "sebagai",
    "the", "a", "an", "of", "to", "in", "and", "or", "is", "are", "for", "on",
    "with", "how", "what", "why", "when", "where", "who", "apa", "bagaimana",
    "mengapa", "kapan", "siapa", "dimana", "berapa",
}


def _terms(text: str) -> list[str]:
    return [w for w in _words(text) if len(w) > 2 and w not in STOP]


# ================================================================= 1. RESEARCH

RESEARCH: dict[str, dict] = {}
_TASKS: dict[str, asyncio.Task] = {}


def _sub_questions(query: str) -> list[str]:
    """Sub-pertanyaan nyata dari query (template, tanpa model)."""
    q = re.sub(r"\s+", " ", (query or "").strip())
    if not q:
        return []
    q_low = q.lower()
    if q_low.startswith(("apa ", "apakah ", "siapa ", "kapan ", "dimana ", "di mana ")):
        base = q
    else:
        base = f"apa itu {q}"
    return [
        base,
        f"{q} penjelasan lengkap",
        f"{q} contoh dan penerapan",
        f"{q} terbaru 2026",
    ]


def _score_text(text: str, terms: list[str]) -> int:
    low = (text or "").lower()
    return sum(low.count(t) for t in terms)


def _build_report(query: str, subqs: list[str], sources: list[dict]) -> str:
    """Laporan Markdown dengan sitasi [n] dari sumber nyata."""
    lines = [f"# Riset: {query}", "",
             f"_Disusun {time.strftime('%Y-%m-%d %H:%M')} dari {len(sources)} sumber web nyata._", ""]
    lines.append("## Ringkasan")
    if sources:
        top = sources[0]
        lines.append(f"- Sumber utama: [{top['index']}] {top['title']} — {top['url']}")
        lines.append(f"- Total sumber dibaca: {len(sources)}")
    else:
        lines.append("- Tidak ada sumber yang berhasil dibaca.")
    lines.append("")
    lines.append("## Temuan per sub-pertanyaan")
    for i, sq in enumerate(subqs, 1):
        terms = _terms(sq)
        ranked = sorted(sources, key=lambda s: _score_text(
            (s.get("title") or "") + " " + (s.get("snippet") or "") + " " + (s.get("content") or ""),
            terms), reverse=True)
        lines.append(f"### {i}. {sq}")
        picked = [s for s in ranked if _score_text(
            (s.get("title") or "") + " " + (s.get("snippet") or "") + " " + (s.get("content") or ""),
            terms) > 0][:2] or ranked[:1]
        if not picked:
            lines.append("- (belum ada sumber yang cocok)")
        for s in picked:
            snippet = (s.get("snippet") or s.get("content") or "").strip().replace("\n", " ")
            snippet = re.sub(r"\s+", " ", snippet)[:280]
            lines.append(f"- {snippet} [{s['index']}]")
        lines.append("")
    lines.append("## Sumber")
    for s in sources:
        lines.append(f"[{s['index']}] {s['title']} — {s['url']}")
    return "\n".join(lines)


def _research_worker(rid: str, query: str, use_model: bool) -> None:
    """Jalankan riset di thread (dipanggil lewat asyncio.to_thread)."""
    job = RESEARCH.get(rid)
    if not job:
        return
    try:
        job["status"] = "running"
        job["started"] = time.time()
        subqs = _sub_questions(query)
        job["steps"].append({"at": time.time(), "step": "sub-pertanyaan",
                             "detail": f"{len(subqs)} sub-pertanyaan disusun"})
        import browser as webbrowser

        sources: list[dict] = []
        seen: set[str] = set()
        for sq in subqs:
            job["steps"].append({"at": time.time(), "step": "cari", "detail": sq})
            try:
                d = webbrowser.search(sq, n=4, fetch_top=MAX_PAGES_PER_SUBQ)
            except Exception as e:  # noqa: BLE001
                job["steps"].append({"at": time.time(), "step": "cari-gagal",
                                     "detail": f"{type(e).__name__}: {e}"})
                continue
            for r in d.get("results") or []:
                url = r.get("url") or ""
                if not url or url in seen:
                    continue
                seen.add(url)
                sources.append({"index": len(sources) + 1, "title": r.get("title") or url,
                                "url": url, "snippet": r.get("snippet") or "",
                                "content": (r.get("content") or "")[:4000],
                                "subq": sq})
                if len(sources) >= MAX_SOURCES:
                    break
            job["steps"].append({"at": time.time(), "step": "baca",
                                 "detail": f"{len(sources)} sumber terkumpul"})
            if len(sources) >= MAX_SOURCES:
                break
        job["sources"] = [{k: v for k, v in s.items() if k != "content"} for s in sources]
        report = _build_report(query, subqs, sources)
        if use_model and sources:
            try:
                job["steps"].append({"at": time.time(), "step": "model",
                                     "detail": "memperkaya laporan dengan model"})
                enriched = _model_enrich(query, report)
                if enriched:
                    report = enriched
            except Exception as e:  # noqa: BLE001
                job["steps"].append({"at": time.time(), "step": "model-gagal",
                                     "detail": f"{type(e).__name__}: {e}"})
        job["report"] = report
        job["status"] = "done"
        job["finished"] = time.time()
        _save(RESEARCH_DIR / f"{rid}.json", job)
    except Exception as e:  # noqa: BLE001
        job["status"] = "failed"
        job["error"] = f"{type(e).__name__}: {e}"
        job["finished"] = time.time()
        _save(RESEARCH_DIR / f"{rid}.json", job)


def _model_enrich(query: str, report: str) -> str:
    """Minta model merangkum laporan (sinkron, hanya bila provider siap)."""
    from openai import OpenAI
    cfg = _load(HOME / "config.json", {})
    prov = cfg.get("provider") or {}
    key = (prov.get("api_key") or "").strip()
    model = (prov.get("model") or "").strip()
    if not key or not model:
        return ""
    client = OpenAI(api_key=key, base_url=(prov.get("base_url") or "https://api.openai.com/v1").rstrip("/"))
    r = client.chat.completions.create(
        model=model,
        messages=[
            {"role": "system", "content": "Kamu penulis riset. Tulis ringkasan 5 poin "
                                          "berbahasa Indonesia dengan sitasi [n] sesuai laporan."},
            {"role": "user", "content": f"Query: {query}\n\nLaporan:\n{report[:6000]}"},
        ],
        max_tokens=600,
    )
    txt = (r.choices[0].message.content or "").strip()
    if not txt:
        return ""
    return f"# Riset: {query}\n\n## Ringkasan model\n{txt}\n\n---\n\n{report}"


def research_start(query: str, use_model: bool = False) -> dict:
    q = (query or "").strip()
    if len(q) < 3:
        return {"ok": False, "error": "query terlalu pendek (min 3 karakter)"}
    rid = "r" + uuid.uuid4().hex[:10]
    job = {"id": rid, "query": q, "status": "queued", "created": time.time(),
           "steps": [], "sources": [], "report": "", "use_model": bool(use_model),
           "error": ""}
    RESEARCH[rid] = job
    _save(RESEARCH_DIR / f"{rid}.json", job)

    async def _run() -> None:
        await asyncio.to_thread(_research_worker, rid, q, bool(use_model))

    try:
        loop = asyncio.get_running_loop()
        _TASKS[rid] = loop.create_task(_run())
    except RuntimeError:
        # dipanggil dari thread tanpa loop: jalankan sinkron
        _research_worker(rid, q, bool(use_model))
    return {"ok": True, "id": rid, "status": RESEARCH[rid]["status"], "query": q}


def research_get(rid: str) -> dict | None:
    if rid in RESEARCH:
        return RESEARCH[rid]
    p = RESEARCH_DIR / f"{re.sub(r'[^A-Za-z0-9_-]', '', rid)}.json"
    if p.is_file():
        return _load(p, None)
    return None


def research_list(limit: int = 20) -> list[dict]:
    rows: dict[str, dict] = {}
    if RESEARCH_DIR.is_dir():
        for f in RESEARCH_DIR.glob("*.json"):
            d = _load(f, None)
            if isinstance(d, dict) and d.get("id"):
                rows[d["id"]] = d
    for rid, d in RESEARCH.items():
        rows[rid] = d
    out = sorted(rows.values(), key=lambda r: r.get("created", 0), reverse=True)[:limit]
    return [{"id": r["id"], "query": r.get("query"), "status": r.get("status"),
             "created": r.get("created"), "sources": len(r.get("sources") or []),
             "steps": len(r.get("steps") or [])} for r in out]


# ================================================================= 2. KNOWLEDGE

def _chunk(text: str) -> list[str]:
    text = re.sub(r"\r\n", "\n", text or "").strip()
    if not text:
        return []
    if len(text) <= CHUNK_CHARS:
        return [text]
    out, start = [], 0
    while start < len(text):
        end = min(len(text), start + CHUNK_CHARS)
        if end < len(text):
            cut = max(text.rfind(". ", start, end), text.rfind("\n", start, end))
            if cut > start + CHUNK_CHARS // 2:
                end = cut + 1
        out.append(text[start:end].strip())
        start = max(end - CHUNK_OVERLAP, end)
    return [c for c in out if c]


def _kpath(kid: str) -> Path:
    return KNOW_DIR / f"{re.sub(r'[^A-Za-z0-9_-]', '', kid)}.json"


def knowledge_list() -> list[dict]:
    if not KNOW_DIR.is_dir():
        return []
    rows = []
    for f in sorted(KNOW_DIR.glob("*.json"), key=lambda p: p.stat().st_mtime, reverse=True):
        d = _load(f, None)
        if isinstance(d, dict):
            rows.append({"id": d.get("id"), "title": d.get("title"),
                         "source": d.get("source"), "chunks": len(d.get("chunks") or []),
                         "chars": d.get("chars", 0), "created": d.get("created")})
    return rows


def knowledge_add(title: str, text: str, source: str = "teks") -> dict:
    t = (text or "").strip()
    if not t:
        return {"ok": False, "error": "teks kosong"}
    kid = "k" + uuid.uuid4().hex[:10]
    chunks = _chunk(t)
    doc = {"id": kid, "title": (title or "Tanpa judul")[:120], "source": source,
           "chars": len(t), "created": time.time(), "chunks": chunks}
    _save(_kpath(kid), doc)
    return {"ok": True, "id": kid, "chunks": len(chunks), "chars": len(t)}


def knowledge_add_file(path: str, title: str = "") -> dict:
    p = Path(os.path.expanduser(path))
    if not p.is_file():
        return {"ok": False, "error": f"file tidak ada: {p}"}
    if p.stat().st_size > 2_000_000:
        return {"ok": False, "error": "file terlalu besar (maks 2 MB)"}
    raw = p.read_bytes()
    if b"\x00" in raw[:2048]:
        return {"ok": False, "error": "bukan file teks"}
    return knowledge_add(title or p.name, raw.decode("utf-8", "replace"), source=str(p))


def knowledge_add_session(sid: str) -> dict:
    import history
    rec = history.load(sid)
    if not rec:
        return {"ok": False, "error": "sesi tidak ada"}
    parts = []
    for m in rec.get("messages") or []:
        role = m.get("role")
        if role not in ("user", "assistant"):
            continue
        c = (m.get("content") or "").strip()
        if c:
            parts.append(f"[{role}] {c}")
    if not parts:
        return {"ok": False, "error": "sesi tidak punya pesan teks"}
    return knowledge_add(rec.get("title") or f"sesi {sid}", "\n\n".join(parts),
                         source=f"session:{sid}")


def knowledge_delete(kid: str) -> dict:
    p = _kpath(kid)
    if not p.is_file():
        return {"ok": False, "error": "dokumen tidak ada"}
    p.unlink()
    return {"ok": True, "deleted": kid}


def knowledge_search(query: str, limit: int = 5) -> dict:
    """Cari dengan BM25 nyata (k1=1.5, b=0.75) di seluruh potongan dokumen."""
    q_terms = _terms(query)
    if not q_terms:
        return {"ok": False, "error": "kata kunci kosong atau terlalu umum"}
    docs: list[dict] = []
    if KNOW_DIR.is_dir():
        for f in KNOW_DIR.glob("*.json"):
            d = _load(f, None)
            if isinstance(d, dict) and d.get("chunks"):
                docs.append(d)
    if not docs:
        return {"ok": True, "query": query, "count": 0, "results": [],
                "note": "perpustakaan kosong — tambah dokumen dulu"}
    # statistik korpus
    df: dict[str, int] = {}
    N = 0
    total_len = 0
    chunk_rows: list[tuple[dict, int, str, list[str]]] = []
    for d in docs:
        for i, c in enumerate(d["chunks"]):
            ws = _words(c)
            chunk_rows.append((d, i, c, ws))
            total_len += len(ws)
            N += 1
            for t in set(ws):
                df[t] = df.get(t, 0) + 1
    avgdl = total_len / max(1, N)
    k1, b = 1.5, 0.75
    scored = []
    for d, i, c, ws in chunk_rows:
        dl = len(ws)
        tf: dict[str, int] = {}
        for w in ws:
            tf[w] = tf.get(w, 0) + 1
        score = 0.0
        for t in q_terms:
            f = tf.get(t, 0)
            if not f:
                continue
            idf = __import__("math").log(1 + (N - df.get(t, 0) + 0.5) / (df.get(t, 0) + 0.5))
            score += idf * (f * (k1 + 1)) / (f + k1 * (1 - b + b * dl / max(avgdl, 1e-9)))
        if score > 0:
            scored.append({"score": round(score, 4), "doc_id": d["id"],
                           "title": d.get("title"), "source": d.get("source"),
                           "chunk": i, "text": c[:700]})
    scored.sort(key=lambda r: r["score"], reverse=True)
    return {"ok": True, "query": query, "count": len(scored[:limit]),
            "total_hits": len(scored), "corpus_chunks": N,
            "results": scored[:limit]}


# ================================================================= 3. COMPARE

async def compare_models(prompt: str, models: list[str], system: str = "",
                         max_tokens: int = 700) -> dict:
    """Kirim satu prompt ke beberapa model paralel. Hasil nyata + galat jujur."""
    p = (prompt or "").strip()
    if not p:
        return {"ok": False, "error": "prompt kosong"}
    ms = [m.strip() for m in (models or []) if m and m.strip()]
    if not ms:
        return {"ok": False, "error": "pilih minimal satu model"}
    if len(ms) > 4:
        return {"ok": False, "error": "maksimal 4 model per perbandingan"}

    cfg = _load(HOME / "config.json", {})
    prov = dict(cfg.get("provider") or {})
    if not (prov.get("api_key") or "").strip():
        return {"ok": False, "error": "API key provider belum diisi"}

    async def one(model: str) -> dict:
        import providers
        t0 = time.time()
        text, err = "", ""
        p2 = dict(prov)
        p2["model"] = model
        try:
            async for ev in providers.stream(p2, [{"role": "user", "content": p}],
                                             system or "Jawab singkat, akurat, bahasa Indonesia.",
                                             [], model):
                if ev.get("type") == "delta":
                    text += ev.get("text") or ""
                elif ev.get("type") == "error":
                    err = ev.get("message") or "galat provider"
        except Exception as e:  # noqa: BLE001
            err = f"{type(e).__name__}: {e}"
        ms_el = int((time.time() - t0) * 1000)
        res = {"model": model, "ok": bool(text) and not err, "text": text[:8000],
               "chars": len(text), "elapsed_ms": ms_el, "error": err}
        if res["ok"]:
            try:
                import features2
                features2.usage_record(model, len(_words(p)) * 2, len(_words(text)) * 2, "compare")
            except Exception:  # noqa: BLE001
                pass
        return res

    results = await asyncio.gather(*(one(m) for m in ms))
    ok_models = [r for r in results if r["ok"]]
    return {"ok": True, "prompt": p, "count": len(results),
            "ok_count": len(ok_models), "results": results,
            "note": ("semua model menjawab" if len(ok_models) == len(results)
                     else f"{len(results) - len(ok_models)} model gagal menjawab")}
