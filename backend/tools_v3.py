"""
tools_v3.py - tabel kanonik tool V3 untuk Myosa Backend V3.0.0.

Satu tempat yang memetakan nama tool agent (device.*, apps.*, automation.*,
media.*) ke aksi perangkat (native:app_*, native:info, aksesibilitas, dst)
sehingga backend dan Android tidak lagi punya dua daftar yang bisa berbeda.

Setiap entri:
    name       : nama tool untuk agent (mis. "apps.open")
    device_op  : aksi yang dikirim ke HP (mis. "native:app_open")
    risk       : low | medium | high
    desc       : penjelasan singkat
    args       : {nama_arg: tipe} untuk validasi ringan

Tabel ini juga dipakai endpoint /api/info → capabilities (nyata, bukan janji).
"""
from __future__ import annotations

TOOLS_V3: dict[str, dict] = {
    # ---- device ----
    "device.info": {"device_op": "native:info", "risk": "low",
                    "desc": "Info perangkat (model, Android, SDK, CPU, RAM, uptime)",
                    "args": {}},
    "device.battery": {"device_op": "native:battery", "risk": "low",
                       "desc": "Status baterai", "args": {}},
    "device.storage": {"device_op": "native:storage", "risk": "low",
                       "desc": "Penyimpanan internal & folder aplikasi", "args": {}},
    "device.network": {"device_op": "native:network", "risk": "low",
                       "desc": "Status jaringan (Wi-Fi/seluler, validasi internet)", "args": {}},
    "device.sensors": {"device_op": "native:sensors", "risk": "low",
                       "desc": "Daftar sensor perangkat", "args": {}},
    "device.camera_info": {"device_op": "native:camera_info", "risk": "low",
                           "desc": "Kamera tersedia + status izin", "args": {}},
    "device.permissions": {"device_op": "native:permissions", "risk": "low",
                           "desc": "Status izin runtime", "args": {}},
    "device.bridge_health": {"device_op": "native:bridge_health", "risk": "low",
                             "desc": "Kesehatan jembatan native (channel, versi)",
                             "args": {}},
    # ---- apps ----
    "apps.list": {"device_op": "native:app_list", "risk": "low",
                  "desc": "Daftar aplikasi yang bisa dibuka",
                  "args": {"query": "string", "limit": "integer"}},
    "apps.info": {"device_op": "native:app_info", "risk": "low",
                  "desc": "Info aplikasi (terpasang, versi, launchable)",
                  "args": {"package": "string"}},
    "apps.open": {"device_op": "native:app_open", "risk": "medium",
                  "desc": "Buka aplikasi",
                  "args": {"package": "string"}},
    "apps.activity": {"device_op": "native:app_activity", "risk": "medium",
                      "desc": "Buka layar (activity) tertentu",
                      "args": {"package": "string", "activity": "string"}},
    "apps.deeplink": {"device_op": "native:app_deeplink", "risk": "medium",
                      "desc": "Buka deep link / URL",
                      "args": {"url": "string", "package": "string"}},
    "apps.share_files": {"device_op": "native:app_share_files", "risk": "medium",
                         "desc": "Bagikan berkas lewat share sheet Android",
                         "args": {"paths": "string", "mime": "string", "text": "string"}},
    # ---- automation ----
    "automation.status": {"device_op": "native:app_automation_status", "risk": "low",
                          "desc": "Status automasi aplikasi", "args": {}},
    "automation.dump": {"device_op": "dump", "risk": "low",
                        "desc": "Dump pohon UI aksesibilitas", "args": {}},
    "automation.find": {"device_op": "find", "risk": "low",
                        "desc": "Cari elemen UI berdasarkan teks",
                        "args": {"text": "string"}},
    "automation.tap": {"device_op": "tap", "risk": "medium",
                       "desc": "Ketuk koordinat", "args": {"x": "integer", "y": "integer"}},
    "automation.swipe": {"device_op": "swipe", "risk": "medium",
                         "desc": "Geser layar",
                         "args": {"x1": "integer", "y1": "integer",
                                  "x2": "integer", "y2": "integer"}},
    "automation.input_text": {"device_op": "input_text", "risk": "medium",
                              "desc": "Isi teks pada kotak input", "args": {"text": "string"}},
    "automation.key": {"device_op": "key", "risk": "medium",
                       "desc": "Tekan tombol sistem (back/home/recents)",
                       "args": {"key": "string"}},
    "automation.wait_for": {"device_op": "wait_for", "risk": "low",
                            "desc": "Tunggu elemen UI dengan teks tertentu muncul",
                            "args": {"text": "string", "timeout_ms": "integer"}},
    # ---- media / workspace ----
    "media.attachments": {"device_op": "native:app_files", "risk": "low",
                          "desc": "Daftar berkas lampiran di workspace",
                          "args": {"session_id": "string"}},
    "media.screenshot": {"device_op": "native:screenshot_capture", "risk": "medium",
                         "desc": "Ambil tangkapan layar (butuh persetujuan Android)",
                         "args": {}},
}

# Nama tool yang dipakai engine (dengan titik) -> aksi device.
NAME_TO_DEVICE_OP = {k: v["device_op"] for k, v in TOOLS_V3.items()}


def device_op(name: str) -> str | None:
    return NAME_TO_DEVICE_OP.get(name)


def risk(name: str) -> str:
    return (TOOLS_V3.get(name) or {}).get("risk", "medium")


def capabilities() -> dict:
    """Ringkasan kemampuan nyata untuk /api/info."""
    by_group: dict[str, list[str]] = {}
    for name in TOOLS_V3:
        group = name.split(".", 1)[0]
        by_group.setdefault(group, []).append(name)
    return {
        "groups": by_group,
        "count": len(TOOLS_V3),
        "low_risk": sorted(n for n, v in TOOLS_V3.items() if v["risk"] == "low"),
    }
