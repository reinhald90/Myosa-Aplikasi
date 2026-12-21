"""Uji Myosa App v4.0.0: Canvas, Branch, Voice, Web Search, Projects."""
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


def call(path, method="GET", body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method)
    req.add_header("X-Token", TOKEN)
    req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req, timeout=40) as r:
            return r.status, json.loads(r.read().decode())
    except urllib.error.HTTPError as e:
        try:
            return e.code, json.loads(e.read().decode())
        except Exception:
            return e.code, {"error": "?"}


def main():
    # ---- 1. Canvas / artifacts
    txt = "Berikut kodenya:\n```python\ndef hitung(x):\n    return x*2\nprint(1)\nprint(2)\nprint(3)\nprint(4)\nprint(5)\n```\n" \
          "```html\n<html><title>Halaman</title><body>hi</body></html>\n```\n```mermaid\ngraph TD\nA-->B\n```"
    st, r = call("/api/artifacts/extract", "POST", {"text": txt})
    kinds = [a["kind"] for a in r.get("artifacts", [])]
    cek("canvas: 3 artifact terdeteksi", st == 200 and r.get("count") == 3, kinds)
    cek("canvas: html & mermaid bisa dipratinjau",
        any(a["previewable"] for a in r.get("artifacts", [])))
    cek("canvas: judul html dari <title>",
        any(a["title"] == "Halaman" for a in r.get("artifacts", [])))
    st, r = call("/api/artifacts?session_id=uji-v4")
    cek("canvas: daftar artifact sesi", st == 200 and "artifacts" in r)

    # ---- 2. Branch / fork
    st, s = call("/api/sessions", "POST")
    sid = s.get("id")
    cek("branch: buat sesi sumber", st == 200 and bool(sid), sid)
    rec = {"id": sid, "title": "Sumber", "messages": [
        {"role": "user", "content": "satu"},
        {"role": "assistant", "content": "dua"},
        {"role": "user", "content": "tiga"},
    ]}
    p = Path(os.path.expanduser(f"~/.myosa-app/sessions/{sid}.json"))
    p.write_text(json.dumps(rec), "utf-8")
    st, r = call(f"/api/sessions/{sid}/branch", "POST", {"at_index": 0, "title": "Cabang A"})
    cek("branch: cabang dibuat", st == 200 and r.get("messages") == 1, r.get("title"))
    bid = r.get("id")
    st, r = call(f"/api/sessions/{sid}/branches")
    ids = [b["id"] for b in r.get("branches", [])]
    cek("branch: pohon menampilkan induk + cabang", sid in ids and bid in ids, ids)
    st, r = call("/api/sessions/sesi-ngawur/branch", "POST", {"at_index": 0})
    cek("branch: sesi ngawur -> 404", st == 404, st)

    # ---- 3. Voice
    st, r = call("/api/voice")
    cek("voice: konfigurasi awal", st == 200 and "auto_speak" in r)
    st, r = call("/api/voice", "PUT", {"auto_speak": True, "rate": 1.2})
    cek("voice: simpan preferensi", st == 200 and r.get("auto_speak") is True and r.get("rate") == 1.2)
    st, r = call("/api/voice", "PUT", {"rate": 9.0})
    cek("voice: rate dibatasi 2.0", r.get("rate") == 2.0, r.get("rate"))
    call("/api/voice", "PUT", {"auto_speak": False, "rate": 1.0})

    # ---- 4. Web search
    st, r = call("/api/websearch", "POST", {"query": "python asyncio", "n": 3, "fetch_top": 1})
    cek("websearch: ada hasil", st == 200 and r.get("count", 0) >= 1, r.get("count"))
    cek("websearch: hasil punya index + url",
        all(x.get("url") and x.get("index") for x in r.get("results", [])))
    st, r = call("/api/websearch", "POST", {"query": ""})
    cek("websearch: query kosong ditolak", st in (400, 422), st)

    # ---- 5. Projects
    st, r = call("/api/projects", "POST", {"name": "Uji Project", "instructions": "Jawab singkat."})
    pid = (r.get("project") or {}).get("id")
    cek("projects: simpan", st == 200 and bool(pid), pid)
    st, r = call("/api/projects")
    cek("projects: daftar", any(x["id"] == pid for x in r.get("projects", [])))
    st, r = call("/api/projects/assign", "POST", {"session_id": sid, "project_id": pid})
    cek("projects: sesi dimasukkan ke project", st == 200 and r.get("ok"))
    st, r = call(f"/api/projects/{pid}/sessions")
    cek("projects: sesi terdaftar di project",
        any(x["id"] == sid for x in r.get("sessions", [])))
    st, r = call("/api/projects", "POST", {"name": ""})
    cek("projects: nama kosong ditolak", st in (400, 422), st)
    st, r = call(f"/api/projects/{pid}", "DELETE")
    cek("projects: hapus", st == 200 and r.get("ok"))
    st, r = call(f"/api/projects/{pid}/sessions")
    cek("projects: sesi dilepas setelah hapus", r.get("sessions") == [], r.get("sessions"))

    # bersihkan sesi uji
    call(f"/api/sessions/{sid}", "DELETE")
    if bid:
        call(f"/api/sessions/{bid}", "DELETE")

    # ---- auth tetap ketat
    req = urllib.request.Request(BASE + "/api/projects")
    try:
        urllib.request.urlopen(req, timeout=10)
        cek("api v4 tanpa token ditolak", False)
    except urllib.error.HTTPError as e:
        cek("api v4 tanpa token ditolak", e.code == 401, e.code)

    ok = sum(1 for _, o, _ in hasil if o)
    print(f"\n{ok}/{len(hasil)} lulus")
    return 0 if ok == len(hasil) else 1


if __name__ == "__main__":
    sys.exit(main())
