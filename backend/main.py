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
import secrets
import socket
import subprocess
import time
import uuid
from pathlib import Path

import httpx
from fastapi import (Depends, FastAPI, File, Header, HTTPException, Query,
                     UploadFile, WebSocket, WebSocketDisconnect)
from fastapi.responses import FileResponse, JSONResponse
from openai import AsyncOpenAI
from pydantic import BaseModel, Field

import engine
from device import BRIDGE

APP_NAME = "Myosa App Backend"
VERSION = "1.0.0"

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


def make_client() -> AsyncOpenAI:
    prov = CFG.get("provider", {})
    key = (prov.get("api_key") or "").strip()
    if not key:
        raise HTTPException(status_code=400, detail="API key provider belum diisi di aplikasi")
    return AsyncOpenAI(api_key=key, base_url=(prov.get("base_url") or "https://api.openai.com/v1").rstrip("/"))


# ------------------------------------------------------------------ skema input

class ProviderIn(BaseModel):
    name: str | None = None
    base_url: str | None = None
    api_key: str | None = None
    model: str | None = None


class ChatIn(BaseModel):
    session_id: str = "default"
    message: str
    model: str | None = None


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


app = FastAPI(title=APP_NAME, version=VERSION)


# --------------------------------------------------------------------- endpoint

@app.get("/health")
def health() -> dict:
    return {
        "ok": True,
        "app": APP_NAME,
        "version": VERSION,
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
        "engine_version": 1,
        "device": BRIDGE.status(),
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
    """Ambil daftar model langsung dari provider yang dikonfigurasi."""
    try:
        client = make_client()
    except HTTPException as e:
        raise e
    try:
        import asyncio
        models = asyncio.run(_fetch_models(client))
    except Exception as e:
        raise HTTPException(status_code=502, detail=f"gagal mengambil model: {type(e).__name__}: {e}")
    return {"count": len(models), "models": models,
            "selected": CFG.get("provider", {}).get("model", "")}


async def _fetch_models(client: AsyncOpenAI) -> list[dict]:
    resp = await client.models.list()
    out = [{"id": m.id} for m in resp.data if "embedding" not in m.id.lower()]
    out.sort(key=lambda m: m["id"])
    return out


@app.post("/api/models", dependencies=[Depends(auth)])
async def refresh_models() -> dict:
    client = make_client()
    try:
        models = await _fetch_models(client)
    except Exception as e:
        raise HTTPException(status_code=502, detail=f"gagal mengambil model: {type(e).__name__}: {e}")
    return {"count": len(models), "models": models}


# ---- sesi ----

@app.get("/api/sessions", dependencies=[Depends(auth)])
def sessions() -> dict:
    return {"sessions": [
        {"id": s.id, "workdir": s.workdir, "messages": len(s.messages)}
        for s in SESSIONS.values()
    ]}


@app.post("/api/sessions", dependencies=[Depends(auth)])
def new_session() -> dict:
    sid = uuid.uuid4().hex[:12]
    s = get_session(sid)
    return {"id": s.id, "workdir": s.workdir}


@app.delete("/api/sessions/{sid}", dependencies=[Depends(auth)])
def del_session(sid: str) -> dict:
    SESSIONS.pop(sid, None)
    return {"ok": True}


# ---- chat (non-stream, cadangan) ----

@app.post("/api/chat", dependencies=[Depends(auth)])
async def chat(body: ChatIn) -> dict:
    s = get_session(body.session_id)
    model = body.model or CFG.get("provider", {}).get("model")
    if not model:
        raise HTTPException(status_code=400, detail="model belum dipilih")
    client = make_client()
    s.messages.append({"role": "user", "content": body.message})
    events: list[dict] = []

    async def emit(ev: dict) -> None:
        events.append(ev)

    await engine.run_turn(client, model, s, emit, APPROVALS)
    return {"events": events}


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
    await ws.send_json({"type": "ready", "session_id": s.id, "workdir": s.workdir})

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
            if not text:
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

            s.messages.append({"role": "user", "content": text})
            await ws.send_json({"type": "user_ack"})

            # Jalankan agent di task terpisah supaya loop ini tetap bisa menerima
            # pesan "approve" saat agent sedang menunggu izin tool.
            if agent_task and not agent_task.done():
                await ws.send_json({"type": "error", "message": "Masih ada tugas berjalan. Tunggu atau tekan Stop."})
                continue
            agent_task = asyncio.create_task(
                engine.run_turn(client, model, s, emit, APPROVALS)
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
    return BRIDGE.status()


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
    await BRIDGE.attach(ws)
    try:
        await ws.send_json({"type": "hello", "server": APP_NAME, "version": VERSION})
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


@app.exception_handler(HTTPException)
async def http_err(request, exc: HTTPException):
    return JSONResponse(status_code=exc.status_code, content={"error": exc.detail})
