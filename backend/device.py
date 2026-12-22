"""
device.py — jembatan perintah ke aplikasi Android (HP user).

Alur:
    backend (agent) --WS /ws/device--> aplikasi Flutter di HP
    aplikasi memakai AccessibilityService untuk tap/ketik/scroll, lalu balas hasil.

Prinsip:
    * Token wajib (sama dengan token backend).
    * Hanya satu perangkat aktif; perangkat baru menggantikan yang lama.
    * Setiap perintah punya id unik dan timeout, jadi agent tidak menggantung.
    * Kalau HP tidak tersambung, tool mengembalikan ERROR yang jelas (bukan mengarang).
"""
from __future__ import annotations

import asyncio
import time
import uuid
from typing import Any

DEVICE_TIMEOUT = 30.0

# Preset Termux:API yang dikenal backend. Aplikasi Android hanya menjalankan
# nama preset dari daftar ini — tidak ada shell bebas yang lewat.
TERMUX_READ = {
    "device_info", "battery", "storage", "network", "sensors", "sensor",
    "audio_info",
}
TERMUX_ACT = {
    "toast", "vibrate", "notification", "tts", "clipboard_get", "clipboard_set",
    "camera_photo", "location", "contacts", "sms_list",
    # backend sekunder punya skrip sendiri; tetap preset tetap (bukan shell bebas)
    "termux_bash", "termux_sh",
}
TERMUX_PRESETS = TERMUX_READ | TERMUX_ACT

# Aksi aksesibilitas (kendali layar) yang sudah ada.
A11Y_ACTIONS = {
    "dump", "find", "tap", "long_press", "swipe", "scroll", "input_text",
    "key", "notifications", "open_app",
}

# Aksi native Android (jalur utama, tanpa Termux). Dijalankan MyosaAndroidBridge
# di aplikasi lewat Android SDK; backend hanya boleh meminta nama operasi ini.
NATIVE_READ = {
    "info", "battery", "storage", "network", "permissions", "sensors", "sensor",
    "camera_info", "app_files", "saf_list", "saf_read", "shell_cwd", "shell_history",
    # v6.0.0: automasi aplikasi (MyosaAppAutomation)
    "app_list", "app_info", "app_automation_status",
}
NATIVE_ACT = {
    "camera", "location", "contacts", "sms", "toast", "vibrate", "notification",
    "clipboard_get", "clipboard_set", "tts", "open_url", "dial", "share",
    "saf_pick", "saf_write", "file_pick",
    # terminal internal Myosa (bukan shell bebas sistem)
    "shell", "shell_cancel", "shell_cd",
    # v6.0.0: automasi aplikasi — buka aplikasi/activity/deep link, bagikan file
    "app_open", "app_activity", "app_deeplink", "app_share_files", "app_settings",
}
NATIVE_OPS = NATIVE_READ | NATIVE_ACT


class DeviceBridge:
    """Menyimpan satu koneksi WS perangkat dan mengelola permintaan/tanggapan."""

    def __init__(self) -> None:
        self._ws: Any = None
        self._pending: dict[str, asyncio.Future] = {}
        self._lock = asyncio.Lock()
        self.info: dict[str, Any] = {}
        self.connected_at: float = 0.0
        # kanal klien: "phone" (WS /ws/phone) atau "device" (WS /ws/device).
        self.channel: str = ""
        # v3.0.0: daftar perangkat (device_id -> {ws, info, since, last_seen, channel})
        self._devices: dict[str, dict[str, Any]] = {}
        # dedup perintah: cmd_id -> waktu (jangan jalankan dua kali)
        self._seen: dict[str, float] = {}

    def devices(self) -> list[dict[str, Any]]:
        """Daftar perangkat yang terhubung (v3.0.0: multi-device)."""
        out = []
        for did, d in self._devices.items():
            out.append({
                "device_id": did,
                "connected": d.get("ws") is not None,
                "info": dict(d.get("info") or {}),
                "connected_for": round(time.time() - d.get("since", 0), 1),
                "last_seen": d.get("last_seen", 0),
                "channel": d.get("channel", ""),
            })
        if not out and self.connected:
            out.append({
                "device_id": "default", "connected": True,
                "info": dict(self.info),
                "connected_for": round(time.time() - self.connected_at, 1),
                "last_seen": self.connected_at, "channel": self.channel,
            })
        return out

    def target_id(self, device_id: str = "") -> str:
        """Pilih perangkat target: device_id eksplisit atau perangkat utama."""
        if device_id and device_id in self._devices:
            return device_id
        if self._devices:
            return next(iter(self._devices.keys()))
        return ""

    def describe(self) -> dict[str, Any]:
        st = self.status()
        st["channel"] = self.channel
        st["native_ops"] = sorted(NATIVE_OPS)
        st["presets"] = sorted(TERMUX_PRESETS)  # opsional, hanya shell Linux
        st["a11y_actions"] = sorted(A11Y_ACTIONS)
        return st

    # ---------------------------------------------------------------- status

    @property
    def connected(self) -> bool:
        return self._ws is not None

    def status(self) -> dict[str, Any]:
        return {
            "connected": self.connected,
            "info": dict(self.info),
            "connected_for": round(time.time() - self.connected_at, 1) if self.connected else 0,
            "pending": len(self._pending),
        }

    # ------------------------------------------------------------ koneksi

    async def attach(self, ws: Any, channel: str = "phone", device_id: str = "") -> None:
        did = (device_id or "default").strip()[:48]
        async with self._lock:
            old = self._ws
            self._ws = ws
            self.channel = channel
            self.connected_at = time.time()
            self.info = {}
            self._devices[did] = {"ws": ws, "info": {}, "since": time.time(),
                                  "last_seen": time.time(), "channel": channel}
        if old is not None and old is not ws:
            try:
                await old.close()
            except Exception:
                pass

    async def detach(self, ws: Any) -> None:
        async with self._lock:
            if self._ws is ws:
                self._ws = None
                self.info = {}
            for did, d in list(self._devices.items()):
                if d.get("ws") is ws:
                    self._devices.pop(did, None)
        # batalkan semua perintah yang menggantung
        for fut in list(self._pending.values()):
            if not fut.done():
                fut.set_exception(RuntimeError("HP terputus"))
        self._pending.clear()

    def set_info(self, info: dict) -> None:
        self.info = dict(info or {})
        # perbarui info perangkat yang cocok (device_id dari info, atau yang terbaru)
        did = str(self.info.get("device_id") or "")
        if did and did in self._devices:
            self._devices[did]["info"] = dict(self.info)
            self._devices[did]["last_seen"] = time.time()
        elif self._devices:
            first = next(iter(self._devices.values()))
            first["info"] = dict(self.info)
            first["last_seen"] = time.time()

    def heartbeat(self, device_id: str = "", info: dict | None = None) -> bool:
        """Catat detak perangkat (dipanggil saat ping/pong dari HP)."""
        did = device_id or self.target_id()
        d = self._devices.get(did)
        if not d:
            return False
        d["last_seen"] = time.time()
        if info:
            d["info"].update(info)
        return True

    def dedup(self, cmd_id: str, window: float = 30.0) -> bool:
        """True bila cmd_id sudah pernah dilihat dalam `window` detik."""
        now = time.time()
        for k, t in list(self._seen.items()):
            if now - t > window:
                self._seen.pop(k, None)
        if cmd_id in self._seen:
            return True
        self._seen[cmd_id] = now
        return False

    def resolve(self, cmd_id: str, result: dict) -> bool:
        fut = self._pending.pop(cmd_id, None)
        if fut and not fut.done():
            fut.set_result(result)
            return True
        return False

    # ------------------------------------------------------------ perintah

    def supports(self, action: str) -> bool:
        """True kalau aksi bisa dijalankan (aksesibilitas, native, atau Termux opsional)."""
        if action in A11Y_ACTIONS:
            return True
        if action.startswith("native:"):
            return action[7:] in NATIVE_OPS
        return action.startswith("termux:") and action[7:] in TERMUX_PRESETS

    async def run(self, action: str, args: dict, timeout: float = DEVICE_TIMEOUT) -> str:
        """Kirim satu perintah ke HP dan tunggu hasilnya. Selalu mengembalikan teks."""
        if not self.connected:
            return ("ERROR: HP tidak tersambung. Buka aplikasi Myosa Agent, tab HP, "
                    "lalu tekan 'Sambungkan HP'.")
        if not self.supports(action):
            return (f"ERROR: aksi '{action}' tidak dikenal. Pakai aksi aksesibilitas "
                    f"({', '.join(sorted(A11Y_ACTIONS))}), awalan native: untuk "
                    f"{', '.join(sorted(NATIVE_OPS))}, atau preset Termux opsional "
                    f"{', '.join(sorted(TERMUX_PRESETS))}.")
        cmd_id = uuid.uuid4().hex[:12]
        fut: asyncio.Future = asyncio.get_running_loop().create_future()
        self._pending[cmd_id] = fut
        t0 = time.time()
        try:
            await self._ws.send_json({
                "type": "cmd",
                "id": cmd_id,
                "action": action,
                "args": args,
                "timeout": timeout,
            })
        except Exception as e:
            self._pending.pop(cmd_id, None)
            return f"ERROR: gagal mengirim perintah ke HP: {type(e).__name__}: {e}"

        try:
            res = await asyncio.wait_for(fut, timeout=timeout)
        except asyncio.TimeoutError:
            self._pending.pop(cmd_id, None)
            return f"ERROR: HP tidak merespons dalam {timeout}s (aksi={action})"
        except RuntimeError as e:
            self._pending.pop(cmd_id, None)
            return f"ERROR: {e}"
        finally:
            self._pending.pop(cmd_id, None)

        elapsed = round(time.time() - t0, 2)
        if not res.get("ok", False):
            return f"ERROR: {res.get('error') or 'aksi gagal'} (aksi={action}, {elapsed}s)"
        out = res.get("result")
        if isinstance(out, str):
            body = out
        else:
            body = str(out)
        return f"OK ({elapsed}s)\n{body}" if body else f"OK ({elapsed}s)"


BRIDGE = DeviceBridge()
