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
import shutil
import subprocess
import time
import uuid
from dataclasses import dataclass, field
from typing import Any, Awaitable, Callable

import features

# ---------------------------------------------------------------- konfigurasi

CFG_DIR = os.path.expanduser("~/.myosa-app")
STATE_DIR = os.path.join(CFG_DIR, "state")
os.makedirs(STATE_DIR, exist_ok=True)

DEFAULT_WORKDIR = os.path.expanduser("~")
# 0 = TANPA BATAS langkah (permintaan user). Set env MYOSA_MAX_STEPS saat start
# service kalau suatu saat mau membatasi lagi tanpa mengubah kode.
MAX_STEPS = int(os.environ.get("MYOSA_MAX_STEPS", "0") or 0)
# Pengaman wall-clock opsional; 0 = tanpa batas waktu.
MAX_TURN_MINUTES = float(os.environ.get("MYOSA_MAX_TURN_MINUTES", "0") or 0)
CMD_TIMEOUT = 120
MAX_OUTPUT = 24000

READ_ONLY_TOOLS = {"ls", "read_file", "grep"}

# Preset Termux yang hanya membaca (tidak mengubah HP) -> risiko rendah.
TERMUX_READ_PRESETS = {
    "device_info", "battery", "storage", "network", "sensors", "sensor", "audio_info",
}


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


def _v3_tools() -> list[dict]:
    """Tool V3 dari tabel kanonik tools_v3 (device.*, apps.*, automation.*, media.*)."""
    import tools_v3
    out = []
    for name, spec in tools_v3.TOOLS_V3.items():
        props = {k: (v, f"argumen {k}") for k, v in (spec.get("args") or {}).items()}
        out.append(_schema(name, spec.get("desc", ""), props, []))
    return out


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
            "Kendalikan HP Android user. Dua kanal:\n"
            "1) Aksesibilitas (kendali layar): dump (pohon UI + koordinat), tap(x,y), "
            "long_press(x,y), swipe(x1,y1,x2,y2,duration_ms), scroll(direction), "
            "input_text(text), key(back|home|recents|notifications), open_app(package), "
            "notifications(filter), find(text). SELALU dump dulu sebelum tap.\n"
            "2) Native Android (utama, tanpa Termux/root): action='native:<op>'. "
            "Info: info, battery, storage, network, permissions, sensors, sensor(type), "
            "camera_info, app_files. Aksi: camera, location, contacts, sms, toast, vibrate, "
            "notification, clipboard_get, clipboard_set, tts, open_url, dial, share, "
            "saf_pick, saf_list, saf_read, saf_write, file_pick. Terminal Myosa: shell(command), "
            "shell_cancel(id), shell_cwd, shell_cd(path), shell_history. "
            "Untuk toast/notification/tts/clipboard_set isi argumen 'text'; kamera/lokasi/"
            "kontak/SMS butuh izin Android yang diminta dari tab HP.\n"
            "3) Termux:API (OPSIONAL, hanya jika user memasang Termux): action='termux:<preset>' "
            "seperti device_info, battery, sensors, camera_photo, location, contacts, sms_list.",
            {"action": ("string", "aksi aksesibilitas, native:<op>, atau termux:<preset>"),
             "x": ("integer", "koordinat x"),
             "y": ("integer", "koordinat y"),
             "x1": ("integer", "x awal"),
             "y1": ("integer", "y awal"),
             "x2": ("integer", "x akhir"),
             "y2": ("integer", "y akhir"),
             "text": ("string", "teks untuk input_text/find/toast/tts/clipboard_set/notification"),
             "direction": ("string", "up|down|left|right"),
             "key": ("string", "back|home|recents|notifications"),
             "package": ("string", "nama paket aplikasi"),
             "duration_ms": ("integer", "durasi swipe, default 300"),
             "timeout_ms": ("integer", "batas waktu preset termux/shell, default 20000"),
             "command": ("string", "perintah untuk native:shell"),
             "path": ("string", "path untuk native:shell_cd"),
             "type": ("string", "tipe sensor: accelerometer|gyroscope|proximity|light|magnetometer"),
             "mime": ("string", "tipe file untuk native:file_pick"),
             "name": ("string", "nama file untuk native:saf_write"),
             "doc_id": ("string", "id dokumen untuk native:saf_read"),
             "id": ("integer", "id perintah untuk native:shell_cancel")},
            ["action"]),

    # --- tool server (sama seperti myosa.py versi terminal) ---
    _schema("system_info", "Info server: host, OS, uptime, load, RAM, disk, CPU (hanya baca)", {}, []),
    _schema("port_list", "Daftar port yang listen beserta prosesnya (hanya baca)", {}, []),
    _schema("top_procs", "Proses teratas berdasarkan CPU atau RAM (hanya baca)",
            {"by": ("string", "cpu atau mem")}, []),
    _schema("git_status", "Status dan 8 commit terakhir sebuah repo git (hanya baca)",
            {"path": ("string", "folder repo, default .")}, []),
    _schema("find_files", "Cari file berdasarkan nama/pola (contoh *.py), maks 100 hasil",
            {"name": ("string", "pola nama"), "path": ("string", "folder awal, default .")},
            ["name"]),
    _schema("calc", "Hitung ekspresi matematika dengan aman (+ - * / // % **)",
            {"expr": ("string", "ekspresi")}, ["expr"]),
    _schema("hash_file", "Hitung sha256 sebuah file",
            {"path": ("string", "path file")}, ["path"]),
    _schema("service_status", "Status service systemd: aktif, saat boot, log singkat (hanya baca)",
            {"name": ("string", "nama service, mis. nginx")}, ["name"]),
    _schema("log_tail", "Baca N baris terakhir log service (journalctl) atau file di /var/log",
            {"service": ("string", "nama service"), "file": ("string", "path di /var/log"),
             "lines": ("integer", "jumlah baris, maks 200")}, []),
    _schema("docker_ps", "Daftar container Docker beserta statusnya (hanya baca)", {}, []),
    _schema("du_top", "Folder terbesar di sebuah path (pemakaian disk, hanya baca)",
            {"path": ("string", "folder, default /")}, []),

    # --- remote (host terdaftar di ~/.myosa/config.json) ---
    _schema("terminal",
            "Terminal Engine V3: jalankan perintah di VPS ini (env=local) atau di host "
            "terdaftar (env=remote, isi host). Keluaran dipotong, ada timeout, "
            "dibatalkan lewat task_id. Pakai ini untuk perintah yang butuh lingkungan penuh.",
            {"cmd": ("string", "perintah shell"),
             "env": ("string", "local (default) atau remote"),
             "host": ("string", "nama host terdaftar untuk env=remote"),
             "timeout": ("integer", "detik, maks 120")}, ["cmd"]),
    _schema("shell", "Sesi shell persisten di server (cd/variabel bertahan antar panggilan)",
            {"cmd": ("string", "perintah")}, ["cmd"]),
    _schema("ssh", "Jalankan perintah non-interaktif di server remote yang SUDAH terdaftar",
            {"host": ("string", "nama host terdaftar"), "cmd": ("string", "perintah")},
            ["host", "cmd"]),
    _schema("scp", "Transfer file ke/dari server terdaftar",
            {"host": ("string", "nama host"), "direction": ("string", "upload atau download"),
             "local": ("string", "path lokal"), "remote": ("string", "path remote")},
            ["host", "direction", "local", "remote"]),

    # --- catatan, kesehatan, tim ---
    _schema("note_add", "Simpan catatan singkat ke ~/.myosa/notes.md untuk diingat sesi berikutnya",
            {"text": ("string", "isi catatan")}, ["text"]),
    _schema("note_list", "Baca catatan terakhir dari ~/.myosa/notes.md", {}, []),
    _schema("doctor", "Health check server (provider, disk, memori, layanan, alat). Hanya baca.", {}, []),
    _schema("app",
            "Automasi aplikasi Android user lewat mekanisme resmi Android (tanpa root). "
            "action: list (daftar aplikasi bisa dibuka), info (cek terpasang + versi), "
            "open (buka aplikasi), activity (buka layar tertentu), deeplink (buka URL/skema), "
            "share_files (bagikan berkas lewat share sheet), status (apa yang tersedia), "
            "settings (halaman pengaturan aplikasi).",
            {"action": ("string", "list|info|open|activity|deeplink|share_files|status|settings"),
             "package": ("string", "nama package, mis. com.alightcreative.motion"),
             "activity": ("string", "nama activity untuk action=activity"),
             "url": ("string", "deep link / URL untuk action=deeplink"),
             "paths": ("string", "daftar path dipisah koma untuk action=share_files"),
             "query": ("string", "filter untuk action=list"),
             "mime": ("string", "MIME untuk share_files, default */*"),
             "text": ("string", "teks tambahan untuk share_files")},
            ["action"]),
    _schema("web_search",
            "Cari di web (DuckDuckGo) dan baca halaman teratas. Hasil bernomor "
            "untuk sitasi [1], [2]. Gunakan saat jawaban butuh info terkini.",
            {"query": ("string", "kata kunci"), "n": ("integer", "jumlah hasil, 1-8")},
            ["query"]),
    _schema("link_info",
            "Ambil informasi satu tautan: judul, deskripsi, situs, ukuran, "
            "waktu baca, jumlah tautan/gambar, dan cuplikan teks halaman.",
            {"url": ("string", "alamat http/https")}, ["url"]),
    _schema("web_fetch",
            "Baca isi sebuah halaman web (http/https) sebagai teks bersih.",
            {"url": ("string", "alamat http/https")}, ["url"]),
    _schema("cache_stats",
            "Lihat ukuran cache aplikasi Myosa di HP (cache_stats native) dan cache "
            "server. source: phone|server|both (default phone).",
            {"source": ("string", "phone|server|both")}, []),
    _schema("cache_clean",
            "Bersihkan cache aplikasi Myosa (cache_clean native). which: all|cache|"
            "external_cache|attachments|diambil|home_tmp (HP) atau export|backups (server).",
            {"which": ("string", "bagian yang dibersihkan, default all"),
             "source": ("string", "phone|server|both, default phone")}, []),
    _schema("web_browse",
            "Buka web dengan browser sungguhan (Chromium): cari (query) atau buka satu "
            "URL (url) yang butuh render JavaScript. Untuk mencari pakai web_search.",
            {"query": ("string", "kata kunci pencarian"),
             "url": ("string", "URL halaman yang dibuka")}, []),
    _schema("snapshot",
            "Snapshot data aplikasi Myosa (~/.myosa-app): action list|create|restore|delete.",
            {"action": ("string", "list|create|restore|delete"),
             "name": ("string", "nama snapshot untuk restore/delete"),
             "note": ("string", "catatan untuk create")}, ["action"]),
    _schema("research",
            "Riset mendalam di web (browser sungguhan): susun sub-pertanyaan, cari, baca, "
            "lalu hasilkan laporan dengan sitasi [n]. Balikkan id riset; lihat hasilnya "
            "dengan action='get'.",
            {"query": ("string", "topik riset"),
             "action": ("string", "start|get|list, default start"),
             "id": ("string", "id riset untuk action=get"),
             "use_model": ("boolean", "perkaya laporan dengan model, default false")},
            ["query"]),
    _schema("knowledge_add",
            "Tambah dokumen ke Perpustakaan Pengetahuan (indeks BM25 lokal): teks, "
            "file teks di server (path), atau seluruh sesi chat (session_id).",
            {"title": ("string", "judul dokumen"),
             "text": ("string", "isi teks"),
             "path": ("string", "path file teks di server"),
             "session_id": ("string", "id sesi chat")}, []),
    _schema("knowledge_search",
            "Cari di Perpustakaan Pengetahuan lokal dengan skor BM25 nyata.",
            {"query": ("string", "kata kunci"), "limit": ("integer", "jumlah hasil, default 5")},
            ["query"]),
    _schema("compare_models",
            "Kirim satu prompt ke 2-4 model sekaligus (paralel) lalu bandingkan jawaban, "
            "waktu, dan galat masing-masing.",
            {"prompt": ("string", "pertanyaan"),
             "models": ("string", "nama model dipisah koma")}, ["prompt", "models"]),
    _schema("spawn_agents",
            "Jalankan 1-4 sub-agen PARALEL yang hanya membaca, lalu kembalikan ringkasan tiap agen.",
            {"tasks": ("string", "daftar tugas, satu per baris (maks 4)")}, ["tasks"]),
]

TOOLS += _v3_tools()

# --------------------------------------------------------------------- tool impl

@dataclass
class Session:
    """Satu sesi chat: riwayat pesan + folder kerja aktif."""
    id: str
    workdir: str = DEFAULT_WORKDIR
    messages: list[dict] = field(default_factory=list)
    auto_approve: dict = field(default_factory=dict)  # nama tool -> bool
    perm: int = 1              # L0..L3 (lihat features.PERM_LEVELS)
    mode: str = "dev"          # dev|eng|ops|cyber|data|riset
    deep: str = "normal"       # normal|dalam|ekstrem
    persona: str = "default"   # nama persona (features2.personas_list)
    temperature: float | None = None  # None = pakai bawaan provider
    memory: str = ""           # ringkasan percakapan lama (features2.memory)
    project_id: str = ""       # project (chatplus) -> instruksi bersama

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

# Tool tambahan: semuanya baca-saja kecuali yang ditandai di features.INFRA_TOOLS.
EXTRA_READ = {
    "system_info", "port_list", "top_procs", "git_status", "find_files", "calc",
    "hash_file", "service_status", "log_tail", "docker_ps", "du_top",
    "note_list", "doctor", "shell", "ssh", "scp",
}
READ_ONLY_TOOLS |= EXTRA_READ
READ_ONLY_TOOLS |= {"web_search", "web_fetch", "link_info", "web_browse", "cache_stats", "knowledge_search"}
try:
    import tools_v3 as _tv3
    READ_ONLY_TOOLS |= {n for n, v in _tv3.TOOLS_V3.items() if v.get("risk") == "low"}
except Exception:
    pass
# nama bertitik juga dikenali sebagai read-only bila risiko low
V3_LOW_RISK = set()
try:
    import tools_v3 as _tv3b
    V3_LOW_RISK = {n for n, v in _tv3b.TOOLS_V3.items() if v.get("risk") == "low"}
except Exception:
    pass


def _sh(cmd: str, cwd: str | None = None, timeout: int = 30) -> str:
    try:
        p = subprocess.run(cmd, shell=True, capture_output=True, text=True,
                           timeout=timeout, cwd=cwd)
        out = (p.stdout or "") + (("\n[stderr]\n" + p.stderr) if p.stderr else "")
        return cut(f"exit={p.returncode}\n{out}".strip())
    except subprocess.TimeoutExpired:
        return f"ERROR: melewati batas {timeout}s"
    except Exception as e:
        return f"ERROR: {type(e).__name__}: {e}"


def _t_system_info(s: Session, a: dict) -> str:
    return _sh(
        "echo \"host: $(hostname)\"; "
        "echo \"os: $(. /etc/os-release 2>/dev/null && echo $PRETTY_NAME)\"; "
        "echo \"kernel: $(uname -r)\"; "
        "echo \"uptime: $(uptime -p 2>/dev/null || uptime)\"; "
        "echo \"load: $(cut -d' ' -f1-3 /proc/loadavg)\"; "
        "echo \"cpu: $(nproc) core\"; "
        "free -h | sed 's/^/mem: /'; "
        "df -h / /root 2>/dev/null | sed 's/^/disk: /'"
    )


def _t_port_list(s: Session, a: dict) -> str:
    return _sh("ss -ltnp 2>/dev/null || netstat -ltnp 2>/dev/null")


def _t_top_procs(s: Session, a: dict) -> str:
    by = "mem" if str(a.get("by", "")).lower().startswith("mem") else "cpu"
    return _sh(f"ps aux --sort=-%{by} | head -12 | cut -c1-160")


def _t_git_status(s: Session, a: dict) -> str:
    path = s.path(a.get("path") or ".")
    if not os.path.isdir(os.path.join(path, ".git")):
        return f"ERROR: bukan repo git: {path}"
    return _sh("git status --short --branch; echo '--- log ---'; git log --oneline -8",
               cwd=path)


def _t_find_files(s: Session, a: dict) -> str:
    name = a.get("name") or "*"
    root = s.path(a.get("path") or ".")
    if re.search(r"[;&|`$]", name):
        return "ERROR: pola nama tidak boleh berisi karakter shell"
    return _sh(f"find {shlex.quote(root)} -maxdepth 6 -name {shlex.quote(name)} "
               f"-not -path '*/.git/*' 2>/dev/null | head -100")


def _t_calc(s: Session, a: dict) -> str:
    expr = str(a.get("expr") or "")
    if not re.fullmatch(r"[0-9eE+\-*/%().,\s_a-zA-Z]{1,200}", expr):
        return "ERROR: ekspresi hanya boleh angka dan operator + - * / // % **"
    try:
        val = eval(expr, {"__builtins__": {}}, {})  # noqa: S307 - disaring regex
        return f"{expr} = {val}"
    except Exception as e:
        return f"ERROR: {type(e).__name__}: {e}"


def _t_hash_file(s: Session, a: dict) -> str:
    import hashlib
    path = s.path(a.get("path"))
    if not os.path.isfile(path):
        return f"ERROR: file tidak ada: {path}"
    h = hashlib.sha256()
    try:
        with open(path, "rb") as f:
            for chunk in iter(lambda: f.read(1 << 20), b""):
                h.update(chunk)
    except OSError as e:
        return f"ERROR: {e}"
    return f"{h.hexdigest()}  {path}  ({os.path.getsize(path)} B)"


def _t_service_status(s: Session, a: dict) -> str:
    name = str(a.get("name") or "").strip()
    if not re.fullmatch(r"[A-Za-z0-9@._-]{1,80}", name):
        return "ERROR: nama service tidak valid"
    return _sh(f"systemctl is-active {name}; systemctl is-enabled {name} 2>/dev/null; "
               f"systemctl status {name} --no-pager -n 5 2>&1 | head -20", timeout=15)


def _t_log_tail(s: Session, a: dict) -> str:
    lines = max(1, min(int(a.get("lines") or 40), 200))
    svc = str(a.get("service") or "").strip()
    fp = str(a.get("file") or "").strip()
    if svc:
        if not re.fullmatch(r"[A-Za-z0-9@._-]{1,80}", svc):
            return "ERROR: nama service tidak valid"
        return _sh(f"journalctl -u {svc} -n {lines} --no-pager 2>&1 | tail -{lines}",
                   timeout=20)
    if fp:
        real = os.path.realpath(fp)
        if not real.startswith("/var/log/") or not os.path.isfile(real):
            return "ERROR: file harus ada di dalam /var/log"
        return _sh(f"tail -n {lines} {shlex.quote(real)}")
    return "ERROR: isi 'service' atau 'file'"


def _t_docker_ps(s: Session, a: dict) -> str:
    if not shutil.which("docker"):
        return "ERROR: docker tidak terpasang di server ini"
    return _sh("docker ps -a --format 'table {{.Names}}\\t{{.Status}}\\t{{.Image}}' "
               "2>&1 | head -40", timeout=20)


def _t_du_top(s: Session, a: dict) -> str:
    root = s.path(a.get("path") or "/")
    return _sh(f"du -x -h -d1 {shlex.quote(root)} 2>/dev/null | sort -rh | head -15",
               timeout=60)


def _t_shell(s: Session, a: dict) -> str:
    cmd = str(a.get("cmd") or "").strip()
    if not cmd:
        return "ERROR: perintah kosong"
    blocked = features.hard_hit(cmd)
    if blocked:
        return f"DIBLOKIR aturan keras Myosa ({blocked}). Tawarkan alternatif aman."
    return _t_bash(s, {"cmd": cmd})


def _load_hosts() -> dict:
    cfg_file = os.path.join(os.path.expanduser("~/.myosa"), "config.json")
    try:
        with open(cfg_file, "r", encoding="utf-8") as f:
            hosts = json.load(f).get("hosts") or {}
        if isinstance(hosts, list):  # bentuk lama: daftar target
            return {str(i): {"target": h} for i, h in enumerate(hosts)}
        return hosts if isinstance(hosts, dict) else {}
    except (OSError, json.JSONDecodeError):
        return {}


def _t_ssh(s: Session, a: dict) -> str:
    host = str(a.get("host") or "").strip()
    cmd = str(a.get("cmd") or "").strip()
    hosts = _load_hosts()
    if host not in hosts:
        return (f"ERROR: host '{host}' belum terdaftar. Yang ada: "
                f"{', '.join(hosts) or '(kosong)'}. Tambah lewat /host di Myosa terminal.")
    blocked = features.hard_hit(cmd)
    if blocked:
        return f"DIBLOKIR aturan keras Myosa ({blocked})."
    entry = hosts[host]
    target = entry.get("target") if isinstance(entry, dict) else str(entry)
    port = entry.get("port", 22) if isinstance(entry, dict) else 22
    key = entry.get("key") if isinstance(entry, dict) else None
    parts = ["ssh", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=accept-new",
             "-o", "ConnectTimeout=10", "-p", str(port)]
    if key:
        parts += ["-i", os.path.expanduser(key)]
    parts += [target, shlex.quote(cmd)]
    return _sh(" ".join(parts), timeout=90)


def _t_scp(s: Session, a: dict) -> str:
    host = str(a.get("host") or "")
    direction = str(a.get("direction") or "")
    hosts = _load_hosts()
    if host not in hosts:
        return f"ERROR: host '{host}' belum terdaftar"
    entry = hosts[host]
    target = entry.get("target") if isinstance(entry, dict) else str(entry)
    port = entry.get("port", 22) if isinstance(entry, dict) else 22
    key = entry.get("key") if isinstance(entry, dict) else None
    local = s.path(a.get("local") or "")
    remote = str(a.get("remote") or "")
    if direction not in ("upload", "download"):
        return "ERROR: direction harus upload atau download"
    if not remote:
        return "ERROR: path remote kosong"
    base = ["scp", "-P", str(port), "-o", "BatchMode=yes",
            "-o", "StrictHostKeyChecking=accept-new"]
    if key:
        base += ["-i", os.path.expanduser(key)]
    cmd = (f"{' '.join(base)} {shlex.quote(local)} {target}:{shlex.quote(remote)}"
           if direction == "upload" else
           f"{' '.join(base)} {target}:{shlex.quote(remote)} {shlex.quote(local)}")
    return _sh(cmd, timeout=180)


def _t_note_add(s: Session, a: dict) -> str:
    return features.note_add(str(a.get("text") or ""))


def _t_note_list(s: Session, a: dict) -> str:
    rows = features.note_list(20)
    return "\n".join(r["line"] for r in rows) or "(belum ada catatan)"


def _t_doctor(s: Session, a: dict) -> str:
    rep = features.doctor(CFG_FOR_DOCTOR)
    lines = [f"{rep['ok']}/{rep['total']} pemeriksaan lulus"]
    for c in rep["checks"]:
        lines.append(f"{'ok  ' if c['ok'] else 'FAIL'} {c['name']}: {c['detail']}"
                     + (f"  → {c['hint']}" if c["hint"] and not c["ok"] else ""))
    return "\n".join(lines)


def _t_web_search(s: Session, a: dict) -> str:
    import chatplus
    q = str(a.get("query") or "").strip()
    if not q:
        return "ERROR: query kosong"
    n = int(a.get("n") or 5)
    try:
        d = chatplus.web_search(q, n=n, fetch_top=2)
    except Exception as e:  # noqa: BLE001
        return f"ERROR: {type(e).__name__}: {e}"
    if not d["results"]:
        return f"(tidak ada hasil untuk '{q}')"
    lines = []
    for r in d["results"]:
        lines.append(f"[{r['index']}] {r['title']}\n{r['url']}\n"
                     f"{r.get('snippet') or ''}\n{r.get('content') or ''}".strip())
    return cut("\n\n".join(lines))


def _t_web_fetch(s: Session, a: dict) -> str:
    import chatplus
    url = str(a.get("url") or "").strip()
    if not url.startswith(("http://", "https://")):
        return "ERROR: url harus http/https"
    try:
        return chatplus.strip_html(chatplus._http_get(url, timeout=15.0), 6000)
    except Exception as e:  # noqa: BLE001
        return f"ERROR: {type(e).__name__}: {e}"


def _t_app(s: Session, a: dict) -> str:
    """Automasi aplikasi: dikirim ke HP lewat DeviceBridge sebagai native:app_*.

    BRIDGE.run adalah coroutine dan tool ini berjalan di thread executor
    (tanpa event loop), jadi loop baru dibuat untuk menunggu jawaban HP.
    """
    import asyncio
    from device import BRIDGE, NATIVE_OPS
    action = str(a.get("action") or "").strip().lower()
    mapping = {
        "list": "app_list", "info": "app_info", "open": "app_open",
        "activity": "app_activity", "deeplink": "app_deeplink",
        "share_files": "app_share_files", "status": "app_automation_status",
        "settings": "app_settings",
    }
    op = mapping.get(action)
    if not op:
        return ("ERROR: action app tidak dikenal. Pilih: list, info, open, activity, "
                "deeplink, share_files, status, settings")
    if op not in NATIVE_OPS:
        return f"ERROR: operasi {op} belum diizinkan backend"
    args = {k: v for k, v in a.items() if k != "action" and v is not None}
    if not BRIDGE.connected:
        return ("ERROR: HP tidak tersambung. Buka aplikasi Myosa Agent, tab HP, "
                "lalu tekan 'Sambungkan HP'.")
    try:
        asyncio.get_running_loop()
        return ("ERROR: tool async harus dipanggil lewat run_tool_async (loop sudah berjalan)")
    except RuntimeError:
        pass
    try:
        loop = asyncio.new_event_loop()
        try:
            out = loop.run_until_complete(BRIDGE.run("native:" + op, args))
        finally:
            loop.close()
    except Exception as e:  # noqa: BLE001
        return f"ERROR: gagal mengirim ke HP: {type(e).__name__}: {e}"
    return str(out)


def _t_v3(s: Session, a: dict) -> str:
    """Jalankan tool V3 (device.*, apps.*, automation.*, media.*) lewat HP."""
    import asyncio
    import tools_v3
    from device import BRIDGE
    name = str(a.get("__tool__") or "")
    op = tools_v3.device_op(name)
    if not op:
        return f"ERROR: tool V3 tidak dikenal: {name}"
    if not BRIDGE.connected:
        return ("ERROR: HP tidak tersambung. Buka aplikasi Myosa Agent, tab HP, "
                "lalu tekan 'Sambungkan HP'.")
    args = {k: v for k, v in a.items() if k != "__tool__" and v is not None}
    try:
        asyncio.get_running_loop()
        return ("ERROR: tool async harus dipanggil lewat run_tool_async (loop sudah berjalan)")
    except RuntimeError:
        pass
    try:
        loop = asyncio.new_event_loop()
        try:
            out = loop.run_until_complete(BRIDGE.run(op, args))
        finally:
            loop.close()
    except Exception as e:  # noqa: BLE001
        return f"ERROR: gagal mengirim ke HP: {type(e).__name__}: {e}"
    return str(out)


def _t_terminal(s: Session, a: dict) -> str:
    """Tool terminal V3: jalan di loop terpisah, hasil ringkas + task_id."""
    import asyncio
    import terminal as term
    env = str(a.get("env") or "local").lower()
    cmd = str(a.get("cmd") or "")
    host = str(a.get("host") or "")
    timeout = float(a.get("timeout") or 30)
    try:
        asyncio.get_running_loop()
        return ("ERROR: tool async harus dipanggil lewat run_tool_async (loop sudah berjalan)")
    except RuntimeError:
        pass
    try:
        loop = asyncio.new_event_loop()
        try:
            r = loop.run_until_complete(term.run(env, cmd, session_id=s.id,
                                                 host=host, workdir=s.workdir,
                                                 timeout=timeout))
        finally:
            loop.close()
    except Exception as e:  # noqa: BLE001
        return f"ERROR: {type(e).__name__}: {e}"
    if not r.get("ok") and r.get("error") and not r.get("task_id"):
        return f"ERROR: {r['error']}"
    body = (r.get("stdout") or "") + (("\n[stderr]\n" + r["stderr"]) if r.get("stderr") else "")
    return cut(f"task={r.get('task_id')} exit={r.get('exit')} ({r.get('elapsed')}s)\n{body}".strip())


def _t_link_info(s: Session, a: dict) -> str:
    import links as _links
    url = str(a.get("url") or "").strip()
    if not url:
        return "ERROR: url kosong"
    try:
        info = _links.link_info(url)
    except ValueError as e:
        return f"ERROR: {e}"
    if not info.get("ok"):
        return f"ERROR: gagal membaca link: {info.get(error)}"
    return ("judul: %s\nsitus: %s\nurl: %s\ndeskripsi: %s\nkonten: %s · %d byte · "
            "%d kata · ±%d menit · %d tautan · %d gambar\ncuplikan:\n%s") % (
        info.get("title") or "(tidak ada)", info.get("site"), info.get("url"),
        info.get("description") or "(tidak ada)", info.get("content_type"),
        info.get("bytes", 0), info.get("words", 0), info.get("read_minutes", 1),
        info.get("links", 0), info.get("images", 0), info.get("excerpt", ""))


DISPATCH.update({
    "link_info": _t_link_info,
    "terminal": _t_terminal,
    "app": _t_app,
    "web_search": _t_web_search,
    "web_fetch": _t_web_fetch,
    "system_info": _t_system_info,
    "port_list": _t_port_list,
    "top_procs": _t_top_procs,
    "git_status": _t_git_status,
    "find_files": _t_find_files,
    "calc": _t_calc,
    "hash_file": _t_hash_file,
    "service_status": _t_service_status,
    "log_tail": _t_log_tail,
    "docker_ps": _t_docker_ps,
    "du_top": _t_du_top,
    "shell": _t_shell,
    "ssh": _t_ssh,
    "scp": _t_scp,
    "note_add": _t_note_add,
    "note_list": _t_note_list,
    "doctor": _t_doctor,
})

def _t_cache_stats(s: Session, a: dict) -> str:
    import v820
    source = str(a.get("source") or "phone").lower()
    out = {"server": v820.server_cache_stats()}
    if source in ("phone", "both"):
        try:
            from device import BRIDGE
            import asyncio
            out["phone"] = asyncio.run(v820.cache_stats_phone(BRIDGE))
        except RuntimeError:
            return "ERROR: cache_stats async harus dipanggil lewat run_tool_async"
    return cut(json.dumps(out, ensure_ascii=False, indent=1))


def _t_cache_clean(s: Session, a: dict) -> str:
    import v820
    which = str(a.get("which") or "all")
    source = str(a.get("source") or "phone").lower()
    out: dict = {}
    if source in ("phone", "both"):
        try:
            from device import BRIDGE
            import asyncio
            out["phone"] = asyncio.run(v820.cache_clean_phone(BRIDGE, which))
        except RuntimeError:
            return "ERROR: cache_clean async harus dipanggil lewat run_tool_async"
    if source in ("server", "both"):
        out["server"] = v820.cache_clean_server(which if which in ("all", "export", "backups") else "all")
    return cut(json.dumps(out, ensure_ascii=False, indent=1))


def _t_web_browse(s: Session, a: dict) -> str:
    import browser as webbrowser
    url = str(a.get("url") or "").strip()
    query = str(a.get("query") or "").strip()
    try:
        if url:
            r = webbrowser.open_page(url)
            return cut(f"judul: {r.get('title')}\nurl: {r.get('url')}\n"
                       f"status: {r.get('status')} · {r.get('words')} kata\n\n"
                       f"{r.get('text')}")
        if not query:
            return "ERROR: isi 'query' atau 'url'"
        d = webbrowser.search(query, n=int(a.get("n") or 4), fetch_top=2)
    except Exception as e:  # noqa: BLE001
        return f"ERROR: {type(e).__name__}: {e}"
    if not d.get("results"):
        return f"(browser tidak menemukan hasil untuk '{query}')"
    lines = [f"mesin: {d.get('engine')} · {d.get('elapsed')}s"]
    for r in d["results"]:
        lines.append(f"[{r['index']}] {r['title']}\n{r['url']}\n"
                     f"{r.get('snippet') or ''}\n{(r.get('content') or '')[:1500]}".strip())
    return cut("\n\n".join(lines))


def _t_snapshot(s: Session, a: dict) -> str:
    import v820
    action = str(a.get("action") or "list").lower()
    if action == "list":
        return cut(json.dumps(v820.snapshot_list(), ensure_ascii=False, indent=1))
    if action == "create":
        return cut(json.dumps(v820.snapshot_create(note=str(a.get("note") or "")),
                              ensure_ascii=False, indent=1))
    name = str(a.get("name") or "").strip()
    if not name:
        return "ERROR: nama snapshot wajib untuk restore/delete"
    if action == "restore":
        return cut(json.dumps(v820.snapshot_restore(name), ensure_ascii=False))
    if action == "delete":
        return cut(json.dumps(v820.snapshot_delete(name), ensure_ascii=False))
    return "ERROR: action harus list|create|restore|delete"


DISPATCH.update({
    "cache_stats": _t_cache_stats,
    "cache_clean": _t_cache_clean,
    "web_browse": _t_web_browse,
    "snapshot": _t_snapshot,
})


def _t_research(s: Session, a: dict) -> str:
    import riset
    action = str(a.get("action") or "start").lower()
    if action == "list":
        return cut(json.dumps(riset.research_list(10), ensure_ascii=False, indent=1))
    if action == "get":
        rid = str(a.get("id") or "").strip()
        if not rid:
            return "ERROR: id riset wajib untuk action=get"
        d = riset.research_get(rid)
        if not d:
            return f"ERROR: riset {rid} tidak ada"
        return cut(f"status: {d.get('status')}\nquery: {d.get('query')}\n\n"
                   f"{d.get('report') or d.get('error') or '(belum ada laporan)'}")
    q = str(a.get("query") or "").strip()
    r = riset.research_start(q, use_model=bool(a.get("use_model")))
    if not r.get("ok"):
        return f"ERROR: {r.get('error')}"
    return (f"riset dimulai: id={r['id']} status={r['status']}\n"
            f"Panggil research action=get id={r['id']} untuk membaca laporan.")


def _t_knowledge_add(s: Session, a: dict) -> str:
    import riset
    if str(a.get("path") or "").strip():
        r = riset.knowledge_add_file(s.path(str(a["path"])), str(a.get("title") or ""))
    elif str(a.get("session_id") or "").strip():
        r = riset.knowledge_add_session(str(a["session_id"]))
    else:
        r = riset.knowledge_add(str(a.get("title") or ""), str(a.get("text") or ""))
    return json.dumps(r, ensure_ascii=False)


def _t_knowledge_search(s: Session, a: dict) -> str:
    import riset
    q = str(a.get("query") or "").strip()
    r = riset.knowledge_search(q, int(a.get("limit") or 5))
    if not r.get("ok"):
        return f"ERROR: {r.get('error')}"
    if not r.get("results"):
        return r.get("note") or f"(tidak ada hasil untuk '{q}')"
    lines = []
    for i, x in enumerate(r["results"], 1):
        lines.append(f"[{i}] {x['title']} (skor {x['score']})\n{x['text']}")
    return cut("\n\n".join(lines))


def _t_compare_models(s: Session, a: dict) -> str:
    import riset
    prompt = str(a.get("prompt") or "").strip()
    models = [m.strip() for m in str(a.get("models") or "").split(",") if m.strip()]
    try:
        import asyncio
        r = asyncio.run(riset.compare_models(prompt, models))
    except RuntimeError:
        return "ERROR: compare_models async harus dipanggil lewat run_tool_async"
    if not r.get("ok"):
        return f"ERROR: {r.get('error')}"
    lines = [r.get("note", "")]
    for x in r["results"]:
        lines.append(f"## {x['model']} ({x['elapsed_ms']} ms, {x['chars']} karakter)\n"
                     f"{x['text'] if x['ok'] else 'GAGAL: ' + x['error']}")
    return cut("\n\n".join(lines))


DISPATCH.update({
    "research": _t_research,
    "knowledge_add": _t_knowledge_add,
    "knowledge_search": _t_knowledge_search,
    "compare_models": _t_compare_models,
})


# Diisi main.py saat start (dipakai tool doctor).
CFG_FOR_DOCTOR: dict = {}


def run_tool(session: Session, name: str, raw_args: str) -> str:
    try:
        args = json.loads(raw_args or "{}")
        if not isinstance(args, dict):
            raise ValueError("argumen harus objek JSON")
    except Exception as e:
        return f"ERROR: argumen bukan JSON valid ({e}). Kirim ulang."

    # Aturan keras: berlaku untuk semua tingkat izin.
    if name in ("bash", "shell", "ssh"):
        blocked = features.hard_hit(str(args.get("cmd") or ""))
        if blocked:
            return (f"DIBLOKIR PERMANEN oleh aturan keras Myosa ({blocked}). "
                    "Tidak bisa dibuka lewat izin. Jangan cari jalan pintas; "
                    "tawarkan alternatif aman ke user.")

    # Gerbang tingkat izin (mengikuti myosa.py: PERM < 3 untuk INFRA_TOOLS, L0 baca-saja).
    if name in features.INFRA_TOOLS and session.perm < 3:
        return ("DITOLAK: alat ini butuh izin L3 (PENUH). Beri tahu user bahwa "
                "dia bisa menaikkannya dari tab Server jika memang mau.")
    if session.perm == 0:
        if name in ("bash", "shell"):
            if not features.is_read_only_cmd(str(args.get("cmd") or "")):
                return ("DITOLAK: izin L0 (BACA) hanya mengizinkan perintah baca-saja. "
                        "Beri tahu user bahwa dia bisa menaikkan izin.")
        elif name not in READ_ONLY_TOOLS and name not in V3_LOW_RISK:
            return (f"DITOLAK: izin L0 (BACA) tidak mengizinkan alat '{name}' karena "
                    "mengubah sesuatu. Beri tahu user bahwa dia bisa menaikkan izin.")

    fn = DISPATCH.get(name)
    if not fn and "." in name:
        fn = _t_v3
        args = dict(args)
        args["__tool__"] = name
        raw_args = json.dumps(args)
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
    if name == "app":
        act = str(args.get("action") or "").lower()
        return "low" if act in ("list", "info", "status") else "medium"
    if "." in name:
        import tools_v3
        return tools_v3.risk(name)
    if name == "phone":
        act = str(args.get("action"))
        # membaca saja: layar dan info perangkat
        if act in ("dump", "find", "notifications"):
            return "low"
        if act.startswith("native:"):
            from device import NATIVE_READ
            return "low" if act[7:] in NATIVE_READ else "high"
        if act.startswith("termux:"):
            return "low" if act[7:] in TERMUX_READ_PRESETS else "high"
        return "high"
    if name == "bash":
        cmd = str(args.get("cmd") or "")
        if re.search(r"\b(rm|dd|mkfs|shutdown|reboot|systemctl|apt|userdel|chmod|chown)\b", cmd):
            return "high"
        if _is_safe(cmd):
            return "low"
        return "medium"
    if name in ("write_file", "edit_file"):
        return "high" if str(args.get("path", "")).startswith("/etc") else "medium"
    if name in features.INFRA_TOOLS:
        return "high"
    return "medium"


SYSTEM_PROMPT = """Kamu adalah MYOSA AGENT, agent AI yang bekerja di server lewat aplikasi Android.

Aturan:
- Kamu punya tool untuk membaca/mengubah file, menjalankan perintah shell, memantau
  server, dan mengendalikan HP user lewat tool phone.
- Setiap tool yang mengubah sistem akan ditampilkan ke user sebagai permintaan izin.
  Jika user menolak, jangan ulangi; ganti pendekatan.
- Jelaskan singkat apa yang kamu lakukan sebelum memanggil tool.
- Jawab dengan bahasa user. Ringkas, jelas, tanpa basa-basi berlebihan.
- Jangan mengarang hasil. Kalau belum dijalankan, katakan belum.
- Jangan pernah menampilkan API key atau isi file rahasia.
- Untuk pertanyaan soal kondisi server, panggil tool (system_info, port_list, doctor,
  service_status, log_tail) dulu; jangan menebak.
"""


_PROMPT_CACHE: dict[tuple[str, str, int], str] = {}


def build_system_prompt(session: Session) -> str:
    """System prompt dinamis: mode kerja, kedalaman berpikir, tingkat izin.

    Hasilnya di-cache per (mode, deep, perm): dulu string panjang ini disusun
    ulang setiap langkah agent, padahal isinya sama selama sesi tidak berubah.
    """
    ck = (str(session.mode), str(session.deep), int(session.perm),
          str(getattr(session, "persona", "default")),
          str(getattr(session, "project_id", "")),
          str(getattr(session, "memory", ""))[:200])
    hit = _PROMPT_CACHE.get(ck)
    if hit is not None:
        return hit
    perm_name, perm_desc = features.PERM_LEVELS.get(session.perm, ("NORMAL", ""))
    parts = []
    try:
        import features2
        ptext = features2.persona_prompt(getattr(session, "persona", "default"))
    except Exception:
        ptext = ""
    if ptext:
        parts.append("## Persona\n" + ptext.strip())
    mem = str(getattr(session, "memory", "") or "").strip()
    if mem:
        parts.append("## Memori percakapan sebelumnya\n" + mem)
    pid = str(getattr(session, "project_id", "") or "").strip()
    if pid:
        try:
            import chatplus
            pp = chatplus.project_prompt(pid)
            if pp:
                parts.append(pp)
        except Exception:
            pass
    parts += [
        SYSTEM_PROMPT.strip(),
        f"\n## Mode kerja\nMODE = {session.mode} ({features.MODE_INFO.get(session.mode, '-')}).",
        features.MODE_PROMPTS.get(session.mode, "").strip(),
        f"\n## Kedalaman berpikir\nLEVEL = {session.deep}.",
        features.DEEP_PROMPTS.get(session.deep, "").strip(),
        f"\n## Tingkat izin\nIZIN = L{session.perm} {perm_name} — {perm_desc}.",
        "Aturan keras (blokir permanen): hapus root/home, format disk, matikan server, "
        "matikan SSH/firewall, hapus akun, hapus log. Tidak bisa dibuka lewat izin.",
        "\n## Tool phone\n"
        "Aksesibilitas: dump, find, tap, long_press, swipe, scroll, input_text, key, "
        "open_app, notifications. SELALU dump dulu sebelum tap.\n"
        "Native Android (UTAMA, tanpa Termux/root): action='native:<op>' untuk info "
        "perangkat, baterai, storage, jaringan, sensor, kamera, lokasi, kontak, SMS, toast, "
        "getar, notifikasi, TTS, clipboard, file SAF, dan terminal Myosa (shell). "
        "Termux:API (OPSIONAL): action='termux:<preset>' hanya jika user memasang Termux.",
        "\n## Tim sub-agen\n"
        "Untuk tugas besar, sarankan user memakai tim 6 agen (arsitek, peneliti, "
        "bangun1, bangun2, penguji, keamanan) dari tab Chat.",
    ]
    text = "\n".join(p for p in parts if p)
    if len(_PROMPT_CACHE) > 16:
        _PROMPT_CACHE.clear()
    _PROMPT_CACHE[ck] = text
    return text


# ------------------------------------------------------------- persetujuan tool

class Approvals:
    """Jembatan permintaan izin dari engine ke klien lewat WebSocket."""

    def __init__(self) -> None:
        self.pending: dict[str, asyncio.Future] = {}

    async def ask(self, session: Session, name: str, args: dict, emit: Callable[[dict], Awaitable[None]]) -> bool:
        risk = risk_of_tool(name, args)
        # Izin per-tool dari vault (features2): allow / deny / ask.
        try:
            import features2
            mode = features2.tool_perm_check(name)
            if mode == "allow":
                return True
            if mode == "deny":
                return False
        except Exception:
            pass
        if name in READ_ONLY_TOOLS or risk == "low" and name != "bash":
            return True
        if session.auto_approve.get(name):
            return True
        # Tingkat izin: L2 (LEBAR) melewati izin untuk tool biasa,
        # L3 (PENUH) juga untuk alat infrastruktur. Aturan keras tetap berlaku.
        if session.perm >= 2 and name not in features.INFRA_TOOLS:
            return True
        if session.perm >= 3:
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


# Aksi V3 yang butuh coroutine (device.*, apps.*, automation.*, media.*, app, terminal)
_ASYNC_PREFIXES = ("device.", "apps.", "automation.", "media.")
_ASYNC_TOOLS = {"app", "terminal", "cache_stats", "cache_clean"}


async def run_tool_async(session: "Session", name: str, raw_args: str) -> str:
    """Versi async dari run_tool untuk tool yang memanggil coroutine.

    Dipakai run_turn (berjalan di event loop) supaya BRIDGE.run / terminal.run
    di-await di loop yang sama, bukan membuat event loop baru (itu yang dulu
    memicu "Cannot run the event loop while another loop is running").
    """
    if name == "terminal":
        import terminal as term
        try:
            a = json.loads(raw_args or "{}")
        except Exception:
            a = {}
        env = str(a.get("env") or "local").lower()
        cmd = str(a.get("cmd") or "")
        host = str(a.get("host") or "")
        timeout = float(a.get("timeout") or 30)
        r = await term.run(env, cmd, session_id=session.id, host=host,
                           workdir=session.workdir, timeout=timeout)
        if not r.get("ok") and r.get("error") and not r.get("task_id"):
            return f"ERROR: {r['error']}"
        body = (r.get("stdout") or "") + (("\n[stderr]\n" + r["stderr"]) if r.get("stderr") else "")
        return cut(f"task={r.get('task_id')} exit={r.get('exit')} ({r.get('elapsed')}s)\n{body}".strip())

    if name == "app":
        import tools_v3  # noqa: F401  (dipakai untuk validasi ops)
        try:
            a = json.loads(raw_args or "{}")
        except Exception:
            a = {}
        action = str(a.get("action") or "").strip().lower()
        mapping = {
            "list": "app_list", "info": "app_info", "open": "app_open",
            "activity": "app_activity", "deeplink": "app_deeplink",
            "share_files": "app_share_files", "status": "app_automation_status",
            "settings": "app_settings",
        }
        op = mapping.get(action)
        if not op:
            return ("ERROR: action app tidak dikenal. Pilih: list, info, open, activity, "
                    "deeplink, share_files, status, settings")
        from device import BRIDGE
        if not BRIDGE.connected:
            return ("ERROR: HP tidak tersambung. Buka aplikasi Myosa Agent, tab HP, "
                    "lalu tekan 'Sambungkan HP'.")
        args = {k: v for k, v in a.items() if k != "action" and v is not None}
        return str(await BRIDGE.run("native:" + op, args))

    if name == "compare_models":
        import riset
        try:
            a = json.loads(raw_args or "{}")
        except Exception:
            a = {}
        prompt = str(a.get("prompt") or "").strip()
        models = [m.strip() for m in str(a.get("models") or "").split(",") if m.strip()]
        r = await riset.compare_models(prompt, models)
        if not r.get("ok"):
            return f"ERROR: {r.get('error')}"
        lines = [r.get("note", "")]
        for x in r["results"]:
            lines.append(f"## {x['model']} ({x['elapsed_ms']} ms, {x['chars']} karakter)\n"
                         f"{x['text'] if x['ok'] else 'GAGAL: ' + x['error']}")
        return cut("\n\n".join(lines))

    if name in ("cache_stats", "cache_clean"):
        import v820
        from device import BRIDGE
        try:
            a = json.loads(raw_args or "{}")
        except Exception:
            a = {}
        which = str(a.get("which") or "all")
        source = str(a.get("source") or "phone").lower()
        out: dict = {}
        if source in ("phone", "both"):
            out["phone"] = (await v820.cache_stats_phone(BRIDGE) if name == "cache_stats"
                            else await v820.cache_clean_phone(BRIDGE, which))
        if name == "cache_stats" or source in ("server", "both"):
            if name == "cache_clean" and source in ("server", "both"):
                out["server"] = v820.cache_clean_server(
                    which if which in ("all", "export", "backups") else "all")
            elif name == "cache_stats":
                out["server"] = v820.server_cache_stats()
        return cut(json.dumps(out, ensure_ascii=False, indent=1))

    if name in _ASYNC_TOOLS or name.startswith(_ASYNC_PREFIXES):
        import tools_v3
        from device import BRIDGE
        op = tools_v3.device_op(name)
        if not op:
            return f"ERROR: tool V3 tidak dikenal: {name}"
        if not BRIDGE.connected:
            return ("ERROR: HP tidak tersambung. Buka aplikasi Myosa Agent, tab HP, "
                    "lalu tekan 'Sambungkan HP'.")
        try:
            a = json.loads(raw_args or "{}")
        except Exception:
            a = {}
        args = {k: v for k, v in a.items() if v is not None}
        return str(await BRIDGE.run(op, args))

    return run_tool(session, name, raw_args)


# ------------------------------------------------------------------ agent loop

def _parse_tool_calls(calls: dict[int, dict]) -> list[dict]:
    """Ubah akumulasi tool call OpenAI-style jadi daftar seragam."""
    return [{"id": c["id"] or f"call_{i}", "name": c["name"], "args": c["args"] or "{}"}
            for i, c in sorted(calls.items())]


async def _stream_openai(client, model: str, session: Session, emit,
                         tools: list[dict], prov: dict | None = None
                         ) -> tuple[str, str, list[dict], str]:
    """Satu langkah streaming OpenAI-compatible. Kembalikan (teks, pikir, calls, err)."""
    import providers as _pv
    if prov and _pv.detect_kind(prov) == "responses":
        return await _stream_generic("responses", prov, model, session, emit, tools)
    usage_box = session.__dict__.setdefault("_usage", {"in": 0, "out": 0})
    text = ""
    think = ""
    calls: dict[int, dict] = {}
    kwargs: dict[str, Any] = {
        "model": model,
        "messages": [{"role": "system", "content": build_system_prompt(session)}] + session.messages,
        "tools": tools,
        "stream": True,
        "stream_options": {"include_usage": True},
    }
    if session.temperature is not None:
        kwargs["temperature"] = float(session.temperature)
    try:
        try:
            stream = await client.chat.completions.create(**kwargs)
        except Exception as e:  # noqa: BLE001
            # provider yang menolak stream_options -> ulangi tanpa itu
            if "stream_options" in str(e) or "unrecognized" in str(e).lower():
                kwargs.pop("stream_options", None)
                stream = await client.chat.completions.create(**kwargs)
            else:
                raise
    except Exception as e:  # noqa: BLE001
        return "", "", [], f"{type(e).__name__}: {e}"
    try:
        async for ch in stream:
            u = getattr(ch, "usage", None)
            if u is not None:
                usage_box["in"] += int(getattr(u, "prompt_tokens", 0) or 0)
                usage_box["out"] += int(getattr(u, "completion_tokens", 0) or 0)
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
    except Exception as e:  # noqa: BLE001
        return text, think, [], f"streaming gagal: {type(e).__name__}: {e}"
    return text, think, _parse_tool_calls(calls), ""


async def _stream_generic(kind: str, prov: dict, model: str, session: Session, emit,
                          tools: list[dict]) -> tuple[str, str, list[dict], str]:
    """Satu langkah streaming untuk Anthropic/Gemini lewat providers.stream()."""
    import providers
    text = ""
    think = ""
    calls: list[dict] = []
    err = ""
    usage_box = session.__dict__.setdefault("_usage", {"in": 0, "out": 0})
    async for ev in providers.stream(prov, session.messages,
                                     build_system_prompt(session), tools, model):
        t = ev.get("type")
        if t == "usage":
            usage_box["in"] += int(ev.get("in") or 0)
            usage_box["out"] += int(ev.get("out") or 0)
        elif t == "delta":
            text += ev.get("text") or ""
            await emit({"type": "delta", "text": ev.get("text") or ""})
        elif t == "thinking":
            think += ev.get("text") or ""
            await emit({"type": "thinking", "text": ev.get("text") or ""})
        elif t == "tool_calls":
            calls.extend(ev.get("calls") or [])
        elif t == "error":
            err = ev.get("message") or "kesalahan provider"
    return text, think, calls, err


async def run_turn(client, model: str, session: Session,
                   emit: Callable[[dict], Awaitable[None]],
                   approvals: Approvals,
                   prov: dict | None = None,
                   extra_tools: list[dict] | None = None) -> None:
    """Satu giliran user: streaming, eksekusi tool, ulang sampai selesai.

    Tanpa batas langkah: loop berjalan sampai model berhenti memanggil tool.
    Bila MAX_STEPS > 0 (lewat env), loop tetap dibatasi sejumlah itu.
    Bila MAX_TURN_MINUTES > 0, ada pengaman wall-clock.

    prov: config provider (base_url, api_key, kind). Kalau kind = anthropic
    atau gemini, streaming memakai adaptor providers.py; selain itu AsyncOpenAI.
    extra_tools: skema tambahan (mis. tool MCP) yang digabung ke daftar tool.
    """
    import providers
    t0 = time.time()
    step = 0
    deadline = (t0 + MAX_TURN_MINUTES * 60) if MAX_TURN_MINUTES else 0.0
    tools = list(TOOLS) + list(extra_tools or [])
    prov = prov or {}
    kind = providers.detect_kind(prov) if prov else "openai"
    while True:
        step += 1
        if MAX_STEPS and step > MAX_STEPS:
            await emit({"type": "error",
                        "message": f"Batas langkah ({MAX_STEPS}) tercapai."})
            break
        if deadline and time.time() > deadline:
            await emit({"type": "error",
                        "message": f"Batas waktu ({MAX_TURN_MINUTES:g} menit) tercapai."})
            break

        if kind in ("openai", "responses"):
            text, think, calls, err = await _stream_openai(client, model, session, emit,
                                                           tools, prov)
        else:
            text, think, calls, err = await _stream_generic(kind, prov, model, session, emit, tools)
        if err:
            await emit({"type": "error", "message": err})
            return

        assistant: dict[str, Any] = {"role": "assistant", "content": text or ""}
        if calls:
            assistant["tool_calls"] = [
                {"id": c["id"] or f"call_{i}", "type": "function",
                 "function": {"name": c["name"], "arguments": c["args"] or "{}"}}
                for i, c in enumerate(calls)
            ]
        session.messages.append(assistant)

        if not calls:
            ub = session.__dict__.get("_usage") or {"in": 0, "out": 0}
            await emit({"type": "done", "steps": step, "elapsed": round(time.time() - t0, 1),
                        "model": model, "workdir": session.workdir,
                        "tokens": {"in": ub["in"], "out": ub["out"],
                                   "total": ub["in"] + ub["out"]}})
            session.__dict__["_usage"] = {"in": 0, "out": 0}
            return

        for i, c in enumerate(calls):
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
            elif name.startswith("mcp__"):
                out = await call_mcp_tool(name, args)
            elif name == "phone":
                from device import BRIDGE
                action = str(args.get("action") or "")
                # Preset Termux hanya butuh sebagian argumen; kirim yang relevan.
                if action.startswith("termux:"):
                    send = {"action": action}
                    for k in ("text", "timeout_ms"):
                        if args.get(k) is not None:
                            send[k] = args[k]
                else:
                    send = args
                out = await BRIDGE.run(action, send)
            else:
                out = await run_tool_async(session, name, c["args"])
            await emit({"type": "tool_result", "id": call_id, "name": name,
                        "output": cut(out, 4000), "ok": not out.startswith(("ERROR", "DITOLAK"))})
            session.messages.append({"role": "tool", "tool_call_id": call_id,
                                     "name": name, "content": cut(out)})

            if name == "cd" and out.startswith("OK"):
                await emit({"type": "workdir", "path": session.workdir})

    await emit({"type": "done", "steps": step, "elapsed": round(time.time() - t0, 1),
                "model": model, "workdir": session.workdir,
                "notice": "Giliran dihentikan oleh pengaman (batas langkah/waktu)."})


async def call_mcp_tool(name: str, args: dict) -> str:
    """Jalankan tool MCP bernama mcp__<server>__<tool> lewat mcp.REGISTRY."""
    import mcp
    parts = name.split("__", 2)
    if len(parts) != 3:
        return f"ERROR: nama tool MCP tidak dikenal: {name}"
    return await mcp.REGISTRY.call_tool(parts[1], parts[2], args)


def risk_of_tool(name: str, args: dict) -> str:
    """Risiko termasuk tool MCP (tool MCP dianggap medium sampai user izinkan)."""
    if name.startswith("mcp__"):
        return "medium"
    return risk_of(name, args)
