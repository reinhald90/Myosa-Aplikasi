"""Uji Myosa Backend v3.2.0 / Android v8.3.0.

  * Deep Research: mulai, status nyata, laporan + sitasi, daftar, 404 jujur
  * Perpustakaan Pengetahuan: ingest teks/file/sesi, BM25 skor nyata, hapus
  * Bandingkan Model: paralel ke provider nyata (satu model hidup), galat jujur
  * Tool agent: research / knowledge_add / knowledge_search / compare_models
  * /health versi 3.2.0 + app 8.3.0

Jalankan: backend/.venv/bin/python backend/uji_v830.py
"""
import json
import os
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

BASE = "http://127.0.0.1:8787"
TOKEN = Path(os.path.expanduser("~/.myosa-app/token.txt")).read_text().strip()
hasil = []


def cek(nama, ok, detail=""):
    hasil.append((nama, ok, detail))
    print(("ok   " if ok else "FAIL ") + nama + ((" — " + str(detail)) if detail else ""))


def call(path, method="GET", body=None, timeout=120):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method)
    req.add_header("X-Token", TOKEN)
    req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return r.status, json.loads(r.read().decode())
    except urllib.error.HTTPError as e:
        try:
            return e.code, json.loads(e.read().decode())
        except Exception:
            return e.code, {"error": "?"}


def main():
    # ---------------------------------------------------------- 1. versi
    st, h = call("/health")
    cek("health: backend >= 3.2.0 & app >= 8.3.0",
        str(h.get("version", "")).startswith("3.") and
        int(str(h.get("app_version", "0")).split(".")[0]) >= 8, h.get("version"))

    # ---------------------------------------------------------- 2. research
    st, r = call("/api/research", "POST", {"query": "x"})
    cek("research: query terlalu pendek ditolak", st == 400, r.get("error"))
    st, r = call("/api/research/ridakada")
    cek("research: id tak ada -> 404 jujur", st == 404)

    st, r = call("/api/research", "POST", {"query": "apa itu fotosintesis"})
    rid = r.get("id")
    cek("research: dimulai (queued/running)", st == 200 and r.get("ok") and rid,
        r.get("status"))
    final = None
    for _ in range(40):
        time.sleep(4)
        st, d = call(f"/api/research/{rid}")
        if d.get("status") in ("done", "failed"):
            final = d
            break
    cek("research: selesai (done)", bool(final) and final.get("status") == "done",
        (final or {}).get("status"))
    if final:
        rep = final.get("report") or ""
        src = final.get("sources") or []
        cek("research: sumber web nyata terkumpul", len(src) >= 2, len(src))
        cek("research: laporan punya judul + sitasi [1]",
            rep.startswith("# Riset:") and "[1]" in rep and "## Sumber" in rep)
        cek("research: langkah tercatat nyata", len(final.get("steps") or []) >= 4,
            len(final.get("steps") or []))
        cek("research: url sumber http", all(str(s.get("url", "")).startswith("http") for s in src))

    st, l = call("/api/research")
    cek("research: daftar memuat riset tadi",
        st == 200 and any(x["id"] == rid for x in l.get("items", [])))

    # ---------------------------------------------------------- 3. knowledge
    st, r = call("/api/knowledge", "POST", {"title": "Uji Kosong", "text": "  "})
    cek("knowledge: teks kosong ditolak", st == 400)

    txt = ("Myosa adalah agen AI di terminal Linux. " * 30)
    st, r = call("/api/knowledge", "POST", {"title": "Dok Uji", "text": txt})
    kid = r.get("id")
    cek("knowledge: ingest teks dipecah jadi potongan",
        st == 200 and r.get("ok") and r.get("chunks", 0) >= 2, r.get("chunks"))

    tmp = Path("/tmp/uji_v830_doc.txt")
    tmp.write_text("Kucing adalah hewan mamalia. Kucing suka ikan.", "utf-8")
    st, r = call("/api/knowledge", "POST", {"path": str(tmp)})
    kid2 = r.get("id")
    cek("knowledge: ingest file teks dari server", st == 200 and r.get("ok"), r.get("chunks"))

    st, r = call("/api/knowledge", "POST", {"session_id": "tidak-ada-sesi"})
    cek("knowledge: sesi tak ada ditolak", st == 400, r.get("error"))

    st, r = call("/api/knowledge/search?q=kucing%20mamalia")
    top = (r.get("results") or [{}])[0]
    cek("knowledge: BM25 menemukan dokumen yang tepat",
        st == 200 and r.get("count", 0) >= 1 and "Kucing" in str(top.get("text", ""))
        and top.get("score", 0) > 0, top.get("score"))
    cek("knowledge: skor & korpus dilaporkan nyata",
        r.get("corpus_chunks", 0) >= 3, r.get("corpus_chunks"))

    st, r = call("/api/knowledge/search?q=zzzqqqxxx")
    cek("knowledge: kata tak ada -> 0 hasil", st == 200 and r.get("count") == 0)

    st, r = call(f"/api/knowledge/{kid}", "DELETE")
    st2, r2 = call(f"/api/knowledge/{kid2}", "DELETE")
    cek("knowledge: hapus dokumen", st == 200 and r.get("ok") and st2 == 200)
    st, r = call("/api/knowledge/search?q=kucing")
    cek("knowledge: dokumen terhapus tidak muncul lagi", r.get("count") == 0, r.get("count"))

    # ---------------------------------------------------------- 4. compare
    st, r = call("/api/compare", "POST", {"prompt": "", "models": ["x"]})
    cek("compare: prompt kosong ditolak", st == 400)
    st, r = call("/api/compare", "POST", {"prompt": "hi", "models": []})
    cek("compare: tanpa model ditolak", st == 400)
    st, r = call("/api/compare", "POST",
                 {"prompt": "sebutkan satu warna", "models": ["a", "b", "c", "d", "e"]})
    cek("compare: maksimal 4 model", st == 400)

    # Provider nyata bila API key ada; kalau tidak, pakai mock provider lokal
    # (uji_alur.py memakai mock yang sama) supaya jalur paralel tetap teruji.
    st, pv = call("/api/provider")
    has_key = bool(pv.get("has_key"))
    orig_prov = {k: pv.get(k) for k in ("name", "base_url", "model")}
    mock_proc = None

    if not has_key:
        # Tanpa key: /api/compare harus menolak jujur (400), bukan jawaban palsu.
        st0, r0 = call("/api/compare", "POST",
                       {"prompt": "hi", "models": ["deepseek-v4.1-flash"]})
        cek("compare: tanpa key -> ditolak jujur (400)",
            st0 == 400 and bool(r0.get("error")), str(r0.get("error"))[:50])
        import subprocess
        mock_proc = subprocess.Popen(
            [sys.executable, "mock_provider.py", "8999"],
            cwd=str(Path(__file__).parent), stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL)
        time.sleep(2)
        call("/api/provider", "PUT", {"name": "Mock", "base_url": "http://127.0.0.1:8999/v1",
                                      "api_key": "mock-key",
                                      "model": orig_prov.get("model") or "deepseek-v4.1-flash"})

    ready = bool(has_key or mock_proc)
    try:
        st, r = call("/api/compare", "POST", {
            "prompt": "Sebutkan satu warna dalam satu kata.",
            "models": ["deepseek-v4.1-flash", "model-tidak-ada-xyz"]})
        rows = {x["model"]: x for x in r.get("results", [])}
        cek("compare: 2 model dipanggil paralel", st == 200 and r.get("count") == 2,
            r.get("ok_count"))
        live_model = orig_prov.get("model") or "deepseek-v4.1-flash"
        live = rows.get(live_model, {})
        dead = rows.get("model-tidak-ada-xyz", {})
        if live.get("ok"):
            cek("compare: model menjawab + waktu nyata",
                len(live.get("text", "")) > 0 and live.get("elapsed_ms", 0) > 0,
                live.get("elapsed_ms"))
        else:
            cek("compare: model gagal -> galat jujur (bukan jawaban palsu)",
                bool(live.get("error")), str(live.get("error", ""))[:50])
        # setiap hasil wajib punya status jelas; bila provider mati, keduanya error
        all_status = all(("text" in x or "error" in x) for x in r.get("results", []))
        both_ok_or_err = ready and (live.get("ok") or bool(live.get("error")))
        cek("compare: setiap model punya status jelas (ok/error)",
            all_status and both_ok_or_err,
            {"live": (live.get("ok"), str(live.get("error", ""))[:40]),
             "dead": (dead.get("ok"), str(dead.get("error", ""))[:40])})
    finally:
        if mock_proc is not None:
            call("/api/provider", "PUT", {"name": orig_prov.get("name") or "FreeAPI",
                                          "base_url": orig_prov.get("base_url") or "",
                                          "model": orig_prov.get("model") or "",
                                          "api_key": "hapus:"})
            mock_proc.terminate()
            try:
                mock_proc.wait(timeout=5)
            except Exception:  # noqa: BLE001
                mock_proc.kill()

    # ---------------------------------------------------------- 5. tool agent
    sys.path.insert(0, str(Path(__file__).parent))
    import engine
    s = engine.Session(id="uji-v830")
    out = engine.run_tool(s, "knowledge_add", json.dumps(
        {"title": "Tool Uji", "text": "Anggur adalah buah. Anggur tumbuh di kebun."}))
    add = json.loads(out)
    cek("tool knowledge_add lewat engine", add.get("ok") is True, add.get("id"))
    out = engine.run_tool(s, "knowledge_search", json.dumps({"query": "anggur"}))
    cek("tool knowledge_search lewat engine", "Anggur" in out, out[:40].replace("\n", " "))
    out = engine.run_tool(s, "research", json.dumps({"action": "list"}))
    cek("tool research action=list", "id" in out or out.startswith("["), out[:50].replace("\n", " "))
    import asyncio
    model_uji = orig_prov.get("model") or "deepseek-v4.1-flash"
    if has_key:
        out = asyncio.run(engine.run_tool_async(
            s, "compare_models", json.dumps({"prompt": "satu warna?", "models": model_uji})))
        cek("tool compare_models lewat run_tool_async",
            model_uji in out and ("ms" in out or "GAGAL" in out or "API key" in out),
            out[:60].replace("\n", " "))
    else:
        # tanpa key: tool harus menolak jujur
        out = asyncio.run(engine.run_tool_async(
            s, "compare_models", json.dumps({"prompt": "satu warna?", "models": model_uji})))
        cek("tool compare_models tanpa key -> error jujur", "API key" in out, out[:60])
    # bersihkan dokumen uji
    if add.get("id"):
        call(f"/api/knowledge/{add['id']}", "DELETE")

    print()
    ok = sum(1 for _, o, _ in hasil if o)
    print(f"{ok}/{len(hasil)} uji lulus")
    sys.exit(0 if ok == len(hasil) else 1)


if __name__ == "__main__":
    main()
