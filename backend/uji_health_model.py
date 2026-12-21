"""Uji cek model hidup/mati: POST /api/models/health."""
import json, os, sys, urllib.request
from pathlib import Path

BASE = "http://127.0.0.1:8787"
TOKEN = Path(os.path.expanduser("~/.myosa-app/token.txt")).read_text().strip()


def call(path, body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method="POST" if body is not None else "GET")
    req.add_header("X-Token", TOKEN)
    req.add_header("Content-Type", "application/json")
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.status, json.loads(r.read().decode())


st, d = call("/api/models/health", {"models": ["gpt-5.2"], "timeout": 10})
ok1 = st == 200 and d["count"] == 1 and "ok" in d["results"][0] and "latency_ms" in d["results"][0]
print(("ok   " if ok1 else "FAIL ") + "health satu model", d["results"][0]["status"])

st, d = call("/api/models/health", {"models": ["gpt-5.2", "model-ngawur-xyz"], "timeout": 10})
ok2 = st == 200 and d["count"] == 2 and len(d["results"]) == 2
print(("ok   " if ok2 else "FAIL ") + "health banyak model", d["alive"], "/", d["count"])

ok3 = all(("ok" in r and "error" in r) for r in d["results"])
print(("ok   " if ok3 else "FAIL ") + "hasil punya ok + error")

sys.exit(0 if (ok1 and ok2 and ok3) else 1)
