"""
features.py — kemampuan Myosa tingkat lanjut untuk backend GUI.

Semua fitur mengikuti semantik myosa.py (versi terminal), bukan tiruan:
    * Tingkat izin L0..L3 dengan gerbang yang sama (L0 baca-saja, L3 penuh).
    * Mode kerja dev/eng/ops/cyber/data/riset (MODE_PROMPTS myosa.py).
    * Kedalaman berpikir: normal/dalam/ekstrem (panduan di system prompt).
    * Tim 6 sub-agen: arsitek, peneliti, bangun1, bangun2, penguji, keamanan.
    * Catatan (~/.myosa/notes.md) dan laporan Doctor/health.
"""
from __future__ import annotations

import json
import os
import re
import shutil
import socket
import subprocess
import time
from dataclasses import dataclass, field
from typing import Any

MYOSA_HOME = os.path.expanduser("~/.myosa")
APP_HOME = os.path.expanduser("~/.myosa-app")
NOTES_FILE = os.path.join(MYOSA_HOME, "notes.md")
DOCTOR_FILE = os.path.join(APP_HOME, "doctor.json")

os.makedirs(MYOSA_HOME, exist_ok=True)
os.makedirs(APP_HOME, exist_ok=True)

# ------------------------------------------------------------------ izin L0..L3

PERM_LEVELS = {
    0: ("BACA", "hanya perintah/perkakas baca-saja"),
    1: ("NORMAL", "tanya sebelum perintah yang tidak aman"),
    2: ("LEBAR", "izinkan perubahan tanpa tanya (kecuali aturan keras)"),
    3: ("PENUH", "semua alat termasuk kontrol infrastruktur VPS"),
}

# Aturan keras: selalu diblokir, tidak bisa dibuka lewat izin apa pun.
HARD_RULES = [
    (r"\brm\s+(-[a-zA-Z]*\s+)*(/|/\*|~|\$HOME)\s*$", "hapus root/home"),
    (r"\brm\s+-rf\s+/(\s|$)", "hapus root"),
    (r"\bmkfs(\.\w+)?\b", "memformat disk"),
    (r"\bdd\s+.*of=/dev/(sd|nvme|vd|mmcblk)", "menulis langsung ke disk"),
    (r"\b(shutdown|reboot|halt|poweroff)\b", "mematikan server"),
    (r"\bsystemctl\s+(stop|disable|mask)\s+(ssh|sshd|fail2ban|ufw|networking|network)\b",
     "mematikan SSH/firewall"),
    (r"\bufw\s+(disable|reset)\b", "mengosongkan firewall"),
    (r"\biptables\s+-F\b|\bnft\s+flush\b", "mengosongkan firewall"),
    (r"\buserdel\b|\bpasswd\s+-l\b", "menghapus/mengunci akun"),
    (r"\b(truncate|:>)\s*/var/log/|\bjournalctl\s+--rotate\b.*--vacuum", "menghapus log"),
]

READ_ONLY_CMDS = {
    "ls", "cat", "pwd", "df", "free", "uptime", "whoami", "uname", "date", "ps",
    "du", "head", "tail", "wc", "grep", "find", "stat", "file", "ss", "netstat",
    "systemctl status", "journalctl", "docker ps", "git status", "git log",
}

# Alat yang menyentuh infrastruktur: butuh L3.
INFRA_TOOLS = {"pkg_manage", "service_status", "docker_ps", "block_ip", "unblock_ip"}


def hard_hit(cmd: str) -> str | None:
    for rx, label in HARD_RULES:
        if re.search(rx, cmd):
            return label
    return None


def is_read_only_cmd(cmd: str) -> bool:
    c = cmd.strip()
    if re.search(r"[;&|`$<>]", c):
        return False
    try:
        first = c.split()[0]
    except IndexError:
        return False
    if first not in {"ls", "cat", "pwd", "df", "free", "uptime", "whoami", "uname",
                     "date", "ps", "du", "head", "tail", "wc", "grep", "find",
                     "stat", "file", "ss", "netstat", "journalctl", "top"}:
        return False
    return any(c == r or c.startswith(r + " ") for r in READ_ONLY_CMDS)


# ------------------------------------------------------------------ mode kerja

MODE_PROMPTS = {
    "dev": "",
    "eng": """
## Mode ENGINEERING
- Fokus: desain arsitektur, estimasi, optimasi performa, dokumentasi teknis.
- Untuk keputusan desain: sebutkan kebutuhan, 2-3 opsi, untung/rugi, lalu rekomendasi.
- Ukur sebelum mengoptimasi. Jangan mengklaim peningkatan tanpa angka.
""",
    "ops": """
## Mode OPS (administrator server)
- Fokus: instalasi, konfigurasi layanan, monitoring, troubleshooting, backup.
- Cek kondisi dulu (status, log, resource) sebelum mengubah apa pun.
- Backup file konfigurasi sebelum diedit. Satu perubahan per langkah, lalu verifikasi.
""",
    "cyber": """
## Mode CYBER (keamanan defensif)
- Ruang lingkup: HANYA mesin ini dan host terdaftar. Jangan menyentuh sistem pihak ketiga.
- Mulai dari pemeriksaan READ-ONLY. Ubah konfigurasi hanya setelah menjelaskan dampaknya.
- Temuan dikelompokkan Kritis/Tinggi/Sedang/Rendah, tiap temuan berisi bukti, risiko, perbaikan.
- DILARANG membuat exploit/malware, brute force, atau menyerang target di luar daftar.
- Kalau ada tanda kompromi: laporkan, sarankan isolasi + rotasi kunci, jangan hapus bukti.
""",
    "data": """
## Mode DATA
- Fokus: olah data, SQL, skrip analisis, prototipe pipeline.
- Hitung lewat kode, jangan mengarang angka. Sebutkan sumber data.
""",
    "riset": """
## Mode RISET
- Fokus: cari dan bandingkan sumber, rangkum, tulis dokumen.
- Sebutkan sumber. Bedakan fakta, dugaan, dan ketidaktahuan.
""",
}

MODE_INFO = {
    "dev": "coding & file",
    "eng": "desain sistem & optimasi",
    "ops": "administrasi server",
    "cyber": "audit keamanan defensif",
    "data": "analisis data & SQL",
    "riset": "riset & dokumentasi",
}

DEEP_PROMPTS = {
    "normal": "",
    "dalam": """
## Berpikir DALAM
Sebelum menjawab: rumuskan tujuan akhir, daftar asumsi, verifikasi asumsi lewat tool,
pertimbangkan minimal dua pendekatan, antisipasi tiga kemungkinan gagal.
""",
    "ekstrem": """
## Berpikir EKSTREM
Kerjakan seperti insinyur yang dimintai hasil final:
1. Nyatakan kriteria "selesai" yang bisa diuji.
2. Telusuri kondisi nyata dengan tool sebelum menyimpulkan apa pun.
3. Rancang minimal dua pendekatan, pilih satu dengan alasan tertulis.
4. Uji tiap perubahan, baca keluaran tool, jangan menebak.
5. Cari bukti kegagalan sendiri sebelum bilang berhasil.
6. Laporkan apa yang terbukti, apa yang belum, dan risikonya.
""",
}


# ------------------------------------------------------------------ catatan

def notes_path() -> str:
    return NOTES_FILE


def note_add(text: str) -> str:
    text = text.strip()
    if not text:
        return "ERROR: catatan kosong"
    stamp = time.strftime("%Y-%m-%d %H:%M")
    with open(NOTES_FILE, "a", encoding="utf-8") as f:
        f.write(f"- {stamp} {text}\n")
    return f"OK: catatan disimpan ({len(text)} karakter)"


def note_list(limit: int = 15) -> list[dict]:
    if not os.path.isfile(NOTES_FILE):
        return []
    with open(NOTES_FILE, "r", encoding="utf-8", errors="replace") as f:
        lines = [ln.rstrip() for ln in f if ln.strip()]
    return [{"line": ln} for ln in lines[-limit:]][::-1]


# ------------------------------------------------------------------ doctor

def _run(cmd: str, timeout: int = 12) -> tuple[int, str]:
    try:
        p = subprocess.run(cmd, shell=True, capture_output=True, text=True, timeout=timeout)
        return p.returncode, ((p.stdout or "") + (p.stderr or "")).strip()
    except Exception as e:
        return -1, f"{type(e).__name__}: {e}"


def doctor(cfg: dict) -> dict:
    """Health check nyata: tidak ada nilai karangan, semua dari tool."""
    checks: list[dict] = []

    def add(name: str, ok: bool, detail: str, hint: str = "") -> None:
        checks.append({"name": name, "ok": ok, "detail": detail[:400], "hint": hint})

    # 1. provider
    prov = cfg.get("provider", {})
    key = (prov.get("api_key") or "").strip()
    model = (prov.get("model") or "").strip()
    add("provider key", bool(key), "API key terisi" if key else "API key kosong",
        "" if key else "isi di tab Provider")
    add("model dipilih", bool(model), model or "belum ada model", "" if model else "pilih model")

    # 2. disk & memori (baca nyata)
    rc, out = _run("df -P / | tail -1")
    if rc == 0 and out:
        parts = out.split()
        try:
            use = parts[4]
            add("disk", int(use.rstrip("%")) < 92, f"terpakai {use}", "bersihkan disk")
        except (IndexError, ValueError):
            add("disk", False, out, "")
    rc, out = _run("free -m | awk '/Mem:/{print $3\" \"$2}'")
    if rc == 0 and out:
        try:
            used, total = (int(x) for x in out.split())
            add("memori", used / max(total, 1) < .92, f"{used}/{total} MB", "")
        except ValueError:
            add("memori", False, out, "")

    # 3. layanan backend
    rc, out = _run("systemctl is-active myosa-backend")
    add("backend", out.strip() == "active", out.strip() or "tidak diketahui", "")

    # 4. alat wajib
    for tool in ("git", "python3", "uvicorn"):
        path = shutil.which(tool)
        add(f"alat {tool}", bool(path), path or "tidak ditemukan", "pasang paketnya")

    # 5. port & firewall
    rc, out = _run("ss -ltn | wc -l")
    add("port listen", rc == 0, f"{out.strip()} entri", "")
    rc, out = _run("systemctl is-active fail2ban")
    add("fail2ban", out.strip() == "active", out.strip() or "tidak aktif",
        "aktifkan untuk perlindungan SSH")

    ok = sum(1 for c in checks if c["ok"])
    report = {
        "time": int(time.time()),
        "ok": ok,
        "total": len(checks),
        "checks": checks,
    }
    try:
        with open(DOCTOR_FILE, "w", encoding="utf-8") as f:
            json.dump(report, f, indent=1)
    except OSError:
        pass
    return report


# ------------------------------------------------------------------ tim 6 agen

TEAM_ROLES = ["arsitek", "peneliti", "bangun1", "bangun2", "penguji", "keamanan"]

ROLE_BRIEF = {
    "arsitek": "rancang struktur, file, dan urutan kerja. Tulis RENCANA.md.",
    "peneliti": "cari konteks dan fakta dari repo/server. Tulis CATATAN_RISET.md.",
    "bangun1": "tulis file yang jadi tanggung jawabmu saja. Jangan menyentuh file bangun2.",
    "bangun2": "tulis file yang jadi tanggung jawabmu saja. Jangan menyentuh file bangun1.",
    "penguji": "cari bug, tulis uji yang bisa dijalankan, laporkan temuan konkret.",
    "keamanan": "tinjau keamanan: izin, validasi input, kebocoran rahasia. Tulis LAPORAN_KEAMANAN.md.",
}


@dataclass
class TeamRun:
    tugas: str
    started: float = field(default_factory=time.time)
    selesai: float = 0.0
    hasil: dict[str, str] = field(default_factory=dict)
    error: str = ""


TEAM_HISTORY: list[TeamRun] = []


async def run_team(client, model: str, tugas: str, instruksi: dict[str, str],
                   emit) -> TeamRun:
    """Jalankan 6 peran paralel. Tiap peran hanya membaca + menulis staging."""
    import asyncio

    run = TeamRun(tugas=tugas)
    TEAM_HISTORY.append(run)
    staging = os.path.join(APP_HOME, "team", f"run-{int(run.started)}")
    os.makedirs(staging, exist_ok=True)

    async def one(role: str) -> None:
        brief = ROLE_BRIEF.get(role, "")
        extra = instruksi.get(role, "")
        prompt = (
            f"Kamu sub-agen '{role}' dalam tim Myosa.\nTugas utama: {tugas}\n"
            f"Peranmu: {brief}\n{extra}\n\n"
            f"Kamu HANYA boleh membaca. Hasil kerjamu ditulis sebagai teks laporan "
            f"(bukan mengubah file). Ringkas, konkret, sebut file/fungsi yang relevan."
        )
        await emit({"type": "subagent", "role": role, "state": "start"})
        try:
            r = await client.chat.completions.create(
                model=model,
                messages=[{"role": "system", "content": prompt},
                          {"role": "user", "content": tugas}],
            )
            out = r.choices[0].message.content or ""
        except Exception as e:
            out = f"ERROR: {type(e).__name__}: {e}"
        run.hasil[role] = out
        await emit({"type": "subagent", "role": role, "state": "done",
                    "chars": len(out)})
        try:
            with open(os.path.join(staging, f"{role}.md"), "w", encoding="utf-8") as f:
                f.write(f"# {role}\n\n{out}\n")
        except OSError:
            pass

    await asyncio.gather(*(one(r) for r in TEAM_ROLES))
    run.selesai = time.time()
    return run


# ------------------------------------------------------------------ ekspor chat

def export_chat(session_id: str, messages: list[dict]) -> str:
    """Tulis percakapan ke ~/.myosa-app/export/*.md, kembalikan path."""
    out_dir = os.path.join(APP_HOME, "export")
    os.makedirs(out_dir, exist_ok=True)
    stamp = time.strftime("%Y%m%d-%H%M%S")
    path = os.path.join(out_dir, f"chat-{session_id}-{stamp}.md")
    lines = [f"# Percakapan Myosa ({session_id})", "",
             f"Diekspor: {time.strftime('%Y-%m-%d %H:%M:%S')}", ""]
    for m in messages:
        role = m.get("role", "?")
        content = (m.get("content") or "").strip()
        if role == "tool":
            lines += [f"**tool → {content[:200]}**", ""]
            continue
        if not content:
            continue
        lines += [f"## {role}", "", content, ""]
    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines))
    return path


# ------------------------------------------------------------------ shield

def shield_state() -> dict:
    rc, out = _run("systemctl is-active fail2ban")
    ban_rc, bans = _run("fail2ban-client status sshd | grep -E 'Currently banned' || true")
    ufw_rc, ufw = _run("ufw status | head -1")
    count = 0
    m = re.search(r"Currently banned:\s*(\d+)", bans)
    if m:
        count = int(m.group(1))
    return {
        "fail2ban": out.strip(),
        "banned": count,
        "ufw": ufw.strip(),
    }
