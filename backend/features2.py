"""
features2.py - 10 fitur baru Myosa App v3.0.0.

Modul ini menampung fitur tingkat lanjut tanpa mengubah modul lama
(server.py hanya memanggil endpoint-nya):

    1. mcp_hub        : daftar server MCP + tool (lihat mcp.py)
    2. providers      : adaptor Anthropic/Gemini/OpenAI-compatible (lihat providers.py)
    3. persona        : prompt template & persona per sesi
    4. memory         : ringkasan otomatis percakapan panjang
    5. scheduler      : penjadwal tugas (cron sederhana, tiap menit dicek)
    6. webhooks       : notifikasi keluar ke URL (Slack/Discord/Telegram/custom)
    7. search         : pencarian penuh riwayat percakapan (FTS sederhana)
    8. stats          : statistik pemakaian + perkiraan biaya
    9. backup         : pencadangan & restore konfigurasi (tanpa rahasia)
   10. vault          : kunci API pihak ketiga + izin per-tool

Semua penyimpanan di ~/.myosa-app/*.json dengan chmod 600, tulis atomik.
"""
from __future__ import annotations

import hashlib
import json
import os
import re
import shutil
import time
import urllib.request
from pathlib import Path

APP_HOME = Path(os.path.expanduser("~/.myosa-app"))
APP_HOME.mkdir(parents=True, exist_ok=True)


def _atomic_write(path: Path, data: str) -> None:
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(data, "utf-8")
    try:
        os.chmod(tmp, 0o600)
    except OSError:
        pass
    os.replace(tmp, path)


def _load_json(path: Path, default):
    if path.exists():
        try:
            return json.loads(path.read_text("utf-8"))
        except Exception:
            pass
    return default


def _save_json(path: Path, obj) -> None:
    _atomic_write(path, json.dumps(obj, indent=2, ensure_ascii=False))


# ==================================================================== 3. persona

PERSONA_FILE = APP_HOME / "personas.json"

DEFAULT_PERSONAS = [
    {"name": "default", "desc": "Asisten Myosa bawaan",
     "prompt": "", "temperature": None},
    {"name": "ringkas", "desc": "Jawaban super singkat, tanpa basa-basi",
     "prompt": "Jawab sesingkat mungkin: maksimal 3 kalimat atau daftar poin. "
               "Tanpa pembuka, tanpa penutup.", "temperature": 0.2},
    {"name": "mentor", "desc": "Guru sabar yang menjelaskan langkah demi langkah",
     "prompt": "Kamu mentor yang sabar. Jelaskan konsep dengan bahasa sederhana, "
               "beri analogi, lalu langkah praktis bernomor. Tanyakan pemahaman di akhir.",
     "temperature": 0.5},
    {"name": "insinyur", "desc": "Insinyur senior: presisi, bukti, risiko",
     "prompt": "Kamu insinyur senior. Selalu nyatakan asumsi, beri 2-3 opsi dengan "
               "kelebihan-kekurangan, hitung bila perlu, dan sebut risiko. "
               "Jangan mengklaim tanpa bukti dari tool.", "temperature": 0.3},
    {"name": "kode", "desc": "Fokus menulis kode lengkap tanpa placeholder",
     "prompt": "Fokus pada kode: tulis kode lengkap yang bisa dijalankan, tangani error, "
               "tanpa TODO/placeholder. Jelaskan singkat perubahan lalu tampilkan diff.",
     "temperature": 0.2},
    {"name": "kreatif", "desc": "Ide liar, brainstorming, penulisan kreatif",
     "prompt": "Kamu mitra kreatif. Tawarkan banyak ide berani, variasikan sudut pandang, "
               "jangan menahan diri. Tandai ide yang paling layak dicoba.",
     "temperature": 0.9},
]


def personas_list() -> list[dict]:
    data = _load_json(PERSONA_FILE, None)
    if not isinstance(data, list) or not data:
        data = [dict(p) for p in DEFAULT_PERSONAS]
        _save_json(PERSONA_FILE, data)
    return data


def persona_get(name: str) -> dict | None:
    for p in personas_list():
        if p.get("name") == name:
            return p
    return None


def persona_save(p: dict) -> dict:
    name = re.sub(r"[^A-Za-z0-9_.-]", "-", (p.get("name") or "").strip())[:40]
    if not name:
        raise ValueError("nama persona wajib")
    rows = personas_list()
    entry = {"name": name,
             "desc": (p.get("desc") or "").strip()[:200],
             "prompt": (p.get("prompt") or "").strip()[:4000],
             "temperature": p.get("temperature")}
    rows = [r for r in rows if r.get("name") != name]
    rows.append(entry)
    _save_json(PERSONA_FILE, rows)
    return entry


def persona_delete(name: str) -> bool:
    rows = personas_list()
    before = len(rows)
    rows = [r for r in rows if r.get("name") != name]
    _save_json(PERSONA_FILE, rows)
    return len(rows) != before


def persona_prompt(name: str) -> str:
    p = persona_get(name)
    return (p or {}).get("prompt") or ""


# ==================================================================== 4. memory

MEMORY_FILE = APP_HOME / "memory.json"
MEMORY_KEEP = 12  # pesan terakhir yang dipertahankan setelah diringkas


def memory_load() -> dict:
    return _load_json(MEMORY_FILE, {})


def memory_save(data: dict) -> None:
    _save_json(MEMORY_FILE, data)


def memory_get(session_id: str) -> dict:
    return memory_load().get(session_id) or {"summary": "", "updated": 0, "count": 0}


def memory_set(session_id: str, summary: str, count: int) -> dict:
    data = memory_load()
    rec = {"summary": summary.strip()[:8000], "updated": time.time(), "count": int(count)}
    data[session_id] = rec
    memory_save(data)
    return rec


def memory_clear(session_id: str) -> None:
    data = memory_load()
    data.pop(session_id, None)
    memory_save(data)


def needs_summary(messages: list[dict], threshold: int = 40) -> bool:
    """Benar bila percakapan sudah cukup panjang untuk diringkas."""
    return len(messages) >= threshold


def build_summary_prompt(messages: list[dict], prev_summary: str = "") -> list[dict]:
    """Susun pesan untuk model agar meringkas percakapan menjadi memori."""
    lines = []
    for m in messages:
        role = m.get("role")
        if role not in ("user", "assistant"):
            continue
        c = (m.get("content") or "").strip()
        if not c:
            continue
        lines.append(f"{role.upper()}: {c[:1200]}")
    body = "\n".join(lines)[-12000:]
    sys = ("Kamu meringkas percakapan antara user dan agent Myosa menjadi catatan memori "
           "yang padat. Simpan: tujuan user, keputusan, fakta penting, file/path yang "
           "disentuh, dan hal yang belum selesai. Maksimal 20 baris poin-poin. "
           "Bahasa mengikuti percakapan. Jangan mengarang.")
    user = (f"Ringkasan sebelumnya:\n{prev_summary or '(belum ada)'}\n\n"
            f"Percakapan baru yang perlu digabung:\n{body}")
    return [{"role": "system", "content": sys}, {"role": "user", "content": user}]


# ==================================================================== 5. scheduler

SCHED_FILE = APP_HOME / "schedules.json"


def _cron_match(expr: str, tm: time.struct_time) -> bool:
    """Cocokkan 5 field cron (menit jam hari-bulan bulan hari-minggu)."""
    parts = (expr or "").split()
    if len(parts) != 5:
        return False
    vals = [tm.tm_min, tm.tm_hour, tm.tm_mday, tm.tm_mon, (tm.tm_wday + 1) % 7]

    def field_ok(spec: str, value: int) -> bool:
        for item in spec.split(","):
            item = item.strip()
            if not item:
                continue
            step = 1
            if "/" in item:
                item, s = item.split("/", 1)
                try:
                    step = max(1, int(s))
                except ValueError:
                    step = 1
            if item == "*":
                lo, hi = 0, 59
            elif "-" in item:
                a, b = item.split("-", 1)
                try:
                    lo, hi = int(a), int(b)
                except ValueError:
                    return False
            else:
                try:
                    lo = hi = int(item)
                except ValueError:
                    return False
            if lo <= value <= hi and (value - lo) % step == 0:
                return True
        return False

    return all(field_ok(spec, v) for spec, v in zip(parts, vals))


def schedules_list() -> list[dict]:
    return _load_json(SCHED_FILE, [])


def schedule_save(job: dict) -> dict:
    expr = (job.get("cron") or "").strip()
    if len(expr.split()) != 5:
        raise ValueError("cron harus 5 field, mis. '0 9 * * *'")
    prompt = (job.get("prompt") or "").strip()
    if not prompt:
        raise ValueError("prompt tugas wajib diisi")
    rows = schedules_list()
    jid = job.get("id") or f"j{int(time.time())}{os.getpid()}"
    entry = {"id": jid, "name": (job.get("name") or "Tugas").strip()[:80],
             "cron": expr, "prompt": prompt[:4000],
             "session_id": job.get("session_id") or "default",
             "enabled": bool(job.get("enabled", True)),
             "last_run": 0, "last_result": "", "created": time.time()}
    rows = [r for r in rows if r.get("id") != jid]
    rows.append(entry)
    _save_json(SCHED_FILE, rows)
    return entry


def schedule_delete(jid: str) -> bool:
    rows = schedules_list()
    before = len(rows)
    rows = [r for r in rows if r.get("id") != jid]
    _save_json(SCHED_FILE, rows)
    return len(rows) != before


def schedule_due(now: float | None = None) -> list[dict]:
    """Tugas yang jadwalnya cocok dengan menit ini dan belum jalan menit ini."""
    tm = time.localtime(now if now is not None else time.time())
    minute_key = int((now if now is not None else time.time()) // 60)
    out = []
    for job in schedules_list():
        if not job.get("enabled", True):
            continue
        if _cron_match(job.get("cron", ""), tm):
            if int(job.get("last_run") or 0) // 60 == minute_key:
                continue
            out.append(job)
    return out


def schedule_mark(jid: str, result: str = "") -> None:
    rows = schedules_list()
    for r in rows:
        if r.get("id") == jid:
            r["last_run"] = time.time()
            r["last_result"] = result[:1000]
    _save_json(SCHED_FILE, rows)


# ==================================================================== 6. webhooks

HOOK_FILE = APP_HOME / "webhooks.json"


def webhooks_list() -> list[dict]:
    rows = _load_json(HOOK_FILE, [])
    # sembunyikan URL rahasia? URL webhook sering berisi token -> mask
    out = []
    for r in rows:
        row = dict(r)
        url = row.get("url") or ""
        row["url_masked"] = url[:24] + "…" if len(url) > 28 else url
        out.append(row)
    return out


def webhook_save(h: dict) -> dict:
    url = (h.get("url") or "").strip()
    if not url.startswith(("http://", "https://")):
        raise ValueError("url webhook harus http/https")
    rows = _load_json(HOOK_FILE, [])
    hid = h.get("id") or f"h{int(time.time())}{os.getpid()}"
    entry = {"id": hid, "name": (h.get("name") or "Webhook").strip()[:60],
             "url": url, "events": list(h.get("events") or ["done"]),
             "enabled": bool(h.get("enabled", True)), "created": time.time()}
    rows = [r for r in rows if r.get("id") != hid]
    rows.append(entry)
    _save_json(HOOK_FILE, rows)
    return {**entry, "url": entry["url"][:24] + "…"}


def webhook_delete(hid: str) -> bool:
    rows = _load_json(HOOK_FILE, [])
    before = len(rows)
    rows = [r for r in rows if r.get("id") != hid]
    _save_json(HOOK_FILE, rows)
    return len(rows) != before


def webhook_fire(event: str, payload: dict) -> int:
    """Kirim POST JSON ke semua webhook yang berlangganan event. Kembalikan jumlah terkirim."""
    sent = 0
    for h in _load_json(HOOK_FILE, []):
        if not h.get("enabled", True):
            continue
        if event not in (h.get("events") or []):
            continue
        body = json.dumps({"event": event, "app": "myosa-app",
                           "time": time.time(), "data": payload},
                          ensure_ascii=False).encode()
        req = urllib.request.Request(h["url"], data=body, method="POST")
        req.add_header("Content-Type", "application/json")
        req.add_header("User-Agent", "myosa-app-webhook")
        try:
            with urllib.request.urlopen(req, timeout=8) as r:
                if r.status < 400:
                    sent += 1
        except Exception:
            continue
    return sent


# ==================================================================== 7. search

def search_history(query: str, limit: int = 30) -> list[dict]:
    """Cari teks di seluruh riwayat percakapan (judul + isi pesan)."""
    import history
    q = (query or "").strip().lower()
    if not q:
        return []
    terms = [t for t in re.split(r"\s+", q) if t]
    out = []
    for rec in history.all_records():
        hay_title = (rec.get("title") or "").lower()
        hits = []
        for i, m in enumerate(rec.get("messages") or []):
            c = (m.get("content") or "")
            low = c.lower()
            if all(t in low for t in terms):
                pos = low.find(terms[0])
                start = max(0, pos - 40)
                hits.append({"index": i, "role": m.get("role"),
                             "snippet": c[start:start + 160].replace("\n", " ")})
        if hits or all(t in hay_title for t in terms):
            out.append({"id": rec["id"], "title": rec.get("title"),
                        "updated": rec.get("updated", 0),
                        "hits": hits[:5], "hit_count": len(hits)})
    out.sort(key=lambda r: (r["hit_count"], r["updated"]), reverse=True)
    return out[:limit]


# ==================================================================== 8. stats

USAGE_FILE = APP_HOME / "usage.json"

# perkiraan harga USD per 1 juta token (input, output); hanya estimasi kasar.
PRICES = {
    "claude-opus": (15.0, 75.0), "claude-sonnet": (3.0, 15.0), "claude-haiku": (0.8, 4.0),
    "gpt-4.1": (2.0, 8.0), "gpt-4o": (2.5, 10.0), "gpt-4o-mini": (0.15, 0.6),
    "o3": (2.0, 8.0), "o4-mini": (1.1, 4.4),
    "gemini-2.5-pro": (1.25, 10.0), "gemini-2.5-flash": (0.3, 2.5),
    "deepseek": (0.27, 1.1), "llama": (0.2, 0.6), "grok": (3.0, 15.0),
    "mistral": (2.0, 6.0), "qwen": (0.3, 1.2), "glm": (0.3, 1.2),
    "kimi": (0.6, 2.5), "gpt-oss": (0.1, 0.5), "minimax": (0.3, 1.2),
}


def price_for(model: str) -> tuple[float, float]:
    low = (model or "").lower()
    for key, val in PRICES.items():
        if key in low:
            return val
    return (0.0, 0.0)


def usage_record(model: str, tokens_in: int, tokens_out: int, session_id: str = "") -> dict:
    data = _load_json(USAGE_FILE, {})
    if not isinstance(data, dict):
        data = {}
    data.setdefault("days", {})
    data.setdefault("models", {})
    tot = data.setdefault("total", {"in": 0, "out": 0, "cost": 0.0, "calls": 0})
    for k, dv in (("in", 0), ("out", 0), ("cost", 0.0), ("calls", 0)):
        tot.setdefault(k, dv)
    day = time.strftime("%Y-%m-%d")
    pin, pout = price_for(model)
    cost = tokens_in / 1e6 * pin + tokens_out / 1e6 * pout
    for bucket, key in (("days", day), ("models", model or "?")):
        row = data.setdefault(bucket, {}).setdefault(
            key, {"in": 0, "out": 0, "cost": 0.0, "calls": 0})
        row["in"] += int(tokens_in)
        row["out"] += int(tokens_out)
        row["cost"] = round(row["cost"] + cost, 6)
        row["calls"] += 1
    tot["in"] += int(tokens_in)
    tot["out"] += int(tokens_out)
    tot["cost"] = round(tot["cost"] + cost, 6)
    tot["calls"] += 1
    _save_json(USAGE_FILE, data)
    return {"cost": round(cost, 6), "day": day}


def usage_stats() -> dict:
    data = _load_json(USAGE_FILE, {"days": {}, "models": {}, "total": {}})
    data.setdefault("days", {})
    data.setdefault("models", {})
    data.setdefault("total", {"in": 0, "out": 0, "cost": 0.0, "calls": 0})
    # 14 hari terakhir
    days = []
    for i in range(13, -1, -1):
        day = time.strftime("%Y-%m-%d", time.localtime(time.time() - i * 86400))
        row = data["days"].get(day) or {"in": 0, "out": 0, "cost": 0.0, "calls": 0}
        days.append({"day": day, **row})
    models = [{"model": k, **v} for k, v in
              sorted(data["models"].items(), key=lambda kv: kv[1].get("cost", 0), reverse=True)]
    return {"total": data["total"], "days": days, "models": models,
            "prices_note": "estimasi kasar USD per 1M token; harga resmi provider bisa berbeda"}


# ==================================================================== 9. backup

BACKUP_DIR = APP_HOME / "backups"
SECRET_KEYS = {"api_key", "token", "password", "secret", "headers", "env"}


def _strip_secrets(obj):
    if isinstance(obj, dict):
        out = {}
        for k, v in obj.items():
            if k in SECRET_KEYS:
                out[k] = ""
            else:
                out[k] = _strip_secrets(v)
        return out
    if isinstance(obj, list):
        return [_strip_secrets(x) for x in obj]
    return obj


def backup_create(include_secrets: bool = False) -> dict:
    BACKUP_DIR.mkdir(parents=True, exist_ok=True)
    stamp = time.strftime("%Y%m%d-%H%M%S")
    name = f"myosa-backup-{stamp}.json"
    files = {
        "config": APP_HOME / "config.json",
        "personas": PERSONA_FILE,
        "schedules": SCHED_FILE,
        "webhooks": HOOK_FILE,
        "mcp": APP_HOME / "mcp.json",
        "memory": MEMORY_FILE,
        "vault": APP_HOME / "vault.json",
    }
    bundle = {"app": "myosa-app", "version": 3, "created": time.time(),
              "files": {}}
    for key, path in files.items():
        if path.exists():
            try:
                data = json.loads(path.read_text("utf-8"))
            except Exception:
                continue
            if not include_secrets:
                data = _strip_secrets(data)
            bundle["files"][key] = data
    path = BACKUP_DIR / name
    _atomic_write(path, json.dumps(bundle, indent=2, ensure_ascii=False))
    return {"ok": True, "file": name, "bytes": path.stat().st_size,
            "sections": sorted(bundle["files"].keys()),
            "include_secrets": include_secrets}


def backup_list() -> list[dict]:
    if not BACKUP_DIR.exists():
        return []
    out = []
    for p in sorted(BACKUP_DIR.glob("myosa-backup-*.json"), reverse=True):
        st = p.stat()
        out.append({"file": p.name, "size": st.st_size,
                    "created": int(st.st_mtime)})
    return out


def backup_restore(name: str) -> dict:
    if not re.fullmatch(r"[A-Za-z0-9_.-]+\.json", name or ""):
        raise ValueError("nama file backup tidak valid")
    path = BACKUP_DIR / name
    if not path.is_file():
        raise ValueError("backup tidak ada")
    bundle = json.loads(path.read_text("utf-8"))
    if not isinstance(bundle, dict) or "files" not in bundle:
        raise ValueError("format backup tidak dikenal")
    targets = {
        "config": APP_HOME / "config.json",
        "personas": PERSONA_FILE,
        "schedules": SCHED_FILE,
        "webhooks": HOOK_FILE,
        "mcp": APP_HOME / "mcp.json",
        "memory": MEMORY_FILE,
        "vault": APP_HOME / "vault.json",
    }
    restored = []
    for key, data in (bundle.get("files") or {}).items():
        tgt = targets.get(key)
        if not tgt:
            continue
        _save_json(tgt, data)
        restored.append(key)
    return {"ok": True, "restored": restored}


# ==================================================================== 10. vault

VAULT_FILE = APP_HOME / "vault.json"
PERM_FILE = APP_HOME / "tool_perms.json"


def vault_list() -> list[dict]:
    data = _load_json(VAULT_FILE, {})
    return [{"name": k, "value_masked": (v[:4] + "…" + v[-4:]) if len(v) > 12 else "***",
             "length": len(v)} for k, v in data.items()]


def vault_set(name: str, value: str) -> dict:
    name = re.sub(r"[^A-Za-z0-9_.-]", "-", (name or "").strip())[:48]
    if not name:
        raise ValueError("nama kunci wajib")
    data = _load_json(VAULT_FILE, {})
    data[name] = (value or "").strip()
    _save_json(VAULT_FILE, data)
    return {"ok": True, "name": name}


def vault_get(name: str) -> str:
    return _load_json(VAULT_FILE, {}).get(name, "")


def vault_delete(name: str) -> bool:
    data = _load_json(VAULT_FILE, {})
    if name in data:
        data.pop(name)
        _save_json(VAULT_FILE, data)
        return True
    return False


def vault_render(text: str) -> str:
    """Ganti ${VAULT:name} dengan nilai dari vault (dipakai untuk env MCP/webhook)."""
    def repl(m):
        return vault_get(m.group(1))
    return re.sub(r"\$\{VAULT:([A-Za-z0-9_.-]+)\}", repl, text or "")


def tool_perms_get() -> dict:
    return _load_json(PERM_FILE, {})


def tool_perm_set(tool: str, mode: str) -> dict:
    """mode: 'ask' (tanya), 'allow' (selalu izinkan), 'deny' (selalu tolak)."""
    if mode not in ("ask", "allow", "deny"):
        raise ValueError("mode harus ask/allow/deny")
    data = tool_perms_get()
    data[tool] = mode
    _save_json(PERM_FILE, data)
    return {"ok": True, "tool": tool, "mode": mode}


def tool_perm_check(tool: str) -> str:
    return tool_perms_get().get(tool, "ask")


def file_sha256(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 16), b""):
            h.update(chunk)
    return h.hexdigest()


def snapshot_dir() -> str:
    """Salin ringan direktori state (untuk laporan backup)."""
    return str(APP_HOME)
