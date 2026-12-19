"""Uji tim 6 sub-agen lewat endpoint /api/team (provider nyata)."""
import json
import os
import sys
import urllib.request
from pathlib import Path

TOKEN = Path(os.path.expanduser("~/.myosa-app/token.txt")).read_text().strip()
BASE = "http://127.0.0.1:8787"


def post(path, body, timeout=300):
    req = urllib.request.Request(BASE + path, data=json.dumps(body).encode(), method="POST")
    req.add_header("X-Token", TOKEN)
    req.add_header("Content-Type", "application/json")
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.loads(r.read().decode())


tugas = "Rancang satu endpoint /api/ping di backend FastAPI Myosa dan sebutkan ujinya."
r = post("/api/team", {"tugas": tugas, "session_id": "uji-team"})
roles = r.get("roles") or []
hasil = r.get("hasil") or {}
print("peran:", roles)
print("elapsed:", r.get("elapsed"), "s")
ok = True
for role in roles:
    body = (hasil.get(role) or "").strip()
    bad = body.startswith("ERROR") or len(body) < 30
    print(f"{'FAIL' if bad else 'ok  '} {role}: {len(body)} karakter — {body[:70].replace(chr(10), ' ')}")
    if bad:
        ok = False

# sub-agen tidak boleh mengubah file: hanya laporan teks
print("\ntidak ada file baru di workdir? cek manual:")
print("LULUS" if ok else "GAGAL")
sys.exit(0 if ok else 1)
