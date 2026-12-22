"""
v820.py — fitur Myosa Backend v3.1.0 / Android v8.2.0.

Semua fungsi di sini memakai DATA NYATA di mesin ini (tidak ada angka karangan):

  * cache     — permintaan cache_stats / cache_clean ke HP (lewat DeviceBridge)
                + ukuran cache server sendiri yang diukur langsung (os.stat).
  * insight   — agregasi nyata usage.json + sesi + lampiran + tugas.
  * template  — CRUD template prompt di ~/.myosa-app/templates.json.
  * search_all— cari di sesi, catatan, lampiran, dan file kerja (isi nyata).
  * snapshot  — buat/daftar/pulihkan salinan data aplikasi (~/.myosa-app),
                tanpa rahasia (token, api key, kredensial) kecuali diminta.
"""
from __future__ import annotations

import json
import os
import re
import shutil
import time
from datetime import datetime, timezone
from pathlib import Path

HOME = Path(os.path.expanduser("~/.myosa-app"))
SESSIONS = HOME / "sessions"
ATTACH = HOME / "attachments"
SNAPDIR = HOME / "snapshots"
TPL_FILE = HOME / "templates.json"
CACHE_HIST = HOME / "cache_history.json"

# Bagian cache server yang diukur (hanya milik Myosa, bukan sistem).
SERVER_CACHE_DIRS = [
    ("sessions", SESSIONS),
    ("attachments", ATTACH),
    ("snapshots", SNAPDIR),
    ("backups", HOME / "backups"),
    ("export", HOME / "export"),
]

# Berkas/rahasia yang tidak ikut snapshot kecuali include_secrets=True.
SECRET_FILES = {"token.txt", "github.json", "oauth.json", "config.json",
                "vault.json", "mcp.json", "webhooks.json", "voice.json",
                "tool_perms.json", "cache_history.json"}

DEFAULT_TEMPLATES = [
    {"id": "tpl-review", "name": "Review kode", "category": "dev",
     "prompt": "Tinjau kode berikut dan sebutkan bug, risiko keamanan, dan saran "
               "perbaikan yang paling penting lebih dulu:\n\n```\n{{kode}}\n```",
     "vars": ["kode"]},
    {"id": "tpl-ringkas", "name": "Ringkas dokumen", "category": "riset",
     "prompt": "Ringkas teks berikut dalam 5 poin utama dan sebutkan 2 hal yang "
               "belum jelas:\n\n{{teks}}",
     "vars": ["teks"]},
    {"id": "tpl-sql", "name": "Bantu SQL", "category": "data",
     "prompt": "Tulis query SQL untuk kebutuhan berikut dan jelaskan indeks yang "
               "perlu dibuat:\n\nKebutuhan: {{kebutuhan}}\nSkema: {{skema}}",
     "vars": ["kebutuhan", "skema"]},
    {"id": "tpl-ops", "name": "Cek layanan", "category": "ops",
     "prompt": "Periksa layanan {{layanan}} di server: status systemd, port yang "
               "listen, dan 20 baris log terakhir. Laporkan temuan lalu saran.",
     "vars": ["layanan"]},
]


# ------------------------------------------------------------------ util

def _now() -> float:
    return time.time()


def _dir_size(path: Path) -> tuple[int, int]:
    """(bytes, files) nyata di disk. Path yang tidak ada = (0, 0)."""
    if not path.exists():
        return 0, 0
    if path.is_file():
        try:
            return path.stat().st_size, 1
        except OSError:
            return 0, 0
    total, files = 0, 0
    for root, _dirs, names in os.walk(path):
        for n in names:
            try:
                total += os.path.getsize(os.path.join(root, n))
                files += 1
            except OSError:
                continue
    return total, files


def _load_json(path: Path, default):
    try:
        return json.loads(path.read_text("utf-8"))
    except Exception:  # noqa: BLE001
        return default


def _save_json(path: Path, obj) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(obj, ensure_ascii=False, indent=2), "utf-8")
    tmp.replace(path)


# ------------------------------------------------------------------ 1. cache

def server_cache_stats() -> dict:
    """Ukuran cache/data Myosa di server, diukur langsung dari disk."""
    parts = []
    total_b = total_f = 0
    for name, path in SERVER_CACHE_DIRS:
        b, f = _dir_size(path)
        parts.append({"name": name, "path": str(path), "bytes": b, "files": f})
        total_b += b
        total_f += f
    return {"ok": True, "total_bytes": total_b, "total_files": total_f,
            "parts": parts, "source": "server"}


def cache_history(limit: int = 20) -> list[dict]:
    rows = _load_json(CACHE_HIST, [])
    if not isinstance(rows, list):
        return []
    return rows[-limit:][::-1]


def cache_record(op: str, res: dict, source: str) -> None:
    rows = _load_json(CACHE_HIST, [])
    if not isinstance(rows, list):
        rows = []
    rows.append({"at": int(_now()), "op": op, "source": source,
                 "ok": bool(res.get("ok")), "total_bytes": res.get("total_bytes"),
                 "freed_bytes": res.get("freed_bytes"),
                 "freed_files": res.get("freed_files")})
    _save_json(CACHE_HIST, rows[-200:])


def _parse_bridge_json(out: str) -> dict:
    """DeviceBridge mengembalikan string; ambil objek JSON-nya bila ada."""
    if not isinstance(out, str):
        return {"ok": False, "error": f"jawaban tak dikenal: {type(out).__name__}"}
    s = out.strip()
    if s.startswith("{"):
        try:
            d = json.loads(s)
            if isinstance(d, dict):
                return d
        except Exception:  # noqa: BLE001
            pass
    if s.startswith("OK"):
        return {"ok": True, "result": s}
    return {"ok": False, "error": s[:400] or "jawaban kosong"}


async def cache_stats_phone(bridge) -> dict:
    """Minta cache_stats ke HP. Kalau HP tidak tersambung -> error jujur."""
    if not bridge.connected:
        return {"ok": False, "source": "phone",
                "error": "HP tidak tersambung. Buka aplikasi Myosa Agent lalu tekan "
                         "'Sambungkan HP' di tab HP."}
    out = await bridge.run("native:cache_stats", {})
    d = _parse_bridge_json(out)
    d["source"] = "phone"
    d.setdefault("parts", [])
    d.setdefault("total_bytes", sum(int(p.get("bytes") or 0)
                                    for p in d["parts"] if isinstance(p, dict)))
    cache_record("cache_stats", d, "phone")
    return d


async def cache_clean_phone(bridge, which: str = "all") -> dict:
    if not bridge.connected:
        return {"ok": False, "source": "phone",
                "error": "HP tidak tersambung. Buka aplikasi Myosa Agent lalu tekan "
                         "'Sambungkan HP' di tab HP."}
    out = await bridge.run("native:cache_clean", {"which": which or "all"})
    d = _parse_bridge_json(out)
    d["source"] = "phone"
    cache_record("cache_clean", d, "phone")
    return d


def cache_clean_server(which: str = "all") -> dict:
    """Bersihkan cache server milik Myosa (bukan data utama).

    Yang boleh dihapus hanya: folder export/ dan backups/ lama.
    sesi, lampiran, dan snapshot TIDAK dihapus (data utama user).
    """
    targets = {"export": HOME / "export", "backups": HOME / "backups"}
    if which not in ("all", "export", "backups"):
        return {"ok": False, "error": "which harus all|export|backups"}
    freed_b = freed_f = 0
    parts = []
    for name, path in targets.items():
        if which != "all" and which != name:
            continue
        b, f = _dir_size(path)
        if path.is_dir():
            for child in path.iterdir():
                try:
                    if child.is_dir():
                        shutil.rmtree(child)
                    else:
                        child.unlink()
                except OSError:
                    continue
        freed_b += b
        freed_f += f
        parts.append({"name": name, "bytes": b, "files": f})
    res = {"ok": True, "freed_bytes": freed_b, "freed_files": freed_f,
           "which": which, "parts": parts, "source": "server",
           "result": f"cache server dibersihkan: {freed_f} berkas, {freed_b} byte"}
    cache_record("cache_clean", res, "server")
    return res


# ------------------------------------------------------------------ 2. insight

def insight() -> dict:
    """Ringkasan nyata pemakaian: usage.json + sesi + lampiran + tugas."""
    usage = _load_json(HOME / "usage.json", {})
    days = usage.get("days") or {}
    models = usage.get("models") or {}
    total = usage.get("total") or {}

    today = datetime.now(timezone.utc).strftime("%Y-%m-%d")
    day_rows = sorted(days.items())[-14:]
    today_row = days.get(today, {})

    sessions = 0
    messages = 0
    if SESSIONS.is_dir():
        for f in SESSIONS.glob("*.json"):
            sessions += 1
            rec = _load_json(f, {})
            messages += len(rec.get("messages") or []) if isinstance(rec, dict) else 0

    att = _dir_size(ATTACH)
    try:
        import attachments as _att
        att_stats = _att.stats()
    except Exception:  # noqa: BLE001
        att_stats = {"count": 0, "bytes": att[0]}

    tasks_stats: dict = {}
    try:
        import tasks as _tasks
        tasks_stats = _tasks.stats()
    except Exception:  # noqa: BLE001
        tasks_stats = {}

    model_rows = [{"model": k, **(v if isinstance(v, dict) else {})}
                  for k, v in models.items()]
    model_rows.sort(key=lambda r: float(r.get("cost") or 0), reverse=True)

    return {
        "ok": True,
        "generated_at": int(_now()),
        "today": today,
        "usage": {
            "total": total,
            "today": today_row,
            "days": [{"date": d, **(v if isinstance(v, dict) else {})}
                     for d, v in day_rows],
            "models": model_rows,
        },
        "sessions": sessions,
        "messages": messages,
        "attachments": att_stats,
        "storage": server_cache_stats(),
        "tasks": tasks_stats,
        "templates": len(load_templates()),
    }


# ------------------------------------------------------------------ 3. templates

def load_templates() -> list[dict]:
    if not TPL_FILE.exists():
        _save_json(TPL_FILE, DEFAULT_TEMPLATES)
        return list(DEFAULT_TEMPLATES)
    rows = _load_json(TPL_FILE, [])
    return rows if isinstance(rows, list) else []


def save_template(body: dict) -> dict:
    name = str(body.get("name") or "").strip()
    prompt = str(body.get("prompt") or "").strip()
    if not name or not prompt:
        return {"ok": False, "error": "name dan prompt wajib diisi"}
    rows = load_templates()
    tid = str(body.get("id") or "").strip()
    if not tid:
        tid = "tpl-" + re.sub(r"[^a-z0-9]+", "-", name.lower()).strip("-")[:40]
        base, i = tid, 2
        while any(r.get("id") == tid for r in rows):
            tid = f"{base}-{i}"
            i += 1
    vars_ = re.findall(r"\{\{\s*([\w.-]+)\s*\}\}", prompt)
    rec = {"id": tid, "name": name, "category": str(body.get("category") or "umum"),
           "prompt": prompt, "vars": sorted(set(vars_)), "updated_at": int(_now())}
    rows = [r for r in rows if r.get("id") != tid] + [rec]
    _save_json(TPL_FILE, rows)
    return {"ok": True, "template": rec, "count": len(rows)}


def delete_template(tid: str) -> dict:
    rows = load_templates()
    new = [r for r in rows if r.get("id") != tid]
    if len(new) == len(rows):
        return {"ok": False, "error": "template tidak ada"}
    _save_json(TPL_FILE, new)
    return {"ok": True, "deleted": tid, "count": len(new)}


def render_template(tid: str, values: dict) -> dict:
    rows = load_templates()
    tpl = next((r for r in rows if r.get("id") == tid), None)
    if not tpl:
        return {"ok": False, "error": "template tidak ada"}
    text = tpl["prompt"]
    missing = []
    for v in tpl.get("vars") or []:
        if v in (values or {}):
            text = text.replace("{{" + v + "}}", str(values[v]))
            text = re.sub(r"\{\{\s*" + re.escape(v) + r"\s*\}\}", str(values[v]), text)
        else:
            missing.append(v)
    return {"ok": True, "text": text, "missing": missing, "template": tpl}


# ------------------------------------------------------------------ 4. search-all

def search_all(q: str, limit: int = 20) -> dict:
    """Cari di sesi, catatan, lampiran, dan file kerja. Isi nyata."""
    needle = (q or "").strip().lower()
    if not needle:
        return {"ok": False, "error": "kata kunci kosong", "groups": {}}
    groups: dict[str, list[dict]] = {"sessions": [], "notes": [], "attachments": [],
                                     "files": []}

    # sesi
    if SESSIONS.is_dir():
        for f in sorted(SESSIONS.glob("*.json"), key=lambda p: p.stat().st_mtime,
                        reverse=True):
            rec = _load_json(f, {})
            if not isinstance(rec, dict):
                continue
            title = str(rec.get("title") or "")
            hit = None
            if needle in title.lower():
                hit = title
            for m in rec.get("messages") or []:
                c = str(m.get("content") or "")
                if needle in c.lower():
                    i = c.lower().find(needle)
                    hit = c[max(0, i - 60):i + 140].replace("\n", " ")
                    break
            if hit:
                groups["sessions"].append({"id": rec.get("id") or f.stem,
                                           "title": title or f.stem,
                                           "snippet": hit[:220]})
            if len(groups["sessions"]) >= limit:
                break

    # catatan (~/.myosa/notes.md)
    notes = Path(os.path.expanduser("~/.myosa/notes.md"))
    if notes.is_file():
        for line in notes.read_text("utf-8", "replace").splitlines():
            if needle in line.lower():
                groups["notes"].append({"line": line[:240]})
                if len(groups["notes"]) >= limit:
                    break

    # lampiran (meta.json)
    if ATTACH.is_dir():
        for d in ATTACH.iterdir():
            meta = _load_json(d / "meta.json", {}) if d.is_dir() else {}
            blob = json.dumps(meta, ensure_ascii=False).lower()
            if needle in blob:
                groups["attachments"].append({
                    "id": d.name, "name": meta.get("file_name") or d.name,
                    "mime": meta.get("mime_type"), "size": meta.get("file_size")})
            if len(groups["attachments"]) >= limit:
                break

    # file kerja (teks, maks 2 MB, lewati .git dan folder rahasia)
    root = Path(os.path.expanduser("~")).resolve()
    skip = {".git", "node_modules", ".pub-cache", ".gradle", ".cache", "build",
            ".dart-tool", ".android", "keys", ".ssh"}
    scanned = 0
    for cur, dirs, names in os.walk(root):
        dirs[:] = [d for d in dirs if d not in skip and not d.startswith(".myosa")]
        for n in names:
            if scanned > 4000:
                break
            p = Path(cur) / n
            try:
                if p.stat().st_size > 2_000_000:
                    continue
                raw = p.read_bytes()
            except OSError:
                continue
            scanned += 1
            if b"\x00" in raw[:2048]:
                continue
            text = raw.decode("utf-8", "replace")
            i = text.lower().find(needle)
            if i >= 0:
                groups["files"].append({
                    "path": str(p), "snippet": text[max(0, i - 50):i + 130]
                    .replace("\n", " ")})
                if len(groups["files"]) >= limit:
                    break
        if len(groups["files"]) >= limit:
            break

    counts = {k: len(v) for k, v in groups.items()}
    return {"ok": True, "query": q, "counts": counts,
            "total": sum(counts.values()), "groups": groups}


# ------------------------------------------------------------------ 5. snapshot

def _snapshot_meta() -> list[dict]:
    """Daftar snapshot nyata di disk. Folder tanpa meta.json dihitung juga
    (bisa jadi sisa proses yang terhenti) supaya daftar tidak berbohong."""
    if not SNAPDIR.is_dir():
        return []
    out = []
    for d in sorted(SNAPDIR.iterdir(), key=lambda p: p.name, reverse=True):
        if not d.is_dir():
            continue
        meta = _load_json(d / "meta.json", {})
        b, f = _dir_size(d)
        out.append({"name": d.name, "created_at": meta.get("created_at"),
                    "files": meta.get("files", f), "bytes": meta.get("bytes", b),
                    "include_secrets": bool(meta.get("include_secrets")),
                    "note": meta.get("note", ""),
                    "complete": bool(meta)})
    return out


def snapshot_list() -> dict:
    rows = _snapshot_meta()
    return {"ok": True, "count": len(rows), "snapshots": rows,
            "dir": str(SNAPDIR)}


def snapshot_create(note: str = "", include_secrets: bool = False) -> dict:
    SNAPDIR.mkdir(parents=True, exist_ok=True)
    name = "snap-" + datetime.now().strftime("%Y%m%d-%H%M%S")
    dest = SNAPDIR / name
    i = 2
    while dest.exists():
        dest = SNAPDIR / f"{name}-{i}"
        i += 1
    dest.mkdir(parents=True)
    files = total = 0
    for cur, dirs, names in os.walk(HOME):
        rel = Path(cur).relative_to(HOME)
        if rel.parts and rel.parts[0] in ("snapshots", "attachments", "backups"):
            dirs[:] = []
            continue
        (dest / rel).mkdir(parents=True, exist_ok=True)
        for n in names:
            if n in SECRET_FILES and not include_secrets:
                continue
            src = Path(cur) / n
            try:
                shutil.copy2(src, dest / rel / n)
                files += 1
                total += src.stat().st_size
            except OSError:
                continue
    meta = {"name": dest.name, "created_at": int(_now()), "files": files,
            "bytes": total, "include_secrets": include_secrets, "note": note}
    _save_json(dest / "meta.json", meta)
    return {"ok": True, "snapshot": meta}


def snapshot_restore(name: str) -> dict:
    if not re.fullmatch(r"[A-Za-z0-9._-]{1,80}", name or ""):
        return {"ok": False, "error": "nama snapshot tidak valid"}
    src = SNAPDIR / name
    if not src.is_dir():
        return {"ok": False, "error": "snapshot tidak ada"}
    restored = 0
    for cur, _dirs, names in os.walk(src):
        rel = Path(cur).relative_to(src)
        if rel.parts and rel.parts[0] in ("snapshots", "attachments", "backups"):
            continue
        (HOME / rel).mkdir(parents=True, exist_ok=True)
        for n in names:
            if n == "meta.json" and rel == Path("."):
                continue
            try:
                shutil.copy2(Path(cur) / n, HOME / rel / n)
                restored += 1
            except OSError:
                continue
    return {"ok": True, "restored": restored, "snapshot": name}


def snapshot_delete(name: str) -> dict:
    if not re.fullmatch(r"[A-Za-z0-9._-]{1,80}", name or ""):
        return {"ok": False, "error": "nama snapshot tidak valid"}
    src = SNAPDIR / name
    if not src.is_dir():
        return {"ok": False, "error": "snapshot tidak ada"}
    shutil.rmtree(src)
    return {"ok": True, "deleted": name}
