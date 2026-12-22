"""
main.py - Backend Myosa App (FastAPI).

Filosofi:
    * Backend terpisah total dari aplikasi Dart. Aplikasi hanya butuh URL + token.
    * Semua tool yang mengubah sistem butuh izin user (lihat engine.Approvals).
    * Konfigurasi provider (base URL / API key / model) disimpan di server ini
      dan bisa diganti dari aplikasi, jadi pindah VPS cukup ganti URL di app.

Jalankan:
    uvicorn main:app --host 127.0.0.1 --port 8787
    (default hanya localhost; akses lewat SSH tunnel atau WireGuard)

Token: dibaca dari ~/.myosa-app/token.txt (dibuat otomatis bila belum ada).
"""
from __future__ import annotations

import asyncio
import json
import os
import platform
import re
import secrets
import shlex
import socket
import subprocess
import time
import uuid
from pathlib import Path

import httpx
from fastapi import (Depends, FastAPI, File, Header, HTTPException, Query,
                     UploadFile, WebSocket, WebSocketDisconnect)
from fastapi.middleware.gzip import GZipMiddleware
from fastapi.responses import FileResponse, JSONResponse
from openai import AsyncOpenAI
from pydantic import BaseModel, Field

# orjson ~2-3x lebih cepat dari json bawaan untuk respons besar. Opsional:
# kalau tidak terpasang, backend tetap jalan memakai JSONResponse biasa.
try:
    from fastapi.responses import ORJSONResponse
    _DEFAULT_RESPONSE = ORJSONResponse
except Exception:  # noqa: BLE001
    _DEFAULT_RESPONSE = JSONResponse

import attachments
import chatplus
import engine
import features
import features2
import github as gh
import history
import mcp as mcphub
import providers
import tasks as taskstore
import terminal
import links
import connectors
import oauth
import events
import versions
import tools_v3
import v820
import riset
from device import BRIDGE

APP_NAME = "Myosa App Backend"
VERSION = versions.BACKEND_VERSION

CFG_DIR = Path(os.path.expanduser("~/.myosa-app"))
CFG_FILE = CFG_DIR / "config.json"
TOKEN_FILE = CFG_DIR / "token.txt"
CFG_DIR.mkdir(parents=True, exist_ok=True)


# ------------------------------------------------------------------- config io

def load_cfg() -> dict:
    if CFG_FILE.exists():
        try:
            return json.loads(CFG_FILE.read_text("utf-8"))
        except Exception:
            pass
    return {
        "provider": {
            "name": "OpenRouter",
            "base_url": "https://openrouter.ai/api/v1",
            "api_key": "",
            "model": "",
        },
        "default_workdir": os.path.expanduser("~"),
    }


def save_cfg(cfg: dict) -> None:
    CFG_FILE.write_text(json.dumps(cfg, indent=2), "utf-8")
    try:
        os.chmod(CFG_FILE, 0o600)
    except OSError:
        pass


CFG = load_cfg()
# Dipakai tool doctor di engine supaya health check memakai konfigurasi nyata.
engine.CFG_FOR_DOCTOR = CFG


def get_token() -> str:
    env = os.environ.get("MYOSA_TOKEN", "").strip()
    if env:
        return env
    if TOKEN_FILE.exists():
        tok = TOKEN_FILE.read_text("utf-8").strip()
        if tok:
            return tok
    tok = secrets.token_urlsafe(24)
    TOKEN_FILE.write_text(tok, "utf-8")
    os.chmod(TOKEN_FILE, 0o600)
    return tok


TOKEN = get_token()


def auth(x_token: str | None = Header(default=None),
         token: str | None = Query(default=None)) -> None:
    """Terima token lewat header X-Token atau query ?token= (untuk unduhan)."""
    given = x_token or token or ""
    if not secrets.compare_digest(given, TOKEN):
        raise HTTPException(status_code=401, detail="token salah")


# ------------------------------------------------------------------- sesi chat

SESSIONS: dict[str, engine.Session] = {}
APPROVALS = engine.Approvals()


def get_session(sid: str) -> engine.Session:
    if sid in SESSIONS:
        return SESSIONS[sid]
    s = engine.Session(id=sid, workdir=CFG.get("default_workdir") or engine.DEFAULT_WORKDIR)
    SESSIONS[sid] = s
    return s


_CLIENT_CACHE: dict[tuple[str, str], AsyncOpenAI] = {}


async def _mcp_tools_safe() -> list[dict]:
    """Ambil tool MCP dari semua server aktif; gagal = daftar kosong, tidak crash."""
    try:
        return await mcphub.REGISTRY.all_tools()
    except Exception:
        return []


def make_client() -> AsyncOpenAI:
    """Klien provider, dipakai ulang selama base_url + key tidak berubah.

    Dulu tiap request membuat AsyncOpenAI baru; itu membuang connection pool
    dan memaksa handshake TLS ulang ke provider, sehingga balasan pertama
    terasa lambat. Sekarang klien di-cache dan dipakai ulang.
    """
    prov = CFG.get("provider", {})
    key = (prov.get("api_key") or "").strip()
    if not key:
        raise HTTPException(status_code=400, detail="API key provider belum diisi di aplikasi")
    kind = providers.detect_kind(prov)
    if kind in ("anthropic", "gemini", "responses"):
        # adaptor providers.py memakai httpx; client OpenAI tidak dipakai
        return None  # type: ignore[return-value]
    base = (prov.get("base_url") or "https://api.openai.com/v1").rstrip("/")
    ck = (base, key)
    cached = _CLIENT_CACHE.get(ck)
    if cached is not None:
        return cached
    # Simpan hanya satu klien: konfigurasi provider biasanya tunggal, dan ini
    # mencegah penumpukan pool koneksi saat key diganti-ganti.
    _CLIENT_CACHE.clear()
    client = AsyncOpenAI(api_key=key, base_url=base)
    _CLIENT_CACHE[ck] = client
    return client


def attachment_meta(aid: str) -> dict:
    """Metadata lampiran untuk disimpan di riwayat (tanpa isi file)."""
    m = attachments.meta(aid)
    if not m:
        raise HTTPException(status_code=404, detail=f"lampiran tidak ada: {aid}")
    return {
        "attachment_id": m.get("attachment_id", aid),
        "file_name": m.get("file_name", ""),
        "mime_type": m.get("mime_type", ""),
        "file_size": int(m.get("file_size") or 0),
        "width": int(m.get("width") or 0),
        "height": int(m.get("height") or 0),
        "has_thumb": bool(m.get("has_thumb")),
        "created_at": float(m.get("created_at") or 0),
        "image_url": f"/api/attachments/{aid}",
        "thumbnail_url": f"/api/attachments/{aid}/thumb" if m.get("has_thumb") else None,
    }


def image_content(aid: str) -> dict | None:
    """Bagian pesan multimodal (image_url data URI) untuk model.

    Hanya gambar yang dikirim inline; file lain cukup disebutkan sebagai teks.
    """
    import base64
    m = attachments.meta(aid) or {}
    if m.get("mime_type") not in attachments.IMAGE_MIMES:
        return None
    p = attachments.path_of(aid)
    if not p:
        return None
    try:
        with open(p, "rb") as f:
            raw = f.read()
    except OSError:
        return None
    b64 = base64.b64encode(raw).decode("ascii")
    return {"type": "image_url",
            "image_url": {"url": f"data:{m.get('mime_type')};base64,{b64}"}}


def build_user_content(text: str, ids: list[str]) -> dict | list:
    """Isi pesan user: teks biasa bila tanpa lampiran, multimodal bila ada."""
    ids = [i for i in ids if i][:attachments.MAX_FILES_PER_MESSAGE]
    if not ids:
        return text
    parts: list[dict] = []
    notes: list[str] = []
    for aid in ids:
        m = attachments.meta(aid)
        if not m:
            continue
        img = image_content(aid)
        if img:
            parts.append(img)
            label = m.get("file_name") or aid
            notes.append(f"[gambar: {label} ({m.get('mime_type')}, "
                         f"{int(m.get('width') or 0)}x{int(m.get('height') or 0)})]")
        else:
            notes.append(f"[lampiran: {m.get('file_name')} ({m.get('mime_type')}, "
                         f"{m.get('file_size')} byte) - isi file tidak dikirim ke model]")
    body = ((text or "").strip() + ("\n" if text and notes else "") + "\n".join(notes)).strip()
    if not body:
        body = "(lampiran tanpa teks)"
    parts.insert(0, {"type": "text", "text": body})
    return parts


# ------------------------------------------------------------------ skema input

class ProviderIn(BaseModel):
    name: str | None = None
    base_url: str | None = None
    api_key: str | None = None
    model: str | None = None
    kind: str | None = None          # anthropic | gemini | openai | auto
    max_tokens: int | None = None


class ChatIn(BaseModel):
    session_id: str = "default"
    message: str = ""
    model: str | None = None
    attachment_ids: list[str] = Field(default_factory=list)


class ApproveIn(BaseModel):
    approval_id: str
    allow: bool
    always: bool = False


class PathIn(BaseModel):
    path: str


class WriteIn(BaseModel):
    path: str
    content: str


class RunIn(BaseModel):
    cmd: str
    session_id: str = "default"
    timeout: int = Field(default=60, ge=1, le=300)


app = FastAPI(title=APP_NAME, version=VERSION, default_response_class=_DEFAULT_RESPONSE)

_SCHED_TASK = None


async def _scheduler_loop():
    """Loop penjadwal: tiap 30 detik cek tugas cron yang jatuh tempo."""
    while True:
        try:
            for job in features2.schedule_due():
                try:
                    client = make_client()
                    model = CFG.get("provider", {}).get("model") or ""
                    if not model:
                        raise RuntimeError("model belum dipilih")
                    s = get_session(job.get("session_id") or "default")
                    s.messages.append({"role": "user", "content": job.get("prompt") or ""})
                    extra = await _mcp_tools_safe()

                    async def _noop(ev):
                        return None

                    await engine.run_turn(client, model, s, _noop, APPROVALS,
                                          prov=CFG.get("provider", {}), extra_tools=extra)
                    tail = [m for m in s.messages if m.get("role") == "assistant"]
                    result = (tail[-1].get("content") if tail else "") or ""
                    features2.schedule_mark(job["id"], result[:800])
                    features2.webhook_fire("schedule", {"job": job.get("name"),
                                                        "prompt": job.get("prompt"),
                                                        "result": result[:400]})
                except Exception as e:
                    features2.schedule_mark(job["id"], "ERROR: %s: %s" % (type(e).__name__, e))
        except Exception:
            pass
        await asyncio.sleep(30)


@app.on_event("startup")
async def _on_startup():
    global _SCHED_TASK
    if _SCHED_TASK is None or _SCHED_TASK.done():
        _SCHED_TASK = asyncio.create_task(_scheduler_loop())


@app.on_event("shutdown")
async def _on_shutdown():
    if _SCHED_TASK:
        _SCHED_TASK.cancel()
    try:
        await mcphub.REGISTRY.close_all()
    except Exception:
        pass



# Kompresi respons: JSON daftar file/riwayat bisa puluhan KB, dan gzip memangkas
# waktu kirim ke HP di jaringan seluler. minimum_size menghindari overhead
# untuk respons kecil seperti /health.
app.add_middleware(GZipMiddleware, minimum_size=1024, compresslevel=5)

# Klien web (Flutter web / browser) butuh CORS. Token tetap wajib di setiap
# endpoint, jadi mengizinkan origin tidak membuka akses tanpa kredensial.
from fastapi.middleware.cors import CORSMiddleware

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=False,
    allow_methods=["*"],
    allow_headers=["*"],
)


# --------------------------------------------------------------------- endpoint

@app.get("/health")
def health() -> dict:
    return {
        "ok": True,
        "app": APP_NAME,
        "version": VERSION,
        "api_version": versions.API_VERSION,
        "engine_version": versions.ENGINE_VERSION,
        "app_version": versions.APP_VERSION,
        "time": int(time.time()),
        "host": socket.gethostname(),
        "you_must_send_token": True,
    }


@app.get("/api/info", dependencies=[Depends(auth)])
def info() -> dict:
    prov = CFG.get("provider", {})
    key = prov.get("api_key") or ""
    masked = (key[:4] + "…" + key[-4:]) if len(key) > 12 else ("tersimpan" if key else "")
    return {
        "version": VERSION,
        "versions": versions.info(),
        "api_version": versions.API_VERSION,
        "engine_version": versions.ENGINE_VERSION,
        "app_version": versions.APP_VERSION,
        "release": versions.RELEASE_NAME,
        "hostname": socket.gethostname(),
        "os": platform.platform(),
        "workdir": CFG.get("default_workdir"),
        "provider": {
            "name": prov.get("name", ""),
            "base_url": prov.get("base_url", ""),
            "model": prov.get("model", ""),
            "api_key_masked": masked,
            "has_key": bool(key),
        },
        "sessions": len(SESSIONS),
        "device": BRIDGE.status(),
        "devices": BRIDGE.devices(),
        "capabilities": tools_v3.capabilities(),
        "tasks": taskstore.stats(),
    }


@app.get("/api/system", dependencies=[Depends(auth)])
def system() -> dict:
    out: dict = {"hostname": socket.gethostname(), "platform": platform.platform()}
    try:
        out["load"] = list(os.getloadavg())
    except OSError:
        out["load"] = []
    try:
        st = os.statvfs("/")
        out["disk"] = {"free_gb": round(st.f_bavail * st.f_frsize / 2**30, 1),
                       "total_gb": round(st.f_blocks * st.f_frsize / 2**30, 1)}
    except OSError:
        out["disk"] = {}
    try:
        with open("/proc/meminfo") as f:
            mem = {l.split(":")[0]: int(l.split()[1]) for l in f if ":" in l}
        out["mem"] = {"total_mb": mem.get("MemTotal", 0) // 1024,
                      "available_mb": mem.get("MemAvailable", 0) // 1024}
    except Exception:
        out["mem"] = {}
    try:
        out["uptime_s"] = int(float(open("/proc/uptime").read().split()[0]))
    except Exception:
        out["uptime_s"] = 0
    return out


# ---- provider ----

@app.get("/api/provider", dependencies=[Depends(auth)])
def get_provider() -> dict:
    prov = dict(CFG.get("provider", {}))
    key = prov.pop("api_key", "") or ""
    prov["has_key"] = bool(key)
    prov["api_key_masked"] = (key[:4] + "…" + key[-4:]) if len(key) > 12 else ("tersimpan" if key else "")
    prov["kind_detected"] = providers.detect_kind(prov)
    prov["presets"] = providers.PRESETS
    return prov


@app.put("/api/provider", dependencies=[Depends(auth)])
def set_provider(p: ProviderIn) -> dict:
    prov = CFG.setdefault("provider", {})
    if p.name is not None:
        prov["name"] = p.name.strip()
    if p.base_url is not None:
        prov["base_url"] = p.base_url.strip().rstrip("/")
    if p.model is not None:
        prov["model"] = p.model.strip()
    if p.kind is not None:
        k = p.kind.strip().lower()
        if k in ("anthropic", "gemini", "openai", "responses"):
            prov["kind"] = k
        elif k in ("", "auto"):
            prov.pop("kind", None)
        else:
            raise HTTPException(status_code=400, detail="kind harus anthropic|gemini|openai|responses|auto")
    if p.max_tokens is not None:
        prov["max_tokens"] = int(p.max_tokens)
    # api_key: string kosong berarti "jangan ubah", "hapus:" untuk menghapus
    if p.api_key is not None:
        val = p.api_key.strip()
        if val == "hapus:":
            prov["api_key"] = ""
        elif val:
            prov["api_key"] = val
    save_cfg(CFG)
    return {"ok": True, "provider": {k: v for k, v in prov.items() if k != "api_key"}}


@app.get("/api/models", dependencies=[Depends(auth)])
def list_models() -> dict:
    """Ambil daftar model dari provider (Anthropic, Gemini, atau OpenAI-compatible)."""
    prov = CFG.get("provider", {})
    if not (prov.get("api_key") or "").strip():
        raise HTTPException(status_code=400, detail="API key provider belum diisi di aplikasi")
    try:
        import asyncio
        models = asyncio.run(providers.list_models(prov))
    except Exception as e:
        raise HTTPException(status_code=502, detail=f"gagal mengambil model: {type(e).__name__}: {e}")
    return {"count": len(models), "models": models,
            "kind": providers.detect_kind(prov),
            "selected": CFG.get("provider", {}).get("model", "")}


async def _fetch_models(client: AsyncOpenAI) -> list[dict]:
    resp = await client.models.list()
    out = [{"id": m.id} for m in resp.data if "embedding" not in m.id.lower()]
    out.sort(key=lambda m: m["id"])
    return out


@app.post("/api/models", dependencies=[Depends(auth)])
async def refresh_models() -> dict:
    prov = CFG.get("provider", {})
    if not (prov.get("api_key") or "").strip():
        raise HTTPException(status_code=400, detail="API key provider belum diisi di aplikasi")
    try:
        models = await providers.list_models(prov)
    except Exception as e:
        raise HTTPException(status_code=502, detail=f"gagal mengambil model: {type(e).__name__}: {e}")
    return {"count": len(models), "models": models, "kind": providers.detect_kind(prov)}



# ---- cek model hidup/mati (dipasang saat setup provider) ----

class CheckModelsIn(BaseModel):
    models: list[str] = Field(default_factory=list)
    timeout: float = 20.0
    save_alive: bool = False


@app.get("/api/models/health", dependencies=[Depends(auth)])
def models_health(models: str = Query(default=""), timeout: float = Query(default=20.0, ge=2, le=60)) -> dict:
    """Cek cepat satu model (?models=a,b) atau semua model provider bila kosong."""
    prov = CFG.get("provider", {})
    if not (prov.get("api_key") or "").strip():
        raise HTTPException(status_code=400, detail="API key provider belum diisi di aplikasi")
    names = [m.strip() for m in models.split(",") if m.strip()]
    return {"pending": names, "note": "pakai POST /api/models/health untuk daftar banyak"}


@app.post("/api/models/health", dependencies=[Depends(auth)])
async def models_health_post(body: CheckModelsIn) -> dict:
    """Uji paralel model: hidup/mati + latensi. Dipakai saat memasang provider."""
    prov = CFG.get("provider", {})
    if not (prov.get("api_key") or "").strip():
        raise HTTPException(status_code=400, detail="API key provider belum diisi di aplikasi")
    names = [m.strip() for m in body.models if m.strip()]
    if not names:
        try:
            listed = await providers.list_models(prov)
            names = [m["id"] for m in listed]
        except Exception as e:  # noqa: BLE001
            raise HTTPException(status_code=502, detail=f"gagal mengambil daftar model: {e}")
    if len(names) > 200:
        names = names[:200]
    sem = asyncio.Semaphore(8)

    async def one(m: str) -> dict:
        async with sem:
            return await providers.ping_model(prov, m, body.timeout)

    rows = await asyncio.gather(*(one(m) for m in names))
    alive = [r for r in rows if r["ok"]]
    dead = [r for r in rows if not r["ok"]]
    if body.save_alive and alive:
        CFG.setdefault("provider", {})["models_alive"] = [r["model"] for r in alive]
        CFG["provider"]["models_checked_at"] = time.time()
        save_cfg(CFG)
    return {"count": len(rows), "alive": len(alive), "dead": len(dead),
            "results": rows}

# ---- github ----

@app.get("/api/github", dependencies=[Depends(auth)])
def github_info() -> dict:
    """Info repo GitHub yang terhubung (token tetap di server)."""
    try:
        return gh.info()
    except Exception as e:
        return {"ok": False, "detail": f"{type(e).__name__}: {e}"}


@app.get("/api/github/prs", dependencies=[Depends(auth)])
def github_prs() -> dict:
    try:
        return gh.prs()
    except Exception as e:
        return {"ok": False, "prs": [], "detail": f"{type(e).__name__}: {e}"}


@app.get("/api/github/files", dependencies=[Depends(auth)])
def github_files(path: str = Query(default="")) -> dict:
    try:
        return gh.files(path)
    except Exception as e:
        return {"ok": False, "files": [], "detail": f"{type(e).__name__}: {e}"}


@app.get("/api/github/file", dependencies=[Depends(auth)])
def github_file(path: str = Query(...)) -> dict:
    try:
        return gh.file_content(path)
    except Exception as e:
        return {"ok": False, "detail": f"{type(e).__name__}: {e}"}


class IssueIn(BaseModel):
    title: str
    body: str = ""


@app.post("/api/github/issue", dependencies=[Depends(auth)])
def github_issue(body: IssueIn) -> dict:
    try:
        return gh.issue_create(body.title, body.body)
    except Exception as e:
        return {"ok": False, "detail": f"{type(e).__name__}: {e}"}


# ---- sesi ----

@app.get("/api/sessions", dependencies=[Depends(auth)])
def sessions(q: str = Query(default=""), limit: int = Query(default=50, ge=1, le=200)) -> dict:
    """Daftar percakapan tersimpan (persisten di ~/.myosa-app/sessions)."""
    rows = history.list_summaries(q, limit)
    return {"sessions": rows, "count": len(rows), "query": q}


@app.post("/api/sessions", dependencies=[Depends(auth)])
def new_session(title: str = Query(default="")) -> dict:
    sid = history.new_id()
    rec = history.create(sid)
    if title.strip():
        rec = history.rename(sid, title) or rec
    s = get_session(sid)
    return {"id": s.id, "title": rec.get("title"), "workdir": s.workdir}


@app.get("/api/sessions/{sid}", dependencies=[Depends(auth)])
def session_detail(sid: str) -> dict:
    """Buka satu percakapan: pesan lengkap + pengaturan sesi."""
    rec = history.load(sid)
    if not rec:
        raise HTTPException(status_code=404, detail="percakapan tidak ada")
    s = get_session(sid)
    # muat konteks ke sesi runtime supaya lanjut tanpa kehilangan riwayat
    if not s.messages:
        s.messages = [m for m in rec.get("messages", [])
                      if m.get("role") in ("user", "assistant")]
    s.project_id = rec.get("project_id") or ""
    mem = features2.memory_get(sid)
    if mem.get("summary"):
        s.memory = mem["summary"]
        s.mode = rec.get("mode", s.mode)
        s.perm = int(rec.get("perm", s.perm))
        s.deep = rec.get("deep", s.deep)
    visible = []
    for m in rec.get("messages", []):
        if m.get("role") not in ("user", "assistant"):
            continue
        content = m.get("content") or ""
        if not content.strip() and not m.get("attachments"):
            continue
        row = {"role": m.get("role"), "content": content}
        if m.get("attachments"):
            row["attachments"] = [
                {**a, "image_url": f"/api/attachments/{a.get('attachment_id')}",
                 "thumbnail_url": (f"/api/attachments/{a.get('attachment_id')}/thumb"
                                   if a.get("has_thumb") else None)}
                for a in m["attachments"] if a.get("attachment_id")
            ]
        visible.append(row)
    return {
        "id": rec["id"], "title": rec.get("title"), "messages": visible,
        "mode": s.mode, "perm": s.perm, "deep": s.deep,
        "created": rec.get("created"), "updated": rec.get("updated"),
    }


@app.patch("/api/sessions/{sid}", dependencies=[Depends(auth)])
def rename_session(sid: str, title: str = Query(...)) -> dict:
    rec = history.rename(sid, title)
    if not rec:
        raise HTTPException(status_code=404, detail="percakapan tidak ada")
    return {"ok": True, "id": rec["id"], "title": rec["title"]}


@app.delete("/api/sessions/{sid}", dependencies=[Depends(auth)])
def del_session(sid: str) -> dict:
    existed = history.delete(sid)
    SESSIONS.pop(sid, None)
    return {"ok": True, "deleted": existed}


# ---- mode, izin, kedalaman berpikir ----

class SettingsIn(BaseModel):
    mode: str | None = None
    perm: int | None = Field(default=None, ge=0, le=3)
    deep: str | None = None
    session_id: str = "default"


@app.get("/api/settings", dependencies=[Depends(auth)])
def get_settings(session_id: str = Query(default="default")) -> dict:
    s = get_session(session_id)
    return {
        "session_id": s.id,
        "mode": s.mode,
        "perm": s.perm,
        "deep": s.deep,
        "persona": getattr(s, "persona", "default"),
        "memory_chars": len(getattr(s, "memory", "") or ""),
        "modes": features.MODE_INFO,
        "perm_levels": {str(k): {"name": v[0], "desc": v[1]}
                        for k, v in features.PERM_LEVELS.items()},
        "depths": ["normal", "dalam", "ekstrem"],
        "workdir": s.workdir,
        "messages": len(s.messages),
    }


@app.put("/api/settings", dependencies=[Depends(auth)])
def set_settings(body: SettingsIn) -> dict:
    s = get_session(body.session_id)
    if body.mode is not None:
        if body.mode not in features.MODE_INFO:
            raise HTTPException(status_code=400, detail="mode tidak dikenal")
        s.mode = body.mode
    if body.perm is not None:
        s.perm = int(body.perm)
    if body.deep is not None:
        if body.deep not in ("normal", "dalam", "ekstrem"):
            raise HTTPException(status_code=400, detail="kedalaman tidak dikenal")
        s.deep = body.deep
    return {"ok": True, "mode": s.mode, "perm": s.perm, "deep": s.deep}


# ---- doctor, shield, catatan, ekspor ----

@app.get("/api/usage", dependencies=[Depends(auth)])
def usage() -> dict:
    """Pemakaian server nyata (baca /proc & df), dipakai tab Server."""
    def read(path: str, default: str = "") -> str:
        try:
            with open(path, "r", encoding="utf-8") as f:
                return f.read().strip()
        except OSError:
            return default

    meminfo = read("/proc/meminfo")
    total = used = 0
    for line in meminfo.splitlines():
        if line.startswith("MemTotal:"):
            total = int(line.split()[1]) // 1024
        elif line.startswith("MemAvailable:"):
            avail = int(line.split()[1]) // 1024
            used = max(0, total - avail)
    disk = os.statvfs("/")
    disk_total = disk.f_blocks * disk.f_frsize
    disk_free = disk.f_bavail * disk.f_frsize
    return {
        "host": socket.gethostname(),
        "os": platform.platform(),
        "kernel": platform.release(),
        "uptime": f"{int(float(read('/proc/uptime', '0').split()[0]) // 3600)} jam",
        "load": " ".join(read("/proc/loadavg").split()[:3]),
        "cpu": os.cpu_count() or 0,
        "mem_used": used,
        "mem_total": total,
        "disk_used": f"{(disk_total - disk_free) / 2**30:.1f}G",
        "disk_total": f"{disk_total / 2**30:.0f}G",
        "pid": os.getpid(),
    }


@app.get("/api/doctor", dependencies=[Depends(auth)])
def doctor() -> dict:
    return features.doctor(CFG)


@app.get("/api/shield", dependencies=[Depends(auth)])
def shield() -> dict:
    return features.shield_state()


@app.get("/api/services", dependencies=[Depends(auth)])
def services(name: str = Query(...)) -> dict:
    """Status satu service systemd (baca nyata, bukan tebakan)."""
    if not re.fullmatch(r"[A-Za-z0-9@._-]{1,80}", name):
        raise HTTPException(status_code=400, detail="nama service tidak valid")
    def run(cmd: str) -> str:
        try:
            p = subprocess.run(cmd, shell=True, capture_output=True, text=True, timeout=8)
            return (p.stdout or "").strip()
        except Exception:
            return ""

    return {
        "name": name,
        "active": run(f"systemctl is-active {name}") or "unknown",
        "enabled": run(f"systemctl is-enabled {name}") or "unknown",
    }


@app.get("/api/logs", dependencies=[Depends(auth)])
def logs(service: str = Query(default=""), file: str = Query(default=""),
         lines: int = Query(default=40, ge=1, le=200)) -> dict:
    """Tail log service (journalctl) atau file di /var/log."""
    if service:
        if not re.fullmatch(r"[A-Za-z0-9@._-]{1,80}", service):
            raise HTTPException(status_code=400, detail="nama service tidak valid")
        cmd = f"journalctl -u {service} -n {lines} --no-pager 2>&1 | tail -{lines}"
    elif file:
        real = os.path.realpath(file)
        if not real.startswith("/var/log/"):
            raise HTTPException(status_code=400, detail="file harus di /var/log")
        cmd = f"tail -n {lines} {shlex.quote(real)}"
    else:
        raise HTTPException(status_code=400, detail="isi service atau file")
    try:
        p = subprocess.run(cmd, shell=True, capture_output=True, text=True, timeout=20)
        return {"output": ((p.stdout or "") + (p.stderr or "")).strip(), "lines": lines}
    except Exception as e:
        return {"output": f"ERROR: {type(e).__name__}: {e}", "lines": 0}


@app.get("/api/notes", dependencies=[Depends(auth)])
def notes(limit: int = Query(default=15, ge=1, le=100)) -> dict:
    return {"notes": features.note_list(limit)}


class NoteIn(BaseModel):
    text: str


@app.post("/api/notes", dependencies=[Depends(auth)])
def add_note(body: NoteIn) -> dict:
    out = features.note_add(body.text)
    return {"ok": out.startswith("OK"), "output": out}


@app.post("/api/chat/export", dependencies=[Depends(auth)])
def export_chat(body: SettingsIn) -> dict:
    s = get_session(body.session_id)
    if not s.messages:
        raise HTTPException(status_code=400, detail="percakapan masih kosong")
    path = features.export_chat(s.id, s.messages)
    return {"ok": True, "path": path, "bytes": os.path.getsize(path)}


# ---- lampiran (gambar dari chat) ----
#
# File disimpan di ~/.myosa-app/attachments/<id>/ (lihat attachments.py).
# Riwayat percakapan hanya menyimpan metadata, bukan Base64. Semua akses
# file wajib token: tidak ada folder yang diekspos ke publik.

@app.post("/api/attachments", dependencies=[Depends(auth)])
async def upload_attachment(file: UploadFile = File(...),
                            session_id: str = Query(default=""),
                            source: str = Query(default="upload")) -> dict:
    if source not in ("upload", "camera", "screenshot", "tool"):
        source = "upload"
    chunks: list[bytes] = []
    total = 0
    while chunk := await file.read(1 << 20):
        total += len(chunk)
        if total > attachments.MAX_BYTES:
            raise HTTPException(status_code=413,
                                detail=f"file terlalu besar (maks {attachments.MAX_BYTES // (1 << 20)} MB)")
        chunks.append(chunk)
    try:
        a = attachments.save(b"".join(chunks), file.filename or "lampiran",
                             mime_hint=file.content_type or "",
                             session_id=session_id, source=source)
    except ValueError as e:
        raise HTTPException(status_code=415, detail=str(e))
    return {"ok": True, "attachment": a.public()}


@app.get("/api/attachments/{aid}", dependencies=[Depends(auth)])
def get_attachment(aid: str):
    p = attachments.path_of(aid)
    if not p:
        raise HTTPException(status_code=404, detail="lampiran tidak ada")
    m = attachments.meta(aid) or {}
    return FileResponse(p, media_type=m.get("mime_type") or "application/octet-stream",
                        filename=m.get("file_name") or "lampiran",
                        headers={"Cache-Control": "private, max-age=86400"})


@app.get("/api/attachments/{aid}/thumb", dependencies=[Depends(auth)])
def get_attachment_thumb(aid: str):
    p = attachments.thumb_of(aid)
    if not p:
        raise HTTPException(status_code=404, detail="thumbnail tidak ada")
    mime = "image/png" if p.endswith(".png") else "image/jpeg"
    return FileResponse(p, media_type=mime,
                        headers={"Cache-Control": "private, max-age=86400"})


@app.get("/api/attachments/{aid}/info", dependencies=[Depends(auth)])
def attachment_info(aid: str) -> dict:
    m = attachments.meta(aid)
    if not m:
        raise HTTPException(status_code=404, detail="lampiran tidak ada")
    a = attachments.Attachment(
        attachment_id=m.get("attachment_id", aid),
        file_name=m.get("file_name", ""), mime_type=m.get("mime_type", ""),
        file_size=int(m.get("file_size") or 0), session_id=m.get("session_id", ""),
        sha256=m.get("sha256", ""), width=int(m.get("width") or 0),
        height=int(m.get("height") or 0), has_thumb=bool(m.get("has_thumb")),
        created_at=float(m.get("created_at") or 0), source=m.get("source", "upload"))
    return a.public()


@app.get("/api/attachments", dependencies=[Depends(auth)])
def attachments_stats() -> dict:
    return attachments.stats()


@app.post("/api/attachments/sweep", dependencies=[Depends(auth)])
def attachments_sweep(days: int = Query(default=attachments.RETENTION_DAYS, ge=1, le=365),
                      dry_run: bool = Query(default=True)) -> dict:
    """Bersihkan lampiran yatim. dry_run=true (bawaan) hanya melaporkan."""
    return attachments.sweep(days=days, dry_run=dry_run)


# ---- tim 6 sub-agen ----

class TeamIn(BaseModel):
    tugas: str
    session_id: str = "default"
    instruksi: dict[str, str] = Field(default_factory=dict)


@app.post("/api/team", dependencies=[Depends(auth)])
async def team_run(body: TeamIn) -> dict:
    """Jalankan 6 peran paralel. Hasil = usulan, tidak mengubah file apa pun."""
    if not body.tugas.strip():
        raise HTTPException(status_code=400, detail="tugas kosong")
    s = get_session(body.session_id)
    model = CFG.get("provider", {}).get("model")
    if not model:
        raise HTTPException(status_code=400, detail="model belum dipilih")
    client = make_client()
    events: list[dict] = []

    async def emit(ev: dict) -> None:
        events.append(ev)

    run = await features.run_team(client, model, body.tugas, body.instruksi, emit)
    return {
        "ok": True,
        "tugas": run.tugas,
        "elapsed": round((run.selesai or time.time()) - run.started, 1),
        "roles": features.TEAM_ROLES,
        "hasil": run.hasil,
        "events": events,
    }


@app.get("/api/team/last", dependencies=[Depends(auth)])
def team_last() -> dict:
    if not features.TEAM_HISTORY:
        return {"ok": True, "run": None}
    run = features.TEAM_HISTORY[-1]
    return {
        "ok": True,
        "run": {
            "tugas": run.tugas,
            "elapsed": round((run.selesai or time.time()) - run.started, 1),
            "roles": features.TEAM_ROLES,
            "hasil": run.hasil,
        },
    }


# ---- chat (non-stream, cadangan) ----

@app.post("/api/chat", dependencies=[Depends(auth)])
async def chat(body: ChatIn) -> dict:
    s = get_session(body.session_id)
    model = body.model or CFG.get("provider", {}).get("model")
    if not model:
        raise HTTPException(status_code=400, detail="model belum dipilih")
    if not body.message.strip() and not body.attachment_ids:
        raise HTTPException(status_code=400, detail="pesan kosong")
    client = make_client()
    metas = [attachment_meta(a) for a in body.attachment_ids]
    s.messages.append({"role": "user",
                       "content": build_user_content(body.message, body.attachment_ids),
                       **({"attachments": metas} if metas else {})})
    events: list[dict] = []

    async def emit(ev: dict) -> None:
        events.append(ev)

    extra = await _mcp_tools_safe()
    await engine.run_turn(client, model, s, emit, APPROVALS,
                          prov=CFG.get("provider", {}), extra_tools=extra)
    return {"events": events, "attachments": metas}


@app.post("/api/approve", dependencies=[Depends(auth)])
def approve(body: ApproveIn) -> dict:
    ok = APPROVALS.resolve(body.approval_id, body.allow, body.always)
    return {"ok": ok}


@app.post("/api/chat/stop", dependencies=[Depends(auth)])
def stop_chat() -> dict:
    """Tolak semua permintaan izin yang menggantung (efek: agent berhenti menunggu)."""
    n = 0
    for aid in list(APPROVALS.pending):
        if APPROVALS.resolve(aid, False, False):
            n += 1
    return {"cancelled": n}


# ---- file manager ----

@app.get("/api/files", dependencies=[Depends(auth)])
def files(path: str = Query(default="."), session_id: str = Query(default="default")) -> dict:
    s = get_session(session_id)
    target = Path(s.path(path)).expanduser()
    if not target.is_dir():
        raise HTTPException(status_code=404, detail=f"bukan folder: {target}")
    items = []
    try:
        for p in sorted(target.iterdir(), key=lambda x: (not x.is_dir(), x.name.lower()))[:500]:
            try:
                st = p.stat()
                items.append({
                    "name": p.name,
                    "path": str(p),
                    "is_dir": p.is_dir(),
                    "size": 0 if p.is_dir() else st.st_size,
                    "mtime": int(st.st_mtime),
                })
            except OSError:
                continue
    except PermissionError:
        raise HTTPException(status_code=403, detail="tidak punya izin membaca folder ini")
    parent = str(target.parent) if str(target) != "/" else None
    return {"path": str(target), "parent": parent, "items": items}


@app.get("/api/files/read", dependencies=[Depends(auth)])
def read_file(path: str = Query(...), session_id: str = Query(default="default")) -> dict:
    s = get_session(session_id)
    p = Path(s.path(path))
    if not p.is_file():
        raise HTTPException(status_code=404, detail="file tidak ada")
    if p.stat().st_size > 2_000_000:
        raise HTTPException(status_code=413, detail="file terlalu besar untuk ditampilkan (>2 MB)")
    try:
        text = p.read_text("utf-8", errors="replace")
    except OSError as e:
        raise HTTPException(status_code=500, detail=str(e))
    return {"path": str(p), "size": p.stat().st_size, "content": text}


@app.post("/api/files/write", dependencies=[Depends(auth)])
def write_file(body: WriteIn, session_id: str = Query(default="default")) -> dict:
    s = get_session(session_id)
    p = Path(s.path(body.path))
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(body.content, "utf-8")
    return {"ok": True, "path": str(p), "size": p.stat().st_size}


@app.get("/api/files/download", dependencies=[Depends(auth)])
def download(path: str = Query(...), session_id: str = Query(default="default")):
    s = get_session(session_id)
    p = Path(s.path(path))
    if not p.is_file():
        raise HTTPException(status_code=404, detail="file tidak ada")
    return FileResponse(str(p), filename=p.name)


@app.post("/api/files/upload", dependencies=[Depends(auth)])
async def upload(file: UploadFile = File(...), path: str = Query(default="."),
                 session_id: str = Query(default="default")) -> dict:
    s = get_session(session_id)
    folder = Path(s.path(path))
    folder.mkdir(parents=True, exist_ok=True)
    dest = folder / os.path.basename(file.filename or "unggahan")
    size = 0
    with open(dest, "wb") as f:
        while chunk := await file.read(1 << 20):
            size += len(chunk)
            f.write(chunk)
    return {"ok": True, "path": str(dest), "size": size}


@app.post("/api/files/mkdir", dependencies=[Depends(auth)])
def mkdir(body: PathIn, session_id: str = Query(default="default")) -> dict:
    s = get_session(session_id)
    p = Path(s.path(body.path))
    p.mkdir(parents=True, exist_ok=True)
    return {"ok": True, "path": str(p)}


# ---- terminal ----

@app.post("/api/run", dependencies=[Depends(auth)])
def run_cmd(body: RunIn) -> dict:
    """Jalankan perintah sekali lewat terminal (dipakai tab 'Terminal' di app)."""
    s = get_session(body.session_id)
    os.makedirs(s.workdir, exist_ok=True)
    t0 = time.time()
    try:
        p = subprocess.run(body.cmd, shell=True, cwd=s.workdir, capture_output=True,
                           text=True, timeout=body.timeout)
        return {"exit": p.returncode, "stdout": engine.cut(p.stdout or ""),
                "stderr": engine.cut(p.stderr or ""), "elapsed": round(time.time() - t0, 2),
                "cwd": s.workdir}
    except subprocess.TimeoutExpired:
        raise HTTPException(status_code=408, detail=f"perintah melebihi {body.timeout}s")
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"{type(e).__name__}: {e}")


# ---- websocket chat streaming ----

@app.websocket("/ws/chat")
async def ws_chat(ws: WebSocket, token: str = Query(default=""),
                  session_id: str = Query(default="default")) -> None:
    if not secrets.compare_digest(token, TOKEN):
        await ws.close(code=4401)
        return
    await ws.accept()
    s = get_session(session_id)
    await ws.send_json({"type": "ready", "session_id": s.id, "workdir": s.workdir,
                        "model": CFG.get("provider", {}).get("model", ""),
                        "provider": CFG.get("provider", {}).get("name", ""),
                        "mode": s.mode, "perm": s.perm, "deep": s.deep})

    send_lock = asyncio.Lock()
    agent_task: asyncio.Task | None = None

    async def emit(ev: dict) -> None:
        """Kirim event ke klien; aman dipanggil dari task agent maupun loop utama."""
        async with send_lock:
            await ws.send_json(ev)

    try:
        while True:
            data = await ws.receive_json()
            kind = data.get("type")
            if kind == "ping":
                await ws.send_json({"type": "pong"})
                continue
            if kind == "approve":
                APPROVALS.resolve(data.get("approval_id", ""), bool(data.get("allow")),
                                  bool(data.get("always", False)))
                continue
            if kind == "set_workdir":
                target = Path(s.path(data.get("path", "")))
                if target.is_dir():
                    s.workdir = str(target)
                    await ws.send_json({"type": "workdir", "path": s.workdir})
                else:
                    await ws.send_json({"type": "error", "message": "folder tidak ada"})
                continue
            if kind == "reset":
                s.messages.clear()
                await ws.send_json({"type": "reset_ok"})
                continue
            if kind != "message":
                await ws.send_json({"type": "error", "message": f"tipe tidak dikenal: {kind}"})
                continue

            text = (data.get("text") or "").strip()
            raw_ids = data.get("attachment_ids")
            att_ids = ([str(i) for i in raw_ids if i] if isinstance(raw_ids, list) else []) \
                [:attachments.MAX_FILES_PER_MESSAGE]
            if not text and not att_ids:
                continue
            model = data.get("model") or CFG.get("provider", {}).get("model")
            if not model:
                await ws.send_json({"type": "error",
                                    "message": "Model belum dipilih. Buka Pengaturan → Provider → Ambil model."})
                continue
            try:
                client = make_client()
            except HTTPException as e:
                await ws.send_json({"type": "error", "message": str(e.detail)})
                continue

            # Lampiran: hanya id yang benar-benar ada yang dipakai.
            metas = []
            for aid in att_ids:
                try:
                    metas.append(attachment_meta(aid))
                except HTTPException:
                    await ws.send_json({"type": "attachment.upload.failed",
                                        "attachment_id": aid,
                                        "error": "lampiran tidak ada di server"})
            content = build_user_content(text, [m["attachment_id"] for m in metas])
            s.messages.append({"role": "user", "content": content,
                               **({"attachments": metas} if metas else {})})
            await ws.send_json({"type": "user_ack", "attachment_ids":
                                [m["attachment_id"] for m in metas]})
            if metas:
                await ws.send_json({"type": "attachment.upload.completed",
                                    "attachments": metas})

            # Simpan pesan user ke riwayat persisten (dibuat bila belum ada).
            try:
                rec = history.load(s.id)
                if rec is None:
                    rec = history.create(s.id, mode=s.mode, perm=s.perm, deep=s.deep)
                saved = {"role": "user", "content": text or "(lampiran)"}
                if metas:
                    saved["attachments"] = metas
                seed = text or (metas[0].get("file_name") if metas else "") or ""
                history.append_messages(s.id, [saved], title_seed=seed)
                await ws.send_json({"type": "session", "id": s.id,
                                    "title": rec.get("title") or history.title_from(seed)})
            except OSError:
                pass

            # Jalankan agent di task terpisah supaya loop ini tetap bisa menerima
            # pesan "approve" saat agent sedang menunggu izin tool.
            if agent_task and not agent_task.done():
                await ws.send_json({"type": "error", "message": "Masih ada tugas berjalan. Tunggu atau tekan Stop."})
                continue

            async def emit_and_save(ev: dict, _s=s, _model=model) -> None:
                """Teruskan event ke klien; simpan jawaban assistant saat giliran selesai."""
                await emit(ev)
                if ev.get("type") != "done":
                    return
                try:
                    tk = ev.get("tokens") or {}
                    t_in = int(tk.get("in") or 0)
                    t_out = int(tk.get("out") or 0)
                    if not (t_in or t_out):
                        # provider tidak melaporkan usage: perkiraan kasar
                        t_in = sum(len(str(m.get("content") or "")) for m in _s.messages) // 4
                        t_out = int(ev.get("tokens_out") or 0)
                    features2.usage_record(_model, t_in, t_out, _s.id)
                    features2.webhook_fire("done", {"session_id": _s.id, "model": _model,
                                                    "steps": ev.get("steps"),
                                                    "elapsed": ev.get("elapsed")})
                except Exception:
                    pass
                try:
                    rec = history.load(_s.id)
                    if rec is None:
                        return
                    msgs = rec.get("messages") or []
                    # pesan assistant terakhir ada di akhir riwayat runtime
                    tail = [m for m in _s.messages if m.get("role") == "assistant"
                            and (m.get("content") or "").strip()]
                    if tail:
                        last = tail[-1]
                        already = bool(msgs) and msgs[-1].get("role") == "assistant" \
                            and msgs[-1].get("content") == last.get("content")
                        if not already:
                            history.append_messages(_s.id, [{
                                "role": "assistant", "content": last.get("content") or ""}])
                except OSError:
                    pass

            extra = await _mcp_tools_safe()
            agent_task = asyncio.create_task(
                engine.run_turn(client, model, s, emit_and_save, APPROVALS,
                                prov=CFG.get("provider", {}), extra_tools=extra)
            )
    except WebSocketDisconnect:
        return
    except Exception as e:
        try:
            await ws.send_json({"type": "error", "message": f"{type(e).__name__}: {e}"})
        except Exception:
            pass
        return


@app.get("/api/device", dependencies=[Depends(auth)])
def device_status() -> dict:
    return BRIDGE.describe()


class DeviceRunIn(BaseModel):
    action: str
    x: int | None = None
    y: int | None = None
    x1: int | None = None
    y1: int | None = None
    x2: int | None = None
    y2: int | None = None
    text: str | None = None
    direction: str | None = None
    key: str | None = None
    package: str | None = None
    duration_ms: int | None = None


@app.post("/api/device/run", dependencies=[Depends(auth)])
async def device_run(body: DeviceRunIn) -> dict:
    """Uji manual dari aplikasi: jalankan satu aksi HP tanpa lewat agent."""
    args = {k: v for k, v in body.model_dump().items() if v is not None and k != "action"}
    out = await BRIDGE.run(body.action, args)
    return {"ok": out.startswith("OK"), "output": out}


# ---- websocket perangkat (HP) ----
@app.websocket("/ws/device")
async def ws_device(ws: WebSocket, token: str = Query(default="")) -> None:
    """Kanal perintah ke aplikasi Android. Aplikasi yang menyambung = perangkat aktif."""
    if not secrets.compare_digest(token, TOKEN):
        await ws.close(code=4401)
        return
    await ws.accept()
    await BRIDGE.attach(ws, channel="device")
    try:
        await ws.send_json({"type": "hello", "server": APP_NAME, "version": VERSION,
                            "channel": "device"})
        while True:
            data = await ws.receive_json()
            kind = data.get("type")
            if kind == "info":
                BRIDGE.set_info(data.get("info") or {})
                continue
            if kind == "ping":
                await ws.send_json({"type": "pong"})
                continue
            if kind == "result":
                BRIDGE.resolve(str(data.get("id") or ""), data)
                continue
    except WebSocketDisconnect:
        pass
    except Exception:
        pass
    finally:
        await BRIDGE.detach(ws)


# ---- websocket kanal HP (terpisah dari kanal chat) ----
@app.websocket("/ws/phone")
async def ws_phone(ws: WebSocket, token: str = Query(default="")) -> None:
    """Kanal perangkat versi mandiri. Aplikasi boleh pakai ini atau /ws/device.

    Perangkat yang paling akhir menyambung menjadi perangkat aktif; semua
    hasil perintah tetap dicocokkan lewat id, jadi tidak ada hasil nyasar.
    """
    if not secrets.compare_digest(token, TOKEN):
        await ws.close(code=4401)
        return
    await ws.accept()
    await BRIDGE.attach(ws, channel="phone")
    try:
        await ws.send_json({"type": "hello", "server": APP_NAME, "version": VERSION,
                            "channel": "phone"})
        while True:
            data = await ws.receive_json()
            kind = data.get("type")
            if kind == "info":
                BRIDGE.set_info(data.get("info") or {})
            elif kind == "ping":
                await ws.send_json({"type": "pong"})
            elif kind == "result":
                BRIDGE.resolve(str(data.get("id") or ""), data)
    except WebSocketDisconnect:
        pass
    except Exception:
        pass
    finally:
        await BRIDGE.detach(ws)

# ====================================================================== v3.0.0
# 10 fitur baru: MCP hub, provider Anthropic/Gemini, persona, memory,
# scheduler, webhooks, search, stats, backup, vault + izin per-tool.

# ---- 1. MCP hub ----

class McpIn(BaseModel):
    name: str
    transport: str = "stdio"
    command: str = ""
    args: list[str] = Field(default_factory=list)
    env: dict[str, str] = Field(default_factory=dict)
    url: str = ""
    headers: dict[str, str] = Field(default_factory=dict)
    enabled: bool = True


@app.get("/api/mcp", dependencies=[Depends(auth)])
def mcp_list() -> dict:
    return {"servers": mcphub.list_servers(), "count": len(mcphub.list_servers())}


@app.post("/api/mcp", dependencies=[Depends(auth)])
async def mcp_add(body: McpIn) -> dict:
    try:
        env = {k: features2.vault_render(v) for k, v in (body.env or {}).items()}
        hdr = {k: features2.vault_render(v) for k, v in (body.headers or {}).items()}
        entry = mcphub.add_server({**body.model_dump(), "env": env, "headers": hdr})
    except ValueError as e:
        raise HTTPException(status_code=400, detail=str(e))
    return {"ok": True, "server": {k: v for k, v in entry.items() if k not in ("env", "headers")}}


@app.delete("/api/mcp/{name}", dependencies=[Depends(auth)])
async def mcp_remove(name: str) -> dict:
    ok = mcphub.remove_server(name)
    await mcphub.REGISTRY.close_all()
    return {"ok": ok}


@app.get("/api/mcp/status", dependencies=[Depends(auth)])
async def mcp_status() -> dict:
    rows = await mcphub.REGISTRY.status()
    return {"servers": rows, "ok": sum(1 for r in rows if r["ok"])}


@app.get("/api/mcp/tools", dependencies=[Depends(auth)])
async def mcp_tools(name: str = Query(default="")) -> dict:
    if name:
        try:
            tools = await mcphub.REGISTRY.list_tools(name)
        except Exception as e:  # noqa: BLE001
            raise HTTPException(status_code=502, detail=f"{type(e).__name__}: {e}")
        return {"server": name, "tools": tools}
    return {"tools": await mcphub.REGISTRY.all_tools()}


class McpCallIn(BaseModel):
    server: str
    tool: str
    args: dict = Field(default_factory=dict)


@app.post("/api/mcp/call", dependencies=[Depends(auth)])
async def mcp_call(body: McpCallIn) -> dict:
    out = await mcphub.REGISTRY.call_tool(body.server, body.tool, body.args)
    return {"ok": not out.startswith("ERROR"), "output": engine.cut(out, 8000)}


# ---- 2. provider presets ----

@app.get("/api/provider/presets", dependencies=[Depends(auth)])
def provider_presets() -> dict:
    return {"presets": providers.PRESETS, "env": providers.check_env()}


# ---- 3. persona ----

class PersonaIn(BaseModel):
    name: str
    desc: str = ""
    prompt: str = ""
    temperature: float | None = None


@app.get("/api/personas", dependencies=[Depends(auth)])
def personas() -> dict:
    return {"personas": features2.personas_list()}


@app.post("/api/personas", dependencies=[Depends(auth)])
def persona_save(body: PersonaIn) -> dict:
    try:
        p = features2.persona_save(body.model_dump())
    except ValueError as e:
        raise HTTPException(status_code=400, detail=str(e))
    return {"ok": True, "persona": p}


@app.delete("/api/personas/{name}", dependencies=[Depends(auth)])
def persona_delete(name: str) -> dict:
    return {"ok": features2.persona_delete(name)}


class PersonaPickIn(BaseModel):
    session_id: str = "default"
    persona: str = "default"


@app.post("/api/personas/use", dependencies=[Depends(auth)])
def persona_use(body: PersonaPickIn) -> dict:
    s = get_session(body.session_id)
    p = features2.persona_get(body.persona)
    if not p:
        raise HTTPException(status_code=404, detail="persona tidak ada")
    s.persona = p["name"]
    s.temperature = p.get("temperature")
    return {"ok": True, "session_id": s.id, "persona": s.persona,
            "temperature": s.temperature}


# ---- 4. memory ----

@app.get("/api/memory/{sid}", dependencies=[Depends(auth)])
def memory_get(sid: str) -> dict:
    return features2.memory_get(sid)


class MemoryIn(BaseModel):
    summary: str


@app.post("/api/memory/{sid}", dependencies=[Depends(auth)])
def memory_set(sid: str, body: MemoryIn) -> dict:
    return {"ok": True, **features2.memory_set(sid, body.summary, 0)}


@app.delete("/api/memory/{sid}", dependencies=[Depends(auth)])
def memory_clear(sid: str) -> dict:
    features2.memory_clear(sid)
    return {"ok": True}


# ---- 5. scheduler ----

class ScheduleIn(BaseModel):
    id: str | None = None
    name: str = "Tugas"
    cron: str
    prompt: str
    session_id: str = "default"
    enabled: bool = True


@app.get("/api/schedules", dependencies=[Depends(auth)])
def schedules() -> dict:
    return {"schedules": features2.schedules_list()}


@app.post("/api/schedules", dependencies=[Depends(auth)])
def schedule_save(body: ScheduleIn) -> dict:
    try:
        job = features2.schedule_save(body.model_dump())
    except ValueError as e:
        raise HTTPException(status_code=400, detail=str(e))
    return {"ok": True, "job": job}


@app.delete("/api/schedules/{jid}", dependencies=[Depends(auth)])
def schedule_delete(jid: str) -> dict:
    return {"ok": features2.schedule_delete(jid)}


# ---- 6. webhooks ----

class WebhookIn(BaseModel):
    id: str | None = None
    name: str = "Webhook"
    url: str
    events: list[str] = Field(default_factory=lambda: ["done"])
    enabled: bool = True


@app.get("/api/webhooks", dependencies=[Depends(auth)])
def webhooks() -> dict:
    return {"webhooks": features2.webhooks_list()}


@app.post("/api/webhooks", dependencies=[Depends(auth)])
def webhook_save(body: WebhookIn) -> dict:
    try:
        h = features2.webhook_save(body.model_dump())
    except ValueError as e:
        raise HTTPException(status_code=400, detail=str(e))
    return {"ok": True, "webhook": h}


@app.delete("/api/webhooks/{hid}", dependencies=[Depends(auth)])
def webhook_delete(hid: str) -> dict:
    return {"ok": features2.webhook_delete(hid)}


class WebhookTestIn(BaseModel):
    event: str = "test"
    payload: dict = Field(default_factory=dict)


@app.post("/api/webhooks/test", dependencies=[Depends(auth)])
def webhook_test(body: WebhookTestIn) -> dict:
    sent = features2.webhook_fire(body.event, body.payload or {"message": "uji dari Myosa"})
    return {"ok": sent > 0, "sent": sent}


# ---- 7. pencarian riwayat ----

@app.get("/api/search", dependencies=[Depends(auth)])
def search(q: str = Query(..., min_length=1), limit: int = Query(default=30, ge=1, le=100)) -> dict:
    rows = features2.search_history(q, limit)
    return {"query": q, "count": len(rows), "results": rows}


# ---- 8. statistik pemakaian ----

@app.get("/api/stats", dependencies=[Depends(auth)])
def stats() -> dict:
    return features2.usage_stats()


class StatsIn(BaseModel):
    model: str = ""
    tokens_in: int = 0
    tokens_out: int = 0
    session_id: str = ""


@app.post("/api/stats/record", dependencies=[Depends(auth)])
def stats_record(body: StatsIn) -> dict:
    return {"ok": True, **features2.usage_record(body.model, body.tokens_in,
                                                 body.tokens_out, body.session_id)}


# ---- 9. backup & restore ----

@app.get("/api/backups", dependencies=[Depends(auth)])
def backups() -> dict:
    return {"backups": features2.backup_list()}


@app.post("/api/backups", dependencies=[Depends(auth)])
def backup_create(include_secrets: bool = Query(default=False)) -> dict:
    return features2.backup_create(include_secrets=include_secrets)


class RestoreIn(BaseModel):
    file: str


@app.post("/api/backups/restore", dependencies=[Depends(auth)])
def backup_restore(body: RestoreIn) -> dict:
    try:
        return features2.backup_restore(body.file)
    except ValueError as e:
        raise HTTPException(status_code=400, detail=str(e))


# ---- 10. vault + izin per-tool ----

class VaultIn(BaseModel):
    name: str
    value: str


@app.get("/api/vault", dependencies=[Depends(auth)])
def vault_list() -> dict:
    return {"keys": features2.vault_list()}


@app.post("/api/vault", dependencies=[Depends(auth)])
def vault_set(body: VaultIn) -> dict:
    try:
        return features2.vault_set(body.name, body.value)
    except ValueError as e:
        raise HTTPException(status_code=400, detail=str(e))


@app.delete("/api/vault/{name}", dependencies=[Depends(auth)])
def vault_delete(name: str) -> dict:
    return {"ok": features2.vault_delete(name)}


class ToolPermIn(BaseModel):
    tool: str
    mode: str


@app.get("/api/tool-perms", dependencies=[Depends(auth)])
def tool_perms() -> dict:
    return {"perms": features2.tool_perms_get()}


@app.post("/api/tool-perms", dependencies=[Depends(auth)])
def tool_perm_set(body: ToolPermIn) -> dict:
    try:
        return features2.tool_perm_set(body.tool, body.mode)
    except ValueError as e:
        raise HTTPException(status_code=400, detail=str(e))


# ====================================================================== v4.0.0
# 5 fitur ala ChatGPT: Canvas/Artifacts, Branch, Voice, Web Search, Projects.

# ---- 1. Canvas / Artifacts ----

@app.get("/api/artifacts", dependencies=[Depends(auth)])
def artifacts_list(session_id: str = Query(default="default")) -> dict:
    """Semua artifact (blok kode) dari percakapan sesi ini."""
    rec = history.load(session_id) or {}
    out: list[dict] = []
    for i, m in enumerate(rec.get("messages") or []):
        if m.get("role") != "assistant":
            continue
        for a in chatplus.extract_artifacts(m.get("content") or ""):
            a["message_index"] = i
            out.append(a)
    return {"session_id": session_id, "count": len(out), "artifacts": out}


class ArtifactIn(BaseModel):
    text: str


@app.post("/api/artifacts/extract", dependencies=[Depends(auth)])
def artifacts_extract(body: ArtifactIn) -> dict:
    """Ekstrak artifact dari teks jawaban (dipakai aplikasi saat streaming)."""
    arts = chatplus.extract_artifacts(body.text)
    return {"count": len(arts), "artifacts": arts}


# ---- 2. Branch / Fork ----

class BranchIn(BaseModel):
    at_index: int | None = None
    title: str = ""
    keep_after: bool = False


@app.post("/api/sessions/{sid}/branch", dependencies=[Depends(auth)])
def session_branch(sid: str, body: BranchIn) -> dict:
    try:
        r = chatplus.fork_session(sid, body.at_index, body.title, body.keep_after)
    except ValueError as e:
        raise HTTPException(status_code=404, detail=str(e))
    return {"ok": True, **r}


@app.get("/api/sessions/{sid}/branches", dependencies=[Depends(auth)])
def session_branches(sid: str) -> dict:
    try:
        return chatplus.branch_tree(sid)
    except ValueError as e:
        raise HTTPException(status_code=404, detail=str(e))


# ---- 3. Voice / Read Aloud ----

class VoiceIn(BaseModel):
    auto_speak: bool | None = None
    rate: float | None = None
    pitch: float | None = None
    locale: str | None = None
    voice: str | None = None


@app.get("/api/voice", dependencies=[Depends(auth)])
def voice_get() -> dict:
    return chatplus.voice_get()


@app.put("/api/voice", dependencies=[Depends(auth)])
def voice_set(body: VoiceIn) -> dict:
    return chatplus.voice_set(body.model_dump(exclude_none=True))


# ---- 4. Web Search ----

class WebSearchIn(BaseModel):
    query: str
    n: int = 5
    fetch_top: int = 2


@app.post("/api/websearch", dependencies=[Depends(auth)])
def websearch(body: WebSearchIn) -> dict:
    try:
        return chatplus.web_search(body.query, n=body.n, fetch_top=body.fetch_top)
    except ValueError as e:
        raise HTTPException(status_code=400, detail=str(e))
    except Exception as e:
        raise HTTPException(status_code=502, detail=f"{type(e).__name__}: {e}")


# ---- 5. Projects ----

class ProjectIn(BaseModel):
    id: str | None = None
    name: str
    desc: str = ""
    instructions: str = ""
    color: str = "#7C6CF0"


@app.get("/api/projects", dependencies=[Depends(auth)])
def projects_list() -> dict:
    rows = chatplus.projects_list()
    for p in rows:
        p["sessions"] = len(chatplus.project_sessions(p["id"]))
    return {"projects": rows, "count": len(rows)}


@app.post("/api/projects", dependencies=[Depends(auth)])
def project_save(body: ProjectIn) -> dict:
    try:
        p = chatplus.project_save(body.model_dump())
    except ValueError as e:
        raise HTTPException(status_code=400, detail=str(e))
    return {"ok": True, "project": p}


@app.delete("/api/projects/{pid}", dependencies=[Depends(auth)])
def project_delete(pid: str) -> dict:
    return {"ok": chatplus.project_delete(pid)}


@app.get("/api/projects/{pid}/sessions", dependencies=[Depends(auth)])
def project_sessions(pid: str) -> dict:
    return {"project_id": pid, "sessions": chatplus.project_sessions(pid)}


class AssignIn(BaseModel):
    session_id: str
    project_id: str | None = None


@app.post("/api/projects/assign", dependencies=[Depends(auth)])
def project_assign(body: AssignIn) -> dict:
    try:
        return chatplus.project_assign(body.session_id, body.project_id)
    except ValueError as e:
        raise HTTPException(status_code=400, detail=str(e))


# ====================================================================== V3.0.0
# Task store, multi-device, automation, workspace, events.

@app.get("/api/versions", dependencies=[Depends(auth)])
def get_versions() -> dict:
    return {"versions": versions.info(), "changelog": versions.CHANGELOG}


@app.get("/api/tasks", dependencies=[Depends(auth)])
def tasks_list(status: str = Query(default=""), limit: int = Query(default=50, ge=1, le=200)) -> dict:
    rows = taskstore.list_tasks(status=status, limit=limit)
    return {"tasks": rows, "count": len(rows), "stats": taskstore.stats()}


class TaskIn(BaseModel):
    kind: str = "automation"
    title: str
    args: dict = Field(default_factory=dict)
    device_id: str = ""
    session_id: str = ""


@app.post("/api/tasks", dependencies=[Depends(auth)])
def task_create(body: TaskIn) -> dict:
    t = taskstore.create(body.kind, body.title, body.args, body.device_id, body.session_id)
    return {"ok": True, "task": t}


@app.get("/api/tasks/{tid}", dependencies=[Depends(auth)])
def task_get(tid: str) -> dict:
    t = taskstore.get(tid)
    if not t:
        raise HTTPException(status_code=404, detail="task tidak ada")
    return {"task": t}


class TaskUpdateIn(BaseModel):
    status: str | None = None
    result: str | None = None
    error: str | None = None


@app.post("/api/tasks/{tid}", dependencies=[Depends(auth)])
def task_update(tid: str, body: TaskUpdateIn) -> dict:
    fields = {k: v for k, v in body.model_dump().items() if v is not None}
    try:
        t = taskstore.update(tid, **fields)
    except ValueError as e:
        raise HTTPException(status_code=400, detail=str(e))
    if not t:
        raise HTTPException(status_code=404, detail="task tidak ada")
    return {"ok": True, "task": t}


class TaskStepIn(BaseModel):
    label: str
    status: str = "running"
    detail: str = ""


@app.post("/api/tasks/{tid}/step", dependencies=[Depends(auth)])
def task_step(tid: str, body: TaskStepIn) -> dict:
    t = taskstore.add_event(tid, body.label, body.status, body.detail)
    if not t:
        raise HTTPException(status_code=404, detail="task tidak ada")
    return {"ok": True, "task": t}


@app.post("/api/tasks/{tid}/cancel", dependencies=[Depends(auth)])
def task_cancel(tid: str) -> dict:
    t = taskstore.cancel(tid)
    if not t:
        raise HTTPException(status_code=404, detail="task tidak ada")
    return {"ok": True, "task": t}


@app.get("/api/events", dependencies=[Depends(auth)])
def events_list(since: int = Query(default=0, ge=0), limit: int = Query(default=100, ge=1, le=500)) -> dict:
    rows = events.since(since, limit)
    return {"events": rows, "count": len(rows), "last_seq": events.last_seq()}


@app.get("/api/devices", dependencies=[Depends(auth)])
def devices_list() -> dict:
    rows = BRIDGE.devices()
    return {"devices": rows, "count": len(rows), "status": BRIDGE.status()}


@app.get("/api/automation", dependencies=[Depends(auth)])
def automation_info() -> dict:
    """Kemampuan automasi yang dikenal backend + status perangkat."""
    return {
        "tools": tools_v3.TOOLS_V3,
        "capabilities": tools_v3.capabilities(),
        "device": BRIDGE.status(),
        "tasks": taskstore.stats(),
    }


class WorkspaceIn(BaseModel):
    session_id: str = "default"


@app.get("/api/workspace", dependencies=[Depends(auth)])
def workspace_get(session_id: str = Query(default="default")) -> dict:
    """Media & workspace: hitung lampiran nyata per sesi + status penyimpanan."""
    stats = attachments.stats()
    rec = history.load(session_id) or {}
    per_session = 0
    for m in rec.get("messages") or []:
        per_session += len(m.get("attachments") or [])
    return {
        "session_id": session_id,
        "attachments_session": per_session,
        "attachments_total": stats.get("count", 0),
        "bytes_total": stats.get("bytes", 0),
        "storage": stats,
        "messages": len(rec.get("messages") or []),
    }


# ====================================================================== Terminal Engine
# Dua lingkungan: local (VPS ini) dan remote (host terdaftar, ssh BatchMode).

class TerminalIn(BaseModel):
    cmd: str
    env: str = "local"          # local | remote
    host: str = ""
    session_id: str = "default"
    timeout: float = 30.0


@app.post("/api/terminal/run", dependencies=[Depends(auth)])
async def terminal_run(body: TerminalIn) -> dict:
    s = get_session(body.session_id)
    r = await terminal.run(body.env, body.cmd, session_id=body.session_id,
                           host=body.host, workdir=s.workdir, timeout=body.timeout)
    if r.get("error") and r.get("exit") == -1 and "task_id" not in r:
        raise HTTPException(status_code=400, detail=r["error"])
    return r


@app.post("/api/terminal/cancel", dependencies=[Depends(auth)])
def terminal_cancel(task_id: str = Query(...)) -> dict:
    ok = terminal.cancel(task_id)
    if ok:
        taskstore.update(task_id, status="cancelled", error="dibatalkan user")
    return {"ok": ok, "task_id": task_id}


@app.get("/api/terminal/history", dependencies=[Depends(auth)])
def terminal_history(session_id: str = Query(default="default"),
                     limit: int = Query(default=30, ge=1, le=100)) -> dict:
    rows = terminal.history(session_id, limit)
    return {"history": rows, "count": len(rows)}


@app.get("/api/terminal/stats", dependencies=[Depends(auth)])
def terminal_stats() -> dict:
    return {**terminal.stats(), "tasks": taskstore.stats()}


@app.websocket("/ws/terminal")
async def ws_terminal(ws: WebSocket, token: str = Query(default=""),
                      session_id: str = Query(default="default")) -> None:
    """Terminal streaming: kirim {"type":"run","cmd":..,"env":"local|remote","host":..}.

    Server membalas event berurutan:
        {"type":"started","task_id":..,"env":..}
        {"type":"stdout","text":..} / {"type":"stderr","text":..}
        {"type":"done","task_id":..,"exit":..,"ok":..,"elapsed":..,"error":..}
        {"type":"error","message":..}
    """
    if not secrets.compare_digest(token, TOKEN):
        await ws.close(code=4401)
        return
    await ws.accept()
    await ws.send_json({"type": "ready", "session_id": session_id,
                        "envs": ["local", "remote"], "hosts": terminal.stats()["hosts"]})
    send_lock = asyncio.Lock()
    current: dict[str, asyncio.Task] = {}

    async def emit(ev: dict) -> None:
        async with send_lock:
            try:
                await ws.send_json(ev)
            except Exception:
                pass

    try:
        while True:
            data = await ws.receive_json()
            kind = data.get("type")
            if kind == "ping":
                await ws.send_json({"type": "pong"})
                continue
            if kind == "cancel":
                tid = str(data.get("task_id") or "")
                terminal.cancel(tid)
                t = current.get(tid)
                if t and not t.done():
                    t.cancel()
                await ws.send_json({"type": "cancelled", "task_id": tid})
                continue
            if kind != "run":
                await ws.send_json({"type": "error", "message": f"tipe tidak dikenal: {kind}"})
                continue
            cmd = str(data.get("cmd") or "")
            env = str(data.get("env") or "local")
            host = str(data.get("host") or "")
            timeout = float(data.get("timeout") or 30.0)
            s = get_session(session_id)

            async def on_line(text: str, is_err: bool, _task_id: list | None = None) -> None:
                await emit({"type": "stderr" if is_err else "stdout", "text": text})

            task = taskstore.create("terminal", f"{env}: {cmd[:80]}",
                                    {"cmd": cmd, "env": env, "host": host},
                                    session_id=session_id)
            tid = task["id"]
            await emit({"type": "started", "task_id": tid, "env": env, "host": host})

            async def run_one(_cmd=cmd, _env=env, _host=host, _timeout=timeout,
                              _tid=tid, _on_line=on_line, _s=s) -> None:
                r = await terminal.run(_env, _cmd, session_id=session_id, host=_host,
                                       workdir=_s.workdir, timeout=_timeout,
                                       on_line=_on_line, task_id=_tid)
                await emit({"type": "done", "task_id": _tid, "ok": r.get("ok"),
                            "exit": r.get("exit"), "elapsed": r.get("elapsed"),
                            "error": r.get("error") or "",
                            "cancelled": r.get("cancelled", False)})

            t = asyncio.create_task(run_one())
            current[tid] = t
    except WebSocketDisconnect:
        for t in current.values():
            if not t.done():
                t.cancel()
        return
    except Exception as e:  # noqa: BLE001
        try:
            await ws.send_json({"type": "error", "message": f"{type(e).__name__}: {e}"})
        except Exception:
            pass


# ====================================================================== Link info (v7.5.0)

class LinkIn(BaseModel):
    url: str
    excerpt: int = 1200


@app.post("/api/link", dependencies=[Depends(auth)])
def link_info(body: LinkIn) -> dict:
    """Baca satu tautan: judul, deskripsi, situs, ukuran, waktu baca, cuplikan."""
    try:
        return links.link_info(body.url, excerpt=body.excerpt)
    except ValueError as e:
        raise HTTPException(status_code=400, detail=str(e))
    except Exception as e:  # noqa: BLE001
        raise HTTPException(status_code=502, detail=f"{type(e).__name__}: {e}")


# ====================================================================== Konektor (v7.7.0)

@app.get("/api/connectors", dependencies=[Depends(auth)])
def connectors_catalog() -> dict:
    """Katalog konektor siap pasang (ala Claude Connectors)."""
    installed = {x.get("name") for x in mcphub.list_servers()}
    rows = []
    for c in connectors.list_catalog():
        row = dict(c)
        row["installed"] = c["id"] in installed
        if c.get("oauth"):
            st = oauth.status(c["id"])
            row["oauth_connected"] = st.get("connected", False)
        rows.append(row)
    return {"connectors": rows, "count": len(rows)}


class ConnectorIn(BaseModel):
    id: str
    name: str = ""


@app.post("/api/connectors/install", dependencies=[Depends(auth)])
async def connector_install(body: ConnectorIn) -> dict:
    try:
        srv = connectors.to_server(body.id, body.name)
        # env dengan ${VAULT:...} diisi dari vault (features2.vault_render)
        env = {k: features2.vault_render(v) for k, v in (srv.get("env") or {}).items()}
        srv["env"] = env
        entry = mcphub.add_server(srv)
    except ValueError as e:
        raise HTTPException(status_code=400, detail=str(e))
    return {"ok": True, "server": {k: v for k, v in entry.items() if k != "env"},
            "note": (connectors.get(body.id) or {}).get("requires", "")}


@app.delete("/api/connectors/{cid}", dependencies=[Depends(auth)])
async def connector_uninstall(cid: str) -> dict:
    ok = mcphub.remove_server(cid)
    await mcphub.REGISTRY.close_all()
    return {"ok": ok}


# ====================================================================== OAuth konektor (v7.8.0)

class OAuthStartIn(BaseModel):
    provider: str = "canva"
    redirect_base: str = ""     # mis. "http://127.0.0.1:8787" atau URL publik server


@app.post("/api/oauth/start", dependencies=[Depends(auth)])
def oauth_start(body: OAuthStartIn) -> dict:
    base = (body.redirect_base or "").strip().rstrip("/")
    if not base:
        base = f"http://127.0.0.1:8787"
    redirect = f"{base}/api/oauth/callback"
    try:
        return oauth.start(body.provider, redirect)
    except ValueError as e:
        raise HTTPException(status_code=400, detail=str(e))
    except Exception as e:  # noqa: BLE001
        raise HTTPException(status_code=502, detail=f"{type(e).__name__}: {e}")


@app.get("/api/oauth/callback")
def oauth_callback(code: str = Query(default=""), state: str = Query(default=""),
                    error: str = Query(default="")) -> JSONResponse:
    """Callback dari browser (tanpa token: dilindungi state + PKCE)."""
    if error:
        return JSONResponse(status_code=400, content={"ok": False, "error": error})
    provider = "canva"
    try:
        # cari provider dari state yang cocok
        data = oauth._load()
        for pid, ent in data.items():
            if (ent.get("pending") or {}).get("state") == state:
                provider = pid
                break
        r = oauth.complete(provider, code, state)
        html = ("<html><body style='background:#121214;color:#E4E4E6;font-family:sans-serif'>"
                "<h2>Myosa: konektor terhubung ✅</h2>"
                f"<p>Provider <b>{provider}</b> berhasil dihubungkan. Tutup tab ini dan kembali ke aplikasi.</p>"
                "</body></html>")
        return JSONResponse(content=r, media_type="application/json") if False else \
            JSONResponse(status_code=200, content={"ok": True, "provider": provider,
                                                    "message": "Konektor terhubung. Tutup tab ini."})
    except Exception as e:  # noqa: BLE001
        return JSONResponse(status_code=400, content={"ok": False, "error": str(e)})


class OAuthCompleteIn(BaseModel):
    provider: str = "canva"
    code: str
    state: str


@app.post("/api/oauth/complete", dependencies=[Depends(auth)])
def oauth_complete(body: OAuthCompleteIn) -> dict:
    """Aplikasi menerima ?code=&state= di listener loopback lalu kirim ke sini."""
    try:
        return oauth.complete(body.provider, body.code, body.state)
    except ValueError as e:
        raise HTTPException(status_code=400, detail=str(e))
    except Exception as e:  # noqa: BLE001
        raise HTTPException(status_code=502, detail=f"{type(e).__name__}: {e}")


@app.get("/api/oauth/status", dependencies=[Depends(auth)])
def oauth_status(provider: str = Query(default="canva")) -> dict:
    return oauth.status(provider)


@app.post("/api/oauth/logout", dependencies=[Depends(auth)])
def oauth_logout(provider: str = Query(default="canva")) -> dict:
    return {"ok": oauth.logout(provider)}


# ====================================================================== v3.1.0
# cache (HP + server), insight, template prompt, pencarian global, snapshot,
# browser web sungguhan.

class CacheCleanIn(BaseModel):
    which: str = "all"          # all | cache | external_cache | attachments | ...
    source: str = "phone"       # phone | server | both


@app.get("/api/cache", dependencies=[Depends(auth)])
async def cache_stats(source: str = Query(default="phone")) -> dict:
    """cache_stats NYATA: ukuran cache aplikasi di HP (via bridge) + server."""
    srv = v820.server_cache_stats()
    out: dict = {"ok": True, "server": srv, "history": v820.cache_history(10),
                 "requested": source}
    if source in ("phone", "both"):
        ph = await v820.cache_stats_phone(BRIDGE)
        out["phone"] = ph
        out["ok"] = bool(ph.get("ok")) or srv.get("ok", False)
        if not ph.get("ok"):
            out["phone_error"] = ph.get("error")
    else:
        out["phone"] = {"ok": False, "skipped": True,
                        "error": "source=server: cache HP tidak diminta"}
    return out


@app.post("/api/cache/clean", dependencies=[Depends(auth)])
async def cache_clean(body: CacheCleanIn) -> dict:
    """cache_clean NYATA: bersihkan cache HP (bagian dipilih) dan/atau server."""
    res: dict = {"ok": True, "which": body.which, "source": body.source}
    if body.source in ("phone", "both"):
        ph = await v820.cache_clean_phone(BRIDGE, body.which)
        res["phone"] = ph
        res["ok"] = res["ok"] and bool(ph.get("ok"))
        if not ph.get("ok"):
            res["phone_error"] = ph.get("error")
    if body.source in ("server", "both"):
        if body.which in ("all", "export", "backups"):
            srv = v820.cache_clean_server(body.which)
        else:
            srv = {"ok": True, "freed_bytes": 0, "freed_files": 0,
                   "skipped": True, "result": "bagian ini hanya ada di HP"}
        res["server"] = srv
    res["history"] = v820.cache_history(10)
    return res


@app.get("/api/insight", dependencies=[Depends(auth)])
def insight() -> dict:
    """Ringkasan nyata: usage.json, sesi, lampiran, tugas, penyimpanan."""
    return v820.insight()


class TemplateIn(BaseModel):
    id: str | None = None
    name: str
    prompt: str
    category: str = "umum"


class TemplateRenderIn(BaseModel):
    values: dict = Field(default_factory=dict)


@app.get("/api/templates", dependencies=[Depends(auth)])
def templates_list() -> dict:
    rows = v820.load_templates()
    return {"ok": True, "count": len(rows), "templates": rows}


@app.post("/api/templates", dependencies=[Depends(auth)])
def templates_save(body: TemplateIn) -> dict:
    r = v820.save_template(body.model_dump())
    if not r.get("ok"):
        raise HTTPException(status_code=400, detail=r.get("error"))
    return r


@app.delete("/api/templates/{tid}", dependencies=[Depends(auth)])
def templates_delete(tid: str) -> dict:
    r = v820.delete_template(tid)
    if not r.get("ok"):
        raise HTTPException(status_code=404, detail=r.get("error"))
    return r


@app.post("/api/templates/{tid}/render", dependencies=[Depends(auth)])
def templates_render(tid: str, body: TemplateRenderIn) -> dict:
    r = v820.render_template(tid, body.values)
    if not r.get("ok"):
        raise HTTPException(status_code=404, detail=r.get("error"))
    return r


@app.get("/api/search-all", dependencies=[Depends(auth)])
def search_all(q: str = Query(..., min_length=1),
               limit: int = Query(default=20, ge=1, le=50)) -> dict:
    """Cari di sesi, catatan, lampiran, dan file kerja nyata."""
    r = v820.search_all(q, limit)
    if not r.get("ok"):
        raise HTTPException(status_code=400, detail=r.get("error"))
    return r


class SnapshotIn(BaseModel):
    note: str = ""
    include_secrets: bool = False
    name: str = ""


@app.get("/api/snapshot", dependencies=[Depends(auth)])
def snapshot_list() -> dict:
    return v820.snapshot_list()


@app.post("/api/snapshot", dependencies=[Depends(auth)])
def snapshot_create(body: SnapshotIn) -> dict:
    return v820.snapshot_create(note=body.note, include_secrets=body.include_secrets)


@app.post("/api/snapshot/restore", dependencies=[Depends(auth)])
def snapshot_restore(body: SnapshotIn) -> dict:
    r = v820.snapshot_restore(body.name)
    if not r.get("ok"):
        raise HTTPException(status_code=404, detail=r.get("error"))
    return r


@app.delete("/api/snapshot/{name}", dependencies=[Depends(auth)])
def snapshot_delete(name: str) -> dict:
    r = v820.snapshot_delete(name)
    if not r.get("ok"):
        raise HTTPException(status_code=404, detail=r.get("error"))
    return r


class WebBrowseIn(BaseModel):
    query: str = ""
    url: str = ""
    n: int = 5
    fetch_top: int = 2
    engine: str = ""


@app.post("/api/webbrowse", dependencies=[Depends(auth)])
def webbrowse(body: WebBrowseIn) -> dict:
    """Browser web sungguhan (Chromium/Playwright): cari atau buka satu URL."""
    import browser as webbrowser
    try:
        if body.url.strip():
            r = webbrowser.open_page(body.url.strip())
            r["mode"] = "page"
            return r
        d = webbrowser.search(body.query, n=body.n, fetch_top=body.fetch_top,
                              engine=body.engine)
        d["mode"] = "search"
        return d
    except ValueError as e:
        raise HTTPException(status_code=400, detail=str(e))
    except Exception as e:  # noqa: BLE001
        raise HTTPException(status_code=502, detail=f"{type(e).__name__}: {e}")


@app.get("/api/webbrowse/status", dependencies=[Depends(auth)])
def webbrowse_status() -> dict:
    import browser as webbrowser
    return webbrowser.stats()


# ====================================================================== v3.2.0
# Deep Research, Perpustakaan Pengetahuan (BM25), Bandingkan Model.

class ResearchIn(BaseModel):
    query: str
    use_model: bool = False


class KnowledgeIn(BaseModel):
    title: str = ""
    text: str = ""
    path: str = ""
    session_id: str = ""


class CompareIn(BaseModel):
    prompt: str
    models: list[str] = Field(default_factory=list)
    system: str = ""
    max_tokens: int = 700


@app.post("/api/research", dependencies=[Depends(auth)])
async def research_start(body: ResearchIn) -> dict:
    """Mulai riset mendalam (latar belakang). Pantau lewat GET /api/research/{id}."""
    r = riset.research_start(body.query, use_model=body.use_model)
    if not r.get("ok"):
        raise HTTPException(status_code=400, detail=r.get("error"))
    return r


@app.get("/api/research", dependencies=[Depends(auth)])
def research_list(limit: int = Query(default=20, ge=1, le=100)) -> dict:
    rows = riset.research_list(limit)
    return {"ok": True, "count": len(rows), "items": rows}


@app.get("/api/research/{rid}", dependencies=[Depends(auth)])
def research_get(rid: str) -> dict:
    d = riset.research_get(rid)
    if not d:
        raise HTTPException(status_code=404, detail="riset tidak ada")
    return {"ok": True, **d}


@app.get("/api/knowledge", dependencies=[Depends(auth)])
def knowledge_list() -> dict:
    rows = riset.knowledge_list()
    return {"ok": True, "count": len(rows), "docs": rows}


@app.post("/api/knowledge", dependencies=[Depends(auth)])
def knowledge_add(body: KnowledgeIn) -> dict:
    if body.path.strip():
        r = riset.knowledge_add_file(body.path.strip(), body.title.strip())
    elif body.session_id.strip():
        r = riset.knowledge_add_session(body.session_id.strip())
    else:
        r = riset.knowledge_add(body.title, body.text)
    if not r.get("ok"):
        raise HTTPException(status_code=400, detail=r.get("error"))
    return r


@app.delete("/api/knowledge/{kid}", dependencies=[Depends(auth)])
def knowledge_delete(kid: str) -> dict:
    r = riset.knowledge_delete(kid)
    if not r.get("ok"):
        raise HTTPException(status_code=404, detail=r.get("error"))
    return r


@app.get("/api/knowledge/search", dependencies=[Depends(auth)])
def knowledge_search(q: str = Query(..., min_length=1),
                     limit: int = Query(default=5, ge=1, le=20)) -> dict:
    r = riset.knowledge_search(q, limit)
    if not r.get("ok"):
        raise HTTPException(status_code=400, detail=r.get("error"))
    return r


@app.post("/api/compare", dependencies=[Depends(auth)])
async def compare_models(body: CompareIn) -> dict:
    """Kirim satu prompt ke 2-4 model paralel; tampilkan jawaban & waktu nyata."""
    r = await riset.compare_models(body.prompt, body.models, body.system, body.max_tokens)
    if not r.get("ok"):
        raise HTTPException(status_code=400, detail=r.get("error"))
    return r


@app.exception_handler(HTTPException)
async def http_err(request, exc: HTTPException):
    return JSONResponse(status_code=exc.status_code, content={"error": exc.detail})
