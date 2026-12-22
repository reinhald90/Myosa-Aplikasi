"""
tasks.py - task store persisten untuk Myosa Backend V3.0.0.

Satu task = satu unit pekerjaan yang bisa dilacak, dibatalkan, dan punya
riwayat event sendiri:

    id, kind (tool|automation|chat|schedule), title, status
    status: queued | running | waiting_approval | completed | failed | cancelled
    args, result, error, created, updated, finished, device_id, events[]

Disimpan di ~/.myosa-app/tasks.json (atomik, maks 200 task terakhir).
Semua perubahan status memancarkan event ke events.py agar klien bisa
mengikuti progres tanpa polling.
"""
from __future__ import annotations

import json
import os
import time
import uuid
from pathlib import Path

import events

HOME = Path(os.path.expanduser("~/.myosa-app"))
FILE = HOME / "tasks.json"
MAX_TASKS = 200

STATUSES = ("queued", "running", "waiting_approval", "completed", "failed", "cancelled")


def _load() -> list[dict]:
    if FILE.exists():
        try:
            data = json.loads(FILE.read_text("utf-8"))
            if isinstance(data, list):
                return data
        except Exception:
            pass
    return []


def _save(rows: list[dict]) -> None:
    tmp = FILE.with_suffix(".tmp")
    tmp.write_text(json.dumps(rows[-MAX_TASKS:], indent=2, ensure_ascii=False), "utf-8")
    try:
        os.chmod(tmp, 0o600)
    except OSError:
        pass
    os.replace(tmp, FILE)


def create(kind: str, title: str, args: dict | None = None,
           device_id: str = "", session_id: str = "") -> dict:
    rows = _load()
    task = {
        "id": f"t{uuid.uuid4().hex[:10]}",
        "kind": kind,
        "title": title[:200],
        "args": args or {},
        "status": "queued",
        "device_id": device_id,
        "session_id": session_id,
        "result": "",
        "error": "",
        "created": time.time(),
        "updated": time.time(),
        "finished": 0,
        "events": [],
    }
    rows.append(task)
    _save(rows)
    events.emit("task.created", task_id=task["id"], kind=kind, title=task["title"])
    return task


def get(tid: str) -> dict | None:
    for t in _load():
        if t["id"] == tid:
            return t
    return None


def update(tid: str, **fields) -> dict | None:
    rows = _load()
    for t in rows:
        if t["id"] == tid:
            if "status" in fields and fields["status"] not in STATUSES:
                raise ValueError(f"status tidak dikenal: {fields['status']}")
            t.update(fields)
            t["updated"] = time.time()
            if fields.get("status") in ("completed", "failed", "cancelled"):
                t["finished"] = time.time()
            _save(rows)
            events.emit("task.updated", task_id=tid, status=t["status"],
                        title=t.get("title", ""))
            return t
    return None


def add_event(tid: str, label: str, status: str = "running", detail: str = "") -> dict | None:
    """Tambah satu langkah progres (mis. 'Importing image 1 of 3')."""
    rows = _load()
    for t in rows:
        if t["id"] == tid:
            step = {"ts": time.time(), "label": label[:200], "status": status,
                    "detail": detail[:400]}
            t.setdefault("events", []).append(step)
            if len(t["events"]) > 100:
                t["events"] = t["events"][-100:]
            t["updated"] = time.time()
            _save(rows)
            events.emit("task.step", task_id=tid, label=step["label"],
                        status=status, detail=step["detail"])
            return t
    return None


def cancel(tid: str) -> dict | None:
    t = get(tid)
    if not t:
        return None
    if t["status"] in ("completed", "failed", "cancelled"):
        return t
    return update(tid, status="cancelled", error="dibatalkan user")


def list_tasks(status: str = "", limit: int = 50) -> list[dict]:
    rows = _load()
    if status:
        rows = [t for t in rows if t.get("status") == status]
    rows.sort(key=lambda t: t.get("updated", 0), reverse=True)
    return rows[:limit]


def stats() -> dict:
    rows = _load()
    out = {s: 0 for s in STATUSES}
    for t in rows:
        out[t.get("status", "queued")] = out.get(t.get("status", "queued"), 0) + 1
    out["total"] = len(rows)
    out["active"] = out.get("running", 0) + out.get("queued", 0) + out.get("waiting_approval", 0)
    return out
