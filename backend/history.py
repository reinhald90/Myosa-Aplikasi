"""
history.py — penyimpanan percakapan Myosa yang persisten.

Satu berkas JSON per sesi di ~/.myosa-app/sessions/<id>.json:
    {
      "id": "...", "title": "...", "created": ts, "updated": ts,
      "mode": "dev", "perm": 1, "deep": "normal",
      "messages": [ {"role": "user"|"assistant"|"tool", "content": "...", ...} ]
    }

Judul otomatis diambil dari pesan user pertama (dipotong rapi), bisa diganti.
Semua operasi tahan gagal: kalau berkas rusak, sesi dilewati, bukan crash.
"""
from __future__ import annotations

import json
import os
import re
import time
import uuid

HOME = os.path.expanduser("~/.myosa-app")
DIR = os.path.join(HOME, "sessions")
os.makedirs(DIR, exist_ok=True)

MAX_TITLE = 60


def _path(sid: str) -> str:
    safe = re.sub(r"[^A-Za-z0-9_.-]", "", sid)[:64]
    return os.path.join(DIR, f"{safe}.json")


def new_id() -> str:
    return uuid.uuid4().hex[:12]


def title_from(text: str) -> str:
    t = re.sub(r"\s+", " ", (text or "").strip())
    return (t[:MAX_TITLE] + "…") if len(t) > MAX_TITLE else (t or "Percakapan baru")


def save(rec: dict) -> None:
    """Tulis atomik: tulis ke .tmp lalu rename, supaya tidak pernah setengah jadi."""
    path = _path(rec["id"])
    tmp = path + ".tmp"
    rec["updated"] = time.time()
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(rec, f, ensure_ascii=False)
    os.replace(tmp, path)


def load(sid: str) -> dict | None:
    path = _path(sid)
    if not os.path.isfile(path):
        return None
    try:
        with open(path, "r", encoding="utf-8") as f:
            rec = json.load(f)
        if not isinstance(rec, dict) or "id" not in rec:
            return None
        rec.setdefault("messages", [])
        rec.setdefault("title", "Percakapan")
        return rec
    except (OSError, json.JSONDecodeError):
        return None


def create(sid: str | None = None, mode: str = "dev", perm: int = 1,
           deep: str = "normal") -> dict:
    sid = sid or new_id()
    now = time.time()
    rec = {
        "id": sid, "title": "Percakapan baru", "created": now, "updated": now,
        "mode": mode, "perm": perm, "deep": deep, "messages": [],
    }
    save(rec)
    return rec


def delete(sid: str) -> bool:
    path = _path(sid)
    if os.path.isfile(path):
        try:
            os.remove(path)
            return True
        except OSError:
            return False
    return False


def all_records() -> list[dict]:
    out: list[dict] = []
    try:
        names = os.listdir(DIR)
    except OSError:
        return out
    for name in names:
        if not name.endswith(".json"):
            continue
        rec = load(name[:-5])
        if rec:
            out.append(rec)
    out.sort(key=lambda r: r.get("updated", 0), reverse=True)
    return out


def summary(rec: dict) -> dict:
    msgs = rec.get("messages") or []
    last = ""
    # has_image diperiksa di SEMUA pesan, bukan hanya sampai preview ditemukan.
    has_image = any(m.get("attachments") for m in msgs)
    for m in reversed(msgs):
        c = (m.get("content") or "").strip()
        if c:
            last = c.replace("\n", " ")[:120]
            break
    return {
        "id": rec["id"],
        "title": rec.get("title") or "Percakapan",
        "updated": rec.get("updated", 0),
        "created": rec.get("created", 0),
        "messages": len(msgs),
        "preview": last,
        "mode": rec.get("mode", "dev"),
        "has_image": has_image,
    }


def list_summaries(query: str = "", limit: int = 50) -> list[dict]:
    q = (query or "").strip().lower()
    rows = all_records()
    if q:
        keep = []
        for rec in rows:
            hay = (rec.get("title") or "").lower()
            if q in hay:
                keep.append(rec)
                continue
            for m in rec.get("messages") or []:
                if q in (m.get("content") or "").lower():
                    keep.append(rec)
                    break
        rows = keep
    return [summary(r) for r in rows[:limit]]


def append_messages(sid: str, msgs: list[dict], title_seed: str | None = None) -> dict:
    rec = load(sid) or create(sid)
    rec["messages"] = (rec.get("messages") or []) + msgs
    if title_seed and rec.get("title") in ("Percakapan baru", "Percakapan", ""):
        rec["title"] = title_from(title_seed)
    save(rec)
    return rec


def rename(sid: str, title: str) -> dict | None:
    rec = load(sid)
    if not rec:
        return None
    rec["title"] = title_from(title)
    save(rec)
    return rec


def trim_messages(sid: str, keep: int) -> dict | None:
    rec = load(sid)
    if not rec:
        return None
    msgs = rec.get("messages") or []
    rec["messages"] = msgs[-keep:] if keep > 0 else []
    save(rec)
    return rec
