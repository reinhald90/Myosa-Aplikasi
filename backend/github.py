"""Modul GitHub untuk Myosa App Backend.

Menyediakan data repo (info, PR, berkas) lewat GitHub API memakai token yang
tersimpan di server. Token TIDAK pernah dikirim ke aplikasi.
"""
from __future__ import annotations

import base64
import json
import os
import urllib.error
import urllib.request
from pathlib import Path

CFG_DIR = Path(os.path.expanduser("~/.myosa-app"))
GH_FILE = CFG_DIR / "github.json"
API = "https://api.github.com"


def load_cfg() -> dict:
    """Konfigurasi github.json: {"repo": "pemilik/nama", "token": "..."}."""
    if not GH_FILE.exists():
        return {}
    try:
        return json.loads(GH_FILE.read_text("utf-8"))
    except Exception:
        return {}


def repo() -> str:
    return str(load_cfg().get("repo") or "").strip()


def token() -> str:
    """Token dari env MYOSA_GITHUB_TOKEN atau github.json."""
    env = os.environ.get("MYOSA_GITHUB_TOKEN", "").strip()
    if env:
        return env
    return str(load_cfg().get("token") or "").strip()


def configured() -> bool:
    return bool(repo() and token())


def _get(path: str) -> dict | list:
    tok = token()
    if not tok:
        raise RuntimeError("token GitHub belum diatur")
    req = urllib.request.Request(
        API + path,
        headers={
            "Authorization": f"Bearer {tok}",
            "Accept": "application/vnd.github+json",
            "User-Agent": "myosa-app",
        },
    )
    with urllib.request.urlopen(req, timeout=20) as r:
        body = r.read().decode()
        return json.loads(body) if body else {}


def info() -> dict:
    if not configured():
        return {"ok": False, "detail": "repo/token GitHub belum diatur di server"}
    r = _get(f"/repos/{repo()}")
    return {
        "ok": True,
        "repo": r.get("full_name"),
        "description": r.get("description") or "",
        "default_branch": r.get("default_branch"),
        "private": bool(r.get("private")),
        "stars": int(r.get("stargazers_count") or 0),
        "forks": int(r.get("forks_count") or 0),
        "open_issues": int(r.get("open_issues_count") or 0),
        "url": r.get("html_url"),
    }


def prs() -> dict:
    if not configured():
        return {"ok": False, "prs": [], "detail": "belum diatur"}
    rows = _get(f"/repos/{repo()}/pulls?state=open&per_page=20")
    out = []
    for p in rows or []:
        out.append({
            "number": p.get("number"),
            "title": p.get("title") or "",
            "state": p.get("state"),
            "draft": bool(p.get("draft")),
            "user": (p.get("user") or {}).get("login") or "",
            "head": ((p.get("head") or {}).get("ref")) or "",
            "base": ((p.get("base") or {}).get("ref")) or "",
            "url": p.get("html_url") or "",
        })
    return {"ok": True, "count": len(out), "prs": out}


def files(path: str = "") -> dict:
    if not configured():
        return {"ok": False, "files": [], "detail": "belum diatur"}
    p = path.strip("/")
    url = f"/repos/{repo()}/contents/{p}" if p else f"/repos/{repo()}/contents"
    rows = _get(url)
    if isinstance(rows, dict):
        rows = [rows]
    out = []
    for f in rows or []:
        out.append({
            "name": f.get("name"),
            "path": f.get("path"),
            "type": "dir" if f.get("type") == "dir" else "file",
            "size": int(f.get("size") or 0),
        })
    out.sort(key=lambda x: (x["type"] != "dir", (x["name"] or "").lower()))
    return {"ok": True, "path": p, "count": len(out), "files": out}


def file_content(path: str, max_bytes: int = 200_000) -> dict:
    """Isi berkas (base64) untuk pratinjau. Dibatasi ukurannya."""
    if not configured():
        return {"ok": False, "detail": "belum diatur"}
    p = path.strip("/")
    r = _get(f"/repos/{repo()}/contents/{p}")
    if isinstance(r, list):
        return {"ok": False, "detail": "ini folder, bukan berkas"}
    raw = r.get("content") or ""
    try:
        data = base64.b64decode(raw)
    except Exception:
        data = b""
    return {
        "ok": True,
        "path": p,
        "name": r.get("name"),
        "size": int(r.get("size") or 0),
        "truncated": len(data) > max_bytes,
        "text": data[:max_bytes].decode("utf-8", "replace"),
    }


def issue_create(title: str, body: str = "") -> dict:
    """Buat issue baru (butuh izin user di aplikasi sebelum dipanggil)."""
    tok = token()
    if not configured():
        return {"ok": False, "detail": "belum diatur"}
    payload = json.dumps({"title": title, "body": body}).encode()
    req = urllib.request.Request(
        f"{API}/repos/{repo()}/issues",
        data=payload,
        method="POST",
        headers={
            "Authorization": f"Bearer {tok}",
            "Accept": "application/vnd.github+json",
            "User-Agent": "myosa-app",
            "Content-Type": "application/json",
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            d = json.loads(r.read().decode())
        return {"ok": True, "number": d.get("number"), "url": d.get("html_url")}
    except urllib.error.HTTPError as e:
        return {"ok": False, "detail": f"HTTP {e.code}: {e.read().decode()[:200]}"}
