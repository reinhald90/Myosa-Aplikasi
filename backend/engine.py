"""
engine.py - inti Myosa Agent untuk backend GUI.

Kenapa dipisah dari myosa.py (versi terminal):
    * myosa.py 500 KB dan bergantung pada rich/console.
    * Backend harus ringan, bisa dipindah antar VPS tanpa membawa dependensi UI.
    * Tool tetap sama semantiknya (bash, ls, read, write, edit, grep, mkdir, cd).

Aturan izin (permission):
    * Tool baca-saja (ls, read_file, grep) boleh otomatis.
    * Tool yang mengubah/berbahaya (bash, write_file, edit_file, mkdir, cd)
      WAJIB disetujui user lewat klien. Kalau tidak ada persetujuan, dibatalkan.
"""
from __future__ import annotations

import asyncio
import difflib
import json
import os
import re
import shlex
import subprocess
import time
import uuid
from dataclasses import dataclass, field
from typing import Any, Awaitable, Callable

# ---------------------------------------------------------------- konfigurasi

CFG_DIR = os.path.expanduser("~/.myosa-app")
STATE_DIR = os.path.join(CFG_DIR, "state")
os.makedirs(STATE_DIR, exist_ok=True)

DEFAULT_WORKDIR = os.path.expanduser("~")
MAX_STEPS = 25
CMD_TIMEOUT = 120
MAX_OUTPUT = 24000

READ_ONLY_TOOLS = {"ls", "read_file", "grep"}


def cut(text: str, limit: int = MAX_OUTPUT) -> str:
    if len(text) <= limit:
        return text
    half = limit // 2
    return text[:half] + "\n...[dipotong]...\n" + text[-half:]


# ------------------------------------------------------------------- skema tool

def _schema(name: str, desc: str, props: dict, required: list[str]) -> dict:
    return {
        "type": "function",
        "function": {
            "name": name,
            "description": desc,
            "parameters": {
                "type": "object",
                "properties": {
                    k: {"type": v[0], "description": v[1]} for k, v in props.items()
                },
                "required": required,
            },
        },
    }


TOOLS = [
    _schema("bash", "Jalankan perintah shell non-interaktif di folder kerja",
            {"cmd": ("string", "perintah shell")}, ["cmd"]),
    _schema("ls", "Lihat isi folder", {"path": ("string", "path folder, default .")}, []),
    _schema("mkdir", "Buat folder (termasuk parent)", {"path": ("string", "path folder")}, ["path"]),
    _schema("read_file", "Baca file dengan nomor baris",
            {"path": ("string", "path file"),
             "start": ("integer", "baris awal (opsional)"),
             "end": ("integer", "baris akhir (opsional)")}, ["path"]),
    _schema("write_file", "Buat file baru atau tulis ulang file",
            {"path": ("string", "path file"), "content": ("string", "isi file")},
            ["path", "content"]),
    _schema("edit_file", "Ganti satu potongan teks unik di dalam file",
            {"path": ("string", "path file"), "old": ("string", "teks lama persis"),
             "new": ("string", "teks pengganti")}, ["path", "old", "new"]),
    _schema("grep", "Cari teks di file secara rekursif",
            {"pattern": ("string", "pola teks"), "path": ("string", "folder atau file")},
            ["pattern"]),
    _schema("cd", "Pindah folder kerja (menetap di sesi ini)",
            {"path": ("string", "path folder")}, ["path"]),
    _schema("phone",
            "Kendalikan HP Android user lewat AccessibilityService. "
            "Aksi: dump (lihat pohon UI + koordinat), tap(x,y), long_press(x,y), "
            "swipe(x1,y1,x2,y2,duration_ms), scroll(direction=up|down|left|right), "
            "input_text(text, ke fokus saat ini), key(back|home|recents|notifications), "
            "open_app(package), notifications (baca notifikasi terakhir, text opsional = filter), find(text) "
            "(cari elemen berdasarkan teks dan kembalikan koordinat tengahnya). "
            "SELALU dump dulu sebelum tap supaya koordinat benar.",
            {"action": ("string", "nama aksi"),
             "x": ("integer", "koordinat x"),
             "y": ("integer", "koordinat y"),
             "x1": ("integer", "x awal"),
             "y1": ("integer", "y awal"),
             "x2": ("integer", "x akhir"),
             "y2": ("integer", "y akhir"),
             "text": ("string", "teks untuk input_text / find"),
             "direction": ("string", "up|down|left|right"),
             "key": ("string", "back|home|recents|notifications"),
             "package": ("string", "nama paket aplikasi"),
             "duration_ms": ("integer", "durasi swipe, default 300")},
            ["action"]),
]


# --------------------------------------------------------------------- tool impl

@dataclass
class Session:
    """Satu sesi chat: riwayat pesan + folder kerja aktif."""
    id: str
    workdir: str = DEFAULT_WORKDIR
    messages: list[dict] = field(default_factory=list)
    auto_approve: dict = field(default_factory=dict)  # nama tool -> bool

    def path(self, p: str) -> str:
        p = os.path.expanduser(p or ".")
        return p if os.path.isabs(p) else os.path.join(self.workdir, p)


def _t_ls(s: Session, a: dict) -> str:
    path = s.path(a.get("path") or ".")
    if not os.path.isdir(path):
        return f"ERROR: bukan folder: {path}"
    rows = []
    for name in sorted(os.listdir(path))[:400]:
        full = os.path.join(path, name)
        if os.path.isdir(full):
            rows.append(f"{name}/")
        else:
            try:
                size = os.path.getsize(full)
            except OSError:
                size = 0
            rows.append(f"{name}  ({size} B)")
    return "\n".join(rows) or "(folder kosong)"


def _t_read(s: Session, a: dict) -> str:
    path = s.path(a.get("path"))
    if not os.path.isfile(path):
        return f"ERROR: file tidak ada: {path}"
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as f:
            lines = f.readlines()
    except OSError as e:
        return f"ERROR: {e}"
    start = int(a.get("start") or 1)
    end = int(a.get("end") or len(lines))
    start = max(1, start)
    end = min(len(lines), max(start, end))
    body = "".join(f"{i:>6}|{lines[i-1]}" for i in range(start, end + 1))
    return cut(f"{path}  (baris {start}-{end} dari {len(lines)})\n{body}")


def _t_write(s: Session, a: dict) -> str:
    path = s.path(a.get("path"))
    content = a.get("content") or ""
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(content)
    return f"OK: {len(content)} karakter ditulis ke {path}"


def _t_edit(s: Session, a: dict) -> str:
    path = s.path(a.get("path"))
    old, new = a.get("old") or "", a.get("new") or ""
    if not os.path.isfile(path):
        return f"ERROR: file tidak ada: {path}"
    with open(path, "r", encoding="utf-8", errors="replace") as f:
        src = f.read()
    n = src.count(old)
    if n == 0:
        diff = difflib.unified_diff(src.splitlines(), old.splitlines(), "file", "diminta", lineterm="", n=1)
        return "ERROR: teks lama tidak ditemukan. Cuplikan beda:\n" + cut("\n".join(list(diff)[:40]))
    if n > 1:
        return f"ERROR: teks lama muncul {n} kali, harus unik. Perpanjang konteksnya."
    with open(path, "w", encoding="utf-8") as f:
        f.write(src.replace(old, new, 1))
    return f"OK: 1 penggantian di {path}"


def _t_grep(s: Session, a: dict) -> str:
    pattern = a.get("pattern") or ""
    root = s.path(a.get("path") or ".")
    if not pattern:
        return "ERROR: pola kosong"
    try:
        rx = re.compile(pattern)
    except re.error as e:
        return f"ERROR: regex tidak valid: {e}"
    hits: list[str] = []
    if os.path.isfile(root):
        files = [root]
    else:
        files = []
        for base, dirs, names in os.walk(root):
            dirs[:] = [d for d in dirs if d not in (".git", "__pycache__", "node_modules", ".venv")]
            for n in names:
                files.append(os.path.join(base, n))
            if len(files) > 4000:
                break
    for fp in files:
        try:
            if os.path.getsize(fp) > 2_000_000:
                continue
            with open(fp, "r", encoding="utf-8", errors="ignore") as f:
                for i, line in enumerate(f, 1):
                    if rx.search(line):
                        hits.append(f"{fp}:{i}: {line.rstrip()[:240]}")
                        if len(hits) >= 200:
                            break
        except OSError:
            continue
        if len(hits) >= 200:
            break
    return cut("\n".join(hits) or "(tidak ada hasil)")


def _is_safe(cmd: str) -> bool:
    if re.search(r"[;&|`$()<>]", cmd) or "-delete" in cmd or "-exec" in cmd:
        return False
    try:
        return shlex.split(cmd)[0] in {"ls", "cat", "pwd", "df", "free", "uptime", "whoami",
                                       "uname", "date", "ps", "du", "head", "tail", "wc"}
    except Exception:
        return False


def _t_bash(s: Session, a: dict) -> str:
    cmd = a.get("cmd") or ""
    if not cmd.strip():
        return "ERROR: perintah kosong"
    try:
        p = subprocess.run(cmd, shell=True, cwd=s.workdir, capture_output=True,
                           text=True, timeout=CMD_TIMEOUT)
        out = (p.stdout or "") + (("\n[stderr]\n" + p.stderr) if p.stderr else "")
        return cut(f"exit={p.returncode}\n{out}".strip() or f"exit={p.returncode}")
    except subprocess.TimeoutExpired:
        return f"ERROR: perintah melewati batas {CMD_TIMEOUT}s"
    except Exception as e:
        return f"ERROR: {type(e).__name__}: {e}"


def _t_mkdir(s: Session, a: dict) -> str:
    path = s.path(a.get("path"))
    os.makedirs(path, exist_ok=True)
    return f"OK: folder siap: {path}"


def _t_cd(s: Session, a: dict) -> str:
    path = s.path(a.get("path"))
    if not os.path.isdir(path):
        return f"ERROR: folder tidak ada: {path}"
    s.workdir = os.path.abspath(path)
    return f"OK: folder kerja sekarang {s.workdir}"


DISPATCH: dict[str, Callable[[Session, dict], str]] = {
    "bash": _t_bash,
    "ls": _t_ls,
    "mkdir": _t_mkdir,
    "read_file": _t_read,
    "write_file": _t_write,
    "edit_file": _t_edit,
    "grep": _t_grep,
    "cd": _t_cd,
}


def run_tool(session: Session, name: str, raw_args: str) -> str:
    try:
        args = json.loads(raw_args or "{}")
        if not isinstance(args, dict):
            raise ValueError("argumen harus objek JSON")
    except Exception as e:
        return f"ERROR: argumen bukan JSON valid ({e}). Kirim ulang."
    fn = DISPATCH.get(name)
    if not fn:
        return f"ERROR: tool '{name}' tidak ada"
    try:
        return str(fn(session, args))
    except KeyError as e:
        return f"ERROR: argumen wajib hilang: {e}"
    except Exception as e:
        return f"ERROR: {type(e).__name__}: {e}"


def risk_of(name: str, args: dict) -> str:
    """Perkiraan risiko untuk ditampilkan di kartu izin pada aplikasi."""
    if name in READ_ONLY_TOOLS:
        return "low"
    if name == "phone":
        # dump/find/notifications hanya membaca layar; sisanya mengubah keadaan HP.
        return "low" if str(args.get("action")) in ("dump", "find", "notifications") else "high"
    if name == "bash":
        cmd = str(args.get("cmd") or "")
        if re.search(r"\b(rm|dd|mkfs|shutdown|reboot|systemctl|apt|userdel|chmod|chown)\b", cmd):
            return "high"
        if _is_safe(cmd):
            return "low"
        return "medium"
    if name in ("write_file", "edit_file"):
        return "high" if str(args.get("path", "")).startswith("/etc") else "medium"
    return "medium"


SYSTEM_PROMPT = """Kamu adalah MYOSA AGENT, coding agent yang bekerja di server lewat aplikasi Android.

Aturan:
- Kamu punya tool untuk membaca/mengubah file dan menjalankan perintah shell.
- Setiap tool yang mengubah sistem akan ditampilkan ke user sebagai permintaan izin.
  Jika user menolak, jangan ulangi; ganti pendekatan.
- Jelaskan singkat apa yang kamu lakukan sebelum memanggil tool.
- Jawab dengan bahasa user. Ringkas, jelas, tanpa basa-basi berlebihan.
- Jangan mengarang hasil. Kalau belum dijalankan, katakan belum.
- Jangan pernah menampilkan API key atau isi file rahasia.
"""


# ------------------------------------------------------------- persetujuan tool

class Approvals:
    """Jembatan permintaan izin dari engine ke klien lewat WebSocket."""

    def __init__(self) -> None:
        self.pending: dict[str, asyncio.Future] = {}

    async def ask(self, session: Session, name: str, args: dict, emit: Callable[[dict], Awaitable[None]]) -> bool:
        risk = risk_of(name, args)
        if name in READ_ONLY_TOOLS or risk == "low" and name != "bash":
            return True
        if session.auto_approve.get(name):
            return True

        approval_id = uuid.uuid4().hex[:12]
        fut: asyncio.Future = asyncio.get_running_loop().create_future()
        self.pending[approval_id] = fut
        await emit({
            "type": "approval_request",
            "approval_id": approval_id,
            "tool": name,
            "args": args,
            "risk": risk,
        })
        try:
            result = await asyncio.wait_for(fut, timeout=600)
        except asyncio.TimeoutError:
            result = {"allow": False, "always": False}
        finally:
            self.pending.pop(approval_id, None)

        if isinstance(result, dict):
            if result.get("always") and result.get("allow"):
                session.auto_approve[name] = True
            return bool(result.get("allow"))
        return False

    def resolve(self, approval_id: str, allow: bool, always: bool = False) -> bool:
        fut = self.pending.get(approval_id)
        if fut and not fut.done():
            fut.set_result({"allow": allow, "always": always})
            return True
        return False


# ------------------------------------------------------------------ agent loop

async def run_turn(client, model: str, session: Session,
                   emit: Callable[[dict], Awaitable[None]],
                   approvals: Approvals) -> None:
    """Satu giliran user: streaming, eksekusi tool, ulang sampai selesai."""
    t0 = time.time()
    step = 0
    for step in range(1, MAX_STEPS + 1):
        text = ""
        think = ""
        calls: dict[int, dict] = {}

        try:
            stream = await client.chat.completions.create(
                model=model,
                messages=[{"role": "system", "content": SYSTEM_PROMPT}] + session.messages,
                tools=TOOLS,
                stream=True,
            )
        except Exception as e:
            await emit({"type": "error", "message": f"{type(e).__name__}: {e}"})
            return

        try:
            async for ch in stream:
                if not ch.choices:
                    continue
                d = ch.choices[0].delta
                if d is None:
                    continue
                r = getattr(d, "reasoning_content", None)
                if r:
                    think += r
                    await emit({"type": "thinking", "text": r})
                if d.content:
                    text += d.content
                    await emit({"type": "delta", "text": d.content})
                for tc in (d.tool_calls or []):
                    cur = calls.setdefault(tc.index, {"id": "", "name": "", "args": ""})
                    if tc.id:
                        cur["id"] = tc.id
                    if tc.function:
                        cur["name"] = tc.function.name or cur["name"]
                        cur["args"] += tc.function.arguments or ""
        except Exception as e:
            await emit({"type": "error", "message": f"streaming gagal: {type(e).__name__}: {e}"})
            return

        assistant: dict[str, Any] = {"role": "assistant", "content": text or ""}
        if calls:
            assistant["tool_calls"] = [
                {"id": c["id"] or f"call_{i}", "type": "function",
                 "function": {"name": c["name"], "arguments": c["args"] or "{}"}}
                for i, c in calls.items()
            ]
        session.messages.append(assistant)

        if not calls:
            await emit({"type": "done", "steps": step, "elapsed": round(time.time() - t0, 1),
                        "model": model, "workdir": session.workdir})
            return

        for i, c in calls.items():
            call_id = c["id"] or f"call_{i}"
            name = c["name"]
            try:
                args = json.loads(c["args"] or "{}")
            except Exception:
                args = {}
            await emit({"type": "tool_call", "id": call_id, "name": name, "args": args,
                        "risk": risk_of(name, args)})

            allowed = await approvals.ask(session, name, args, emit)
            if not allowed:
                out = "DITOLAK user: tool tidak dijalankan. Jangan ulangi tanpa pendekatan lain."
            elif name == "phone":
                from device import BRIDGE
                out = await BRIDGE.run(str(args.get("action") or ""), args)
            else:
                out = run_tool(session, name, c["args"])
            await emit({"type": "tool_result", "id": call_id, "name": name,
                        "output": cut(out, 4000), "ok": not out.startswith(("ERROR", "DITOLAK"))})
            session.messages.append({"role": "tool", "tool_call_id": call_id, "content": cut(out)})

            if name == "cd" and out.startswith("OK"):
                await emit({"type": "workdir", "path": session.workdir})

    await emit({"type": "done", "steps": MAX_STEPS, "elapsed": round(time.time() - t0, 1),
                "model": model, "workdir": session.workdir,
                "notice": "Batas langkah tercapai."})
