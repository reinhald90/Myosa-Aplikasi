"""Uji Myosa App v3.0.0: 10 fitur baru (MCP, provider, persona, memory,
scheduler, webhook, search, stats, backup, vault) + adaptor provider.

Jalankan: /root/myosa-app/backend/.venv/bin/python uji_v300.py
Semua uji memakai HTTP ke backend yang sedang jalan (127.0.0.1:8787).
"""
import json
import os
import sys
import threading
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
    # ---- info versi
    st, info = call("/api/info")
    cek("versi backend >= 3.0.0", info.get("version", "").startswith("3."), info.get("version"))

    # ---- 1. provider presets
    st, pr = call("/api/provider/presets")
    names = [p["name"] for p in pr.get("presets", [])]
    cek("preset provider ada Anthropic/Gemini", "Anthropic" in names and "Google Gemini" in names,
        len(names))
    cek("deteksi kind provider",
        call("/api/provider")[1].get("kind_detected") in ("anthropic", "gemini", "openai", "responses"))

    # ---- 2. persona
    st, p = call("/api/personas")
    cek("persona bawaan >= 6", len(p.get("personas", [])) >= 6, len(p.get("personas", [])))
    st, r = call("/api/personas", "POST", {"name": "uji-persona", "desc": "uji",
                                           "prompt": "Jawab dengan kata UJI.", "temperature": 0.1})
    cek("persona simpan", st == 200 and r.get("ok"))
    st, r = call("/api/personas/use", "POST", {"session_id": "uji-v3", "persona": "uji-persona"})
    cek("persona dipakai sesi", st == 200 and r.get("persona") == "uji-persona")
    st, r = call("/api/settings?session_id=uji-v3")
    cek("settings memuat persona", r.get("persona") == "uji-persona", r.get("persona"))
    st, r = call("/api/personas/uji-persona", "DELETE")
    cek("persona hapus", st == 200 and r.get("ok"))

    # ---- 3. memory
    st, r = call("/api/memory/uji-v3", "POST", {"summary": "Ringkasan uji: user minta fitur v3."})
    cek("memory simpan", st == 200 and "Ringkasan uji" in r.get("summary", ""))
    st, r = call("/api/memory/uji-v3")
    cek("memory baca", "Ringkasan uji" in (r.get("summary") or ""))
    st, r = call("/api/memory/uji-v3", "DELETE")
    cek("memory hapus", st == 200)

    # ---- 4. scheduler
    st, r = call("/api/schedules", "POST", {"name": "uji", "cron": "0 9 * * *",
                                            "prompt": "halo"})
    jid = (r.get("job") or {}).get("id", "")
    cek("scheduler simpan", st == 200 and bool(jid), jid)
    st, r = call("/api/schedules", "POST", {"name": "x", "cron": "salah", "prompt": "p"})
    cek("cron ngawur ditolak", st == 400, st)
    st, r = call("/api/schedules")
    cek("scheduler daftar", any(j["id"] == jid for j in r.get("schedules", [])))
    st, r = call(f"/api/schedules/{jid}", "DELETE")
    cek("scheduler hapus", st == 200 and r.get("ok"))

    # ---- 5. webhook
    st, r = call("/api/webhooks", "POST", {"name": "uji", "url": "http://127.0.0.1:9/hook",
                                           "events": ["test"]})
    hid = (r.get("webhook") or {}).get("id", "")
    cek("webhook simpan", st == 200 and bool(hid), hid)
    st, r = call("/api/webhooks")
    cek("webhook daftar + URL disamarkan",
        any(w["id"] == hid and "url_masked" in w for w in r.get("webhooks", [])))
    st, r = call("/api/webhooks", "POST", {"name": "x", "url": "ftp://x"})
    cek("webhook url ngawur ditolak", st == 400, st)
    st, r = call(f"/api/webhooks/{hid}", "DELETE")
    cek("webhook hapus", st == 200 and r.get("ok"))

    # ---- 6. search
    st, r = call("/api/search?q=uji")
    cek("pencarian riwayat jalan", st == 200 and "results" in r, r.get("count"))

    # ---- 7. stats
    st, r = call("/api/stats/record", "POST", {"model": "claude-sonnet-4-5",
                                               "tokens_in": 1000, "tokens_out": 500})
    cek("stats rekam", st == 200 and r.get("cost", 0) > 0, r.get("cost"))
    st, r = call("/api/stats")
    cek("stats baca 14 hari", st == 200 and len(r.get("days", [])) == 14)
    cek("stats total naik", r.get("total", {}).get("in", 0) >= 1000)

    # ---- 8. backup
    st, r = call("/api/backups", "POST")
    cek("backup buat", st == 200 and r.get("ok"), r.get("file"))
    f = r.get("file")
    st, r = call("/api/backups")
    cek("backup daftar", any(b["file"] == f for b in r.get("backups", [])))
    st, r = call("/api/backups/restore", "POST", {"file": f})
    cek("backup restore", st == 200 and r.get("ok"), r.get("restored"))
    st, r = call("/api/backups/restore", "POST", {"file": "../../etc/passwd"})
    cek("restore nama jahat ditolak", st == 400, st)

    # ---- 9. vault + izin per-tool
    st, r = call("/api/vault", "POST", {"name": "uji_kunci", "value": "rahasia-1234567890"})
    cek("vault simpan", st == 200 and r.get("ok"))
    st, r = call("/api/vault")
    cek("vault daftar tanpa bocor nilai",
        any(k["name"] == "uji_kunci" and "rahasia" not in json.dumps(k) for k in r.get("keys", [])))
    st, r = call("/api/vault/uji_kunci", "DELETE")
    cek("vault hapus", st == 200 and r.get("ok"))
    st, r = call("/api/tool-perms", "POST", {"tool": "bash", "mode": "ask"})
    cek("izin per-tool simpan", st == 200 and r.get("ok"))
    st, r = call("/api/tool-perms")
    cek("izin per-tool baca", r.get("perms", {}).get("bash") == "ask")
    st, r = call("/api/tool-perms", "POST", {"tool": "bash", "mode": "ngawur"})
    cek("izin per-tool mode ngawur ditolak", st == 400, st)

    # ---- 10. MCP hub
    st, r = call("/api/mcp")
    cek("mcp daftar", st == 200 and "servers" in r, r.get("count"))
    st, r = call("/api/mcp", "POST", {"name": "uji-mcp", "transport": "stdio",
                                      "command": "/bin/cat", "args": []})
    cek("mcp tambah", st == 200 and r.get("ok"), (r.get("server") or {}).get("name"))
    st, r = call("/api/mcp", "POST", {"name": "uji-http", "transport": "http",
                                      "url": "http://127.0.0.1:9/mcp"})
    cek("mcp http tambah", st == 200 and r.get("ok"))
    st, r = call("/api/mcp/status")
    cek("mcp status jalan", st == 200 and len(r.get("servers", [])) >= 2)
    st, r = call("/api/mcp/uji-mcp", "DELETE")
    cek("mcp hapus", st == 200 and r.get("ok"))
    st, r = call("/api/mcp/uji-http", "DELETE")
    cek("mcp http hapus", st == 200 and r.get("ok"))

    # ---- 11. auth tetap ketat
    req = urllib.request.Request(BASE + "/api/mcp")
    try:
        urllib.request.urlopen(req, timeout=10)
        cek("api v3 tanpa token ditolak", False)
    except urllib.error.HTTPError as e:
        cek("api v3 tanpa token ditolak", e.code == 401, e.code)

    ok = sum(1 for _, o, _ in hasil if o)
    print(f"\n{ok}/{len(hasil)} lulus")
    return 0 if ok == len(hasil) else 1


if __name__ == "__main__":
    sys.exit(main())
