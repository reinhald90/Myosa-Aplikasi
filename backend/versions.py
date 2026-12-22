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

BACKEND_VERSION = "3.3.0"
API_VERSION = "v3"
ENGINE_VERSION = 2
APP_VERSION = "8.4.0"
AGENT_VERSION = "7.1.0"
RELEASE_NAME = "Myosa Backend V3.3.0"

CHANGELOG = [
    {
        "version": "3.3.0",
        "date": "2026-12-22",
        "title": "Myosa Backend V3.3.0 + Android v8.4.0 — Token, TTS, Bagikan, Splash",
        "notes": [
            "engine.py: event done membawa tokens {in,out,total} nyata dari provider (stream_options include_usage; fallback bila provider menolak)",
            "providers.py: usage dilaporkan untuk OpenAI-compatible, Anthropic, Gemini, Responses",
            "server.py: usage_record memakai token nyata dari provider (bukan perkiraan) bila tersedia",
            "Android v8.4.0: indikator token di bawah output tool (dekat Salin/Bagikan), ringkasan giliran + token",
            "Android v8.4.0: TTS diperbaiki (satu TextToSpeech, applicationContext, main thread, reply idempoten, timeout, pesan galat jelas)",
            "Android v8.4.0: Bagikan diperbaiki (share sheet via channel myosa/device + fallback native:share, cek target, error jelas)",
            "Android v8.4.0: SplashScreen baru (logo berdenyut halus, bar progres bergerak, versi build)",
        ],
    },
    {
        "version": "3.2.0",
        "date": "2026-12-22",
        "title": "Myosa Backend V3.2.0 + Android v8.3.0 — Deep Research, Perpustakaan Pengetahuan, Bandingkan Model",
        "notes": [
            "riset.py: Deep Research bertahap (sub-pertanyaan -> cari web nyata via Chromium -> baca -> petakan temuan -> laporan Markdown + sitasi [n]), status dipantau",
            "riset.py: Perpustakaan Pengetahuan dengan indeks BM25 nyata (ingest teks/file/sesi, cari dengan skor, hapus)",
            "riset.py: Bandingkan Model — satu prompt ke 2-4 model paralel lewat provider, waktu & galat nyata",
            "endpoint: /api/research, /api/knowledge, /api/knowledge/search, /api/compare",
            "tool agent: research, knowledge_add, knowledge_search, compare_models",
            "Android v8.3.0: layar Deep Research, Pengetahuan, Bandingkan Model",
        ],
    },
    {
        "version": "3.1.0",
        "date": "2026-12-22",
        "title": "Myosa Backend V3.1.0 + Android v8.2.0 — cache nyata, insight, template, snapshot, browser web",
        "notes": [
            "browser.py: pencarian web dengan Chromium sungguhan (Playwright) — mesin Yahoo, cadangan Bing & Marginalia; baca halaman hasil render JS",
            "chatplus.web_search memakai browser dulu (field engine=browser:yahoo), jatuh ke HTTP bila browser gagal",
            "v820.py: /api/cache (cache_stats & cache_clean HP + server), /api/insight, /api/templates (CRUD + render), /api/search-all, /api/snapshot (buat/pulihkan/hapus)",
            "MyosaCacheCleaner: bagian kosong diberi alasan nyata, pilihan bagian (which) benar-benar dihormati",
            "Android v8.2.0: layar Cache, Insight, Template, Pencarian Global, Snapshot, Browser Web; cache_stats lewat Pigeon juga didukung",
        ],
    },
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
