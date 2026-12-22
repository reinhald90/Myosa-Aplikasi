"""
versions.py - satu sumber kebenaran untuk semua nomor versi Myosa.

Versi sengaja DIPISAH (tidak satu angka untuk semuanya):

    BACKEND_VERSION   : rilis backend FastAPI (3.0.0)
    API_VERSION       : kontrak REST/WS (v3)
    ENGINE_VERSION    : versi loop agent (2)
    APP_VERSION       : versi aplikasi Android yang cocok (7.0.0)
    AGENT_VERSION     : versi Myosa Agent CLI (7.1.0, repo Myosa-Agent)

Dipakai oleh /health, /api/info, log startup, dan uji.
"""
from __future__ import annotations

BACKEND_VERSION = "3.0.0"
API_VERSION = "v3"
ENGINE_VERSION = 2
APP_VERSION = "7.0.0"
AGENT_VERSION = "7.1.0"
RELEASE_NAME = "Myosa Backend V3.0.0"

CHANGELOG = [
    {
        "version": "3.0.0",
        "date": "2026-12-22",
        "title": "Myosa Backend V3.0.0 — Complete Major Upgrade",
        "notes": [
            "versions.py: versi backend/API/engine/app terpisah + /api/info lengkap",
            "events.py: event task/tool/automation ber-ID dan berurutan (seq)",
            "tasks.py: task store persisten, cancel, riwayat, statistik",
            "device.py: multi-device, heartbeat, dedup request",
            "tools_v3.py: tabel kanonik device.*/apps.*/automation.*/media.*",
            "endpoint baru: /api/tasks, /api/devices, /api/automation, /api/workspace",
            "Android v7.0.0: bridge health, alasan izin, task cancel, Phone Control redesign",
        ],
    },
]


def info() -> dict:
    return {
        "backend": BACKEND_VERSION,
        "api": API_VERSION,
        "engine": ENGINE_VERSION,
        "app": APP_VERSION,
        "agent": AGENT_VERSION,
        "release": RELEASE_NAME,
    }
