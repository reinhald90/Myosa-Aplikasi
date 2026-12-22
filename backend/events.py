"""
events.py - event ber-ID dan berurutan untuk Myosa Backend V3.0.0.

Setiap kejadian (task, tool, automasi, perangkat) punya:
    id      : unik per event
    seq     : nomor urut global (naik terus, untuk dedup & urutan)
    ts      : waktu epoch
    type    : task.created | task.updated | tool.started | tool.finished | ...
    task_id : opsional, menautkan ke tasks.TASKS

Semua event disimpan ringkas di memori (deque 500) supaya klien yang
terputus bisa "catch-up" lewat `since_seq`.
"""
from __future__ import annotations

import time
import uuid
from collections import deque
from typing import Any

MAX_EVENTS = 500

_seq = 0
_log: deque[dict] = deque(maxlen=MAX_EVENTS)


def next_seq() -> int:
    global _seq
    _seq += 1
    return _seq


def emit(event_type: str, **fields: Any) -> dict:
    """Buat + simpan satu event; kembalikan event tersebut."""
    ev = {
        "id": uuid.uuid4().hex[:12],
        "seq": next_seq(),
        "ts": time.time(),
        "type": event_type,
    }
    ev.update(fields)
    _log.append(ev)
    return ev


def since(seq: int = 0, limit: int = 200) -> list[dict]:
    """Event dengan seq > `seq` (untuk klien yang reconnect)."""
    out = [e for e in _log if e.get("seq", 0) > seq]
    return out[-limit:]


def recent(limit: int = 50) -> list[dict]:
    return list(_log)[-limit:]


def last_seq() -> int:
    return _seq


def stats() -> dict:
    return {"events": len(_log), "last_seq": _seq, "max": MAX_EVENTS}


def clear() -> None:
    _log.clear()
