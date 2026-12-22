"""Uji Myosa Backend v3.1.0 / Android v8.2.0.

Yang diuji (semua lewat HTTP ke backend yang sedang jalan, data nyata):
  * cache_stats / cache_clean — HP (bridge palsu terhubung) & server
  * insight — angka nyata dari usage.json + sesi
  * templates — CRUD + render
  * search-all — sesi, catatan, file kerja
  * snapshot — create/list/restore/delete (tanpa rahasia)
  * browser web — /api/webbrowse cari (Chromium sungguhan) + buka URL
  * tool agent cache_stats (jalur engine, bridge palsu)

Jalankan: backend/.venv/bin/python backend/uji_v820.py
"""
import asyncio
import json
import os
import sys
import urllib.error
import urllib.request
from pathlib import Path

BASE = "http://127.0.0.1:8787"
TOKEN = Path(os.path.expanduser("~/.myosa-app/token.txt")).read_text().strip()
hasil = []


def cek(nama, ok, detail=""):
    hasil.append((nama, ok, detail))
    print(("ok   " if ok else "FAIL ") + nama + ((" — " + str(detail)) if detail else ""))


def call(path, method="GET", body=None, timeout=90):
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
    cek("health: backend >= 3.1.0 & app >= 8.2.0",
        str(h.get("version", "")).startswith("3.") and
        int(str(h.get("app_version", "0")).split(".")[0]) >= 8, h.get("version"))

    # ---------------------------------------------------------- 2. cache server
    st, c = call("/api/cache?source=server")
    srv = c.get("server") or {}
    parts = {p["name"]: p for p in srv.get("parts", [])}
    cek("cache: ukuran server terukur nyata", st == 200 and srv.get("total_bytes", 0) > 0,
        srv.get("total_bytes"))
    cek("cache: bagian sessions & attachments ada",
        "sessions" in parts and "attachments" in parts)
    cek("cache: angka cocok dengan disk",
        parts.get("sessions", {}).get("bytes") == _du(Path(os.path.expanduser(
            "~/.myosa-app/sessions"))), parts.get("sessions", {}).get("bytes"))
    st, c = call("/api/cache?source=phone")
    ph_err = str(c.get("phone", {}).get("error", ""))
    # Dua kemungkinan nyata: HP tidak tersambung, atau ada kanal WS yang
    # menolak op karena APK lama -> keduanya harus error jujur, bukan angka.
    cek("cache: HP error -> pesan jujur (bukan angka palsu)",
        st == 200 and c.get("phone", {}).get("ok") is False
        and ("tersambung" in ph_err.lower() or "tidak dikenal" in ph_err.lower()),
        ph_err[:70])

    # ---------------------------------------------------------- 3. cache via bridge palsu
    sys.path.insert(0, str(Path(__file__).parent))
    import v820

    class FakeBridge:
        connected = True

        def __init__(self):
            self.calls = []

        async def run(self, op, args):
            self.calls.append((op, args))
            if op == "native:cache_stats":
                return json.dumps({"ok": True, "total_bytes": 12345, "parts": [
                    {"name": "cache", "bytes": 12000, "files": 5},
                    {"name": "external_cache", "bytes": 345, "files": 1}]})
            if op == "native:cache_clean":
                return json.dumps({"ok": True, "freed_bytes": 12000, "freed_files": 5,
                                   "which": args.get("which"), "result": "ok"})
            return json.dumps({"ok": False, "error": "op tak dikenal"})

    fb = FakeBridge()
    r = asyncio.run(v820.cache_stats_phone(fb))
    cek("cache_stats HP (bridge): total_bytes dari HP",
        r.get("ok") and r.get("total_bytes") == 12345 and r.get("source") == "phone",
        r.get("total_bytes"))
    r = asyncio.run(v820.cache_clean_phone(fb, "cache"))
    cek("cache_clean HP (bridge): which diteruskan",
        r.get("ok") and fb.calls[-1] == ("native:cache_clean", {"which": "cache"}),
        fb.calls[-1])
    hist = v820.cache_history(5)
    cek("cache: riwayat permintaan tercatat", len(hist) >= 2, len(hist))

    # tool agent lewat engine (bridge palsu)
    import engine
    import device as dev
    orig = dev.BRIDGE
    dev.BRIDGE = fb
    try:
        s = engine.Session(id="uji-v820")
        out = asyncio.run(engine.run_tool_async(s, "cache_stats", "{}"))
    finally:
        dev.BRIDGE = orig
    cek("tool agent cache_stats memakai bridge nyata",
        "12345" in out and "server" in out, out[:60].replace("\n", " "))

    # ---------------------------------------------------------- 4. insight
    st, ins = call("/api/insight")
    usage_file = json.loads(Path(os.path.expanduser("~/.myosa-app/usage.json")).read_text())
    cek("insight: total usage = isi usage.json",
        st == 200 and ins["usage"]["total"] == usage_file.get("total"),
        ins["usage"]["total"].get("calls"))
    cek("insight: sesi dihitung nyata",
        ins["sessions"] == len(list(Path(os.path.expanduser("~/.myosa-app/sessions")).glob("*.json"))),
        ins["sessions"])
    cek("insight: daftar model + storage + tasks ada",
        bool(ins["usage"]["models"]) and ins["storage"]["total_bytes"] > 0 and "tasks" in ins)

    # ---------------------------------------------------------- 5. templates
    st, r = call("/api/templates", "POST", {
        "name": "Uji Template", "category": "uji",
        "prompt": "Halo {{nama}}, jelaskan {{topik}} singkat."})
    tid = (r.get("template") or {}).get("id")
    cek("template: simpan baru + variabel terdeteksi",
        st == 200 and r.get("ok") and r["template"]["vars"] == ["nama", "topik"], tid)
    st, r = call(f"/api/templates/{tid}/render", "POST",
                 {"values": {"nama": "Budi", "topik": "Linux"}})
    cek("template: render mengisi variabel",
        st == 200 and r.get("text") == "Halo Budi, jelaskan Linux singkat.",
        r.get("text"))
    st, r = call(f"/api/templates/{tid}/render", "POST", {"values": {"nama": "Budi"}})
    cek("template: variabel kurang dilaporkan", r.get("missing") == ["topik"])
    st, r = call(f"/api/templates/{tid}", "DELETE")
    cek("template: hapus", st == 200 and r.get("ok"))
    st, r = call("/api/templates")
    cek("template: default 4 tersedia", r.get("count", 0) >= 4, r.get("count"))

    # ---------------------------------------------------------- 6. search-all
    st, r = call("/api/search-all?q=myosa&limit=5")
    cek("search-all: hasil nyata di beberapa grup",
        st == 200 and r.get("total", 0) > 0 and bool(r.get("groups", {}).get("files")),
        r.get("counts"))
    st, r = call("/api/search-all?q=zzzz-tidak-ada-xyz")
    cek("search-all: kata tak ada -> total 0", st == 200 and r.get("total") == 0)

    # ---------------------------------------------------------- 7. snapshot
    st, r = call("/api/snapshot", "POST", {"note": "uji v820"})
    name = (r.get("snapshot") or {}).get("name")
    cek("snapshot: dibuat di disk", st == 200 and r.get("ok") and name, name)
    snapdir = Path(os.path.expanduser(f"~/.myosa-app/snapshots/{name}"))
    cek("snapshot: berkas rahasia tidak ikut", not (snapdir / "token.txt").exists())
    cek("snapshot: data non-rahasia ikut", (snapdir / "templates.json").exists())
    st, r = call("/api/snapshot")
    cek("snapshot: terdaftar di daftar", any(s["name"] == name for s in r.get("snapshots", [])))
    st, r = call("/api/snapshot/restore", "POST", {"name": name})
    cek("snapshot: pulihkan berhasil", st == 200 and r.get("restored", 0) > 0,
        r.get("restored"))
    st, r = call(f"/api/snapshot/{name}", "DELETE")
    cek("snapshot: hapus", st == 200 and r.get("ok") and not snapdir.exists())

    # ---------------------------------------------------------- 8. browser web
    st, b = call("/api/webbrowse/status")
    avail = (b.get("available") or {}).get("ok")
    cek("browser: Chromium tersedia di server ini", st == 200 and avail,
        (b.get("available") or {}).get("engine"))
    if avail:
        st, d = call("/api/webbrowse", "POST",
                     {"query": "sejarah candi borobudur", "n": 3, "fetch_top": 1})
        cek("browser: cari menghasilkan tautan + mesin nyata",
            st == 200 and d.get("count", 0) >= 2 and d.get("engine") in
            ("yahoo", "bing", "marginalia"), d.get("engine"))
        cek("browser: halaman teratas dibaca jadi teks",
            len((d.get("results") or [{}])[0].get("content") or "") > 200,
            len((d.get("results") or [{}])[0].get("content") or ""))
        st, pg = call("/api/webbrowse", "POST",
                      {"url": "https://id.wikipedia.org/wiki/Nasi_goreng"})
        cek("browser: buka URL (render) -> judul + teks",
            st == 200 and "Nasi goreng" in (pg.get("title") or "") and pg.get("words", 0) > 100,
            pg.get("words"))
        st, d = call("/api/websearch", "POST", {"query": "resep rendang", "n": 3, "fetch_top": 1})
        cek("websearch memakai browser dulu (engine=browser:...)",
            st == 200 and str(d.get("engine", "")).startswith("browser:"), d.get("engine"))

    print()
    ok = sum(1 for _, o, _ in hasil if o)
    print(f"{ok}/{len(hasil)} uji lulus")
    sys.exit(0 if ok == len(hasil) else 1)


def _du(path: Path) -> int:
    total = 0
    for root, _d, names in os.walk(path):
        for n in names:
            try:
                total += os.path.getsize(os.path.join(root, n))
            except OSError:
                pass
    return total


if __name__ == "__main__":
    main()
