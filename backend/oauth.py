"""
oauth.py - OAuth untuk Konektor (v7.8.0).

Alur "langsung pergi ke web dan konek" (seperti Claude Connectors):
    1. Aplikasi menekan Pasang (atau "Login").
    2. Backend membuat sesi OAuth: memanggil endpoint discovery provider,
       mendaftarkan client (DCR) bila perlu, membuat PKCE + state.
    3. Backend mengembalikan `authorize_url` -> aplikasi membuka browser
       (url_launcher) ke halaman provider.
    4. Provider redirect ke `http://<host>:8787/api/oauth/callback?...`
       (handler di server). Backend menukar code -> token, menyimpan token
       di ~/.myosa-app/oauth.json (chmod 600), lalu halaman HTML "berhasil".
    5. Status bisa dicek lewat GET /api/oauth/status?id=canva.

Provider yang didukung saat ini: Canva (mcp.canva.com, PKCE S256, DCR).
Tidak ada token yang dikembalikan ke aplikasi.
"""
from __future__ import annotations

import base64
import hashlib
import json
import os
import secrets
import time
import urllib.parse
import urllib.request
from pathlib import Path

HOME = Path(os.path.expanduser("~/.myosa-app"))
FILE = HOME / "oauth.json"
TIMEOUT_S = 600

PROVIDERS = {
    "canva": {
        "issuer": "https://mcp.canva.com",
        "scopes": ["profile:read", "design:meta:read", "design:content:read", "folder:read"],
        "client_name": "Myosa Connector",
    },
}


def _load() -> dict:
    if FILE.exists():
        try:
            d = json.loads(FILE.read_text("utf-8"))
            if isinstance(d, dict):
                return d
        except Exception:
            pass
    return {}


def _save(d: dict) -> None:
    tmp = FILE.with_suffix(".tmp")
    tmp.write_text(json.dumps(d, indent=2), "utf-8")
    try:
        os.chmod(tmp, 0o600)
    except OSError:
        pass
    os.replace(tmp, FILE)


def _get(url: str, timeout: float = 10.0) -> dict:
    req = urllib.request.Request(url, headers={"Accept": "application/json",
                                               "User-Agent": "myosa-app"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.loads(r.read().decode())


def _post_json(url: str, body: dict, timeout: float = 15.0) -> dict:
    req = urllib.request.Request(url, data=json.dumps(body).encode(), method="POST",
                                 headers={"Content-Type": "application/json",
                                          "Accept": "application/json",
                                          "User-Agent": "myosa-app"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.loads(r.read().decode())


def _post_form(url: str, form: dict, timeout: float = 15.0) -> dict:
    req = urllib.request.Request(url, data=urllib.parse.urlencode(form).encode(),
                                 method="POST",
                                 headers={"Content-Type": "application/x-www-form-urlencoded",
                                          "Accept": "application/json",
                                          "User-Agent": "myosa-app"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.loads(r.read().decode())


def _pkce() -> tuple[str, str]:
    verifier = secrets.token_urlsafe(48)
    challenge = base64.urlsafe_b64encode(
        hashlib.sha256(verifier.encode()).digest()).rstrip(b"=").decode()
    return verifier, challenge


def status(provider: str = "canva") -> dict:
    d = _load().get(provider) or {}
    tok = d.get("token") or {}
    return {
        "provider": provider,
        "connected": bool(tok.get("access_token")),
        "expires_at": tok.get("expires_at", 0),
        "expires_in": max(0, int(tok.get("expires_at", 0) - time.time())),
        "has_refresh": bool(tok.get("refresh_token")),
        "scope": tok.get("scope", ""),
        "last_error": d.get("last_error", ""),
    }


def get_token(provider: str = "canva") -> str:
    """Ambil access token; refresh otomatis bila perlu. "" bila belum login."""
    d = _load().get(provider) or {}
    tok = d.get("token") or {}
    if not tok.get("access_token"):
        return ""
    if time.time() + 60 < float(tok.get("expires_at", 0)):
        return tok["access_token"]
    rt = tok.get("refresh_token")
    if not rt:
        return tok["access_token"]
    try:
        meta = _get(f"{PROVIDERS[provider]['issuer']}/.well-known/oauth-authorization-server")
        new = _post_form(meta["token_endpoint"], {
            "grant_type": "refresh_token",
            "client_id": d.get("client_id", ""),
            "refresh_token": rt,
        })
        tok = {
            "access_token": new["access_token"],
            "refresh_token": new.get("refresh_token") or rt,
            "expires_at": time.time() + float(new.get("expires_in", 3600)),
            "scope": new.get("scope", tok.get("scope", "")),
        }
        d["token"] = tok
        data = _load()
        data[provider] = d
        _save(data)
        return tok["access_token"]
    except Exception:
        return tok["access_token"]


def start(provider: str, redirect_uri: str) -> dict:
    """Mulai OAuth: discovery + DCR (bila perlu) -> kembalikan authorize_url."""
    p = PROVIDERS.get(provider)
    if not p:
        raise ValueError(f"provider OAuth tidak dikenal: {provider}")
    issuer = p["issuer"]
    meta = _get(f"{issuer}/.well-known/oauth-authorization-server")
    if meta.get("issuer") != issuer:
        raise ValueError("issuer OAuth tidak cocok")
    if "S256" not in (meta.get("code_challenge_methods_supported") or []):
        raise ValueError("provider tidak mendukung PKCE S256")
    for k in ("authorization_endpoint", "registration_endpoint", "token_endpoint"):
        if not meta.get(k):
            raise ValueError(f"metadata OAuth tidak lengkap: {k}")
    data = _load()
    entry = data.get(provider) or {}
    client_id = entry.get("client_id", "")
    if not client_id or entry.get("redirect_uri") != redirect_uri:
        reg = _post_json(meta["registration_endpoint"], {
            "client_name": p["client_name"],
            "redirect_uris": [redirect_uri],
            "grant_types": ["authorization_code", "refresh_token"],
            "response_types": ["code"],
            "token_endpoint_auth_method": "none",
        })
        client_id = reg.get("client_id") or ""
        if not client_id:
            raise ValueError("DCR tidak mengembalikan client_id")
        entry["client_id"] = client_id
        entry["redirect_uri"] = redirect_uri
    verifier, challenge = _pkce()
    state = secrets.token_urlsafe(24)
    entry["pending"] = {"state": state, "verifier": verifier, "ts": time.time(),
                        "redirect_uri": redirect_uri}
    data[provider] = entry
    _save(data)
    q = urllib.parse.urlencode({
        "response_type": "code",
        "client_id": client_id,
        "redirect_uri": redirect_uri,
        "scope": " ".join(p["scopes"]),
        "state": state,
        "code_challenge": challenge,
        "code_challenge_method": "S256",
    })
    return {"ok": True, "provider": provider,
            "authorize_url": f"{meta['authorization_endpoint']}?{q}",
            "expires_in": TIMEOUT_S}


def complete(provider: str, code: str, state: str) -> dict:
    """Handler callback: tukar code -> token, simpan."""
    p = PROVIDERS.get(provider)
    if not p:
        raise ValueError("provider tidak dikenal")
    data = _load()
    entry = data.get(provider) or {}
    pend = entry.get("pending") or {}
    if not pend or pend.get("state") != state:
        raise ValueError("state OAuth tidak cocok / kedaluwarsa")
    if time.time() - float(pend.get("ts", 0)) > TIMEOUT_S:
        raise ValueError("sesi OAuth kedaluwarsa")
    meta = _get(f"{p['issuer']}/.well-known/oauth-authorization-server")
    try:
        tok = _post_form(meta["token_endpoint"], {
            "grant_type": "authorization_code",
            "code": code,
            "client_id": entry.get("client_id", ""),
            "redirect_uri": pend.get("redirect_uri", ""),
            "code_verifier": pend.get("verifier", ""),
        })
    except Exception as e:  # noqa: BLE001
        detail = ""
        try:
            detail = e.read().decode("utf-8", "replace")[:400]  # type: ignore[attr-defined]
        except Exception:
            detail = str(e)
        entry["last_error"] = detail
        data[provider] = entry
        _save(data)
        raise RuntimeError(f"token exchange gagal: {detail}") from e
    entry["token"] = {
        "access_token": tok["access_token"],
        "refresh_token": tok.get("refresh_token", ""),
        "expires_at": time.time() + float(tok.get("expires_in", 3600)),
        "scope": tok.get("scope", ""),
    }
    entry.pop("pending", None)
    data[provider] = entry
    _save(data)
    return {"ok": True, "provider": provider, "scope": entry["token"]["scope"]}


def logout(provider: str = "canva") -> bool:
    data = _load()
    if provider in data:
        data[provider].pop("token", None)
        _save(data)
        return True
    return False
