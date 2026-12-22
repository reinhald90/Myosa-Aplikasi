# Changelog — Myosa

## Myosa Backend V3.0.0 (2026-12-22) + Android v7.0.0

### Backend
- `versions.py` — versi terpisah: backend 3.0.0, API v3, engine 2, app 7.0.0, agent 7.1.0.
- `/health` & `/api/info` menampilkan semua versi + `capabilities` (dari tabel nyata) + `devices` + `tasks`.
- `events.py` — event ber-ID + `seq` berurutan (`/api/events`, catch-up `since=`).
- `tasks.py` — task store persisten (~/.myosa-app/tasks.json): queued/running/waiting_approval/completed/failed/cancelled, langkah progres, cancel.
- `device.py` — multi-device (`/api/devices`), heartbeat, dedup perintah.
- `tools_v3.py` — tabel kanonik `device.* / apps.* / automation.* / media.*` (24 tool), dipakai engine + /api/automation.
- Endpoint baru: `/api/versions`, `/api/tasks`, `/api/tasks/{id}`, `/api/tasks/{id}/step`, `/api/tasks/{id}/cancel`, `/api/events`, `/api/devices`, `/api/automation`, `/api/workspace`.
- `uji_v310.py` — 25 tes baru.

### Android v7.0.0
- `bridge_health` native op + panel "Kesehatan jembatan native" di tab HP.
- Pesan error bridge membedakan "bukan Android" vs "channel belum terdaftar".
- Aksi aksesibilitas `wait_for` (tunggu elemen UI dengan teks tertentu).
- Versi aplikasi dilaporkan di status device.
- Kodegelap: Myosa V3 Complete Upgrade.

### Catatan
Lihat AUDIT.md untuk temuan audit sebelum upgrade.

## Myosa Backend V3.0.0 + Android v7.1.0 (2026-12-22) — Terminal Engine & Native Bridge

- `terminal.py` — Terminal Engine V3: env `local` (VPS ini) & `remote` (host terdaftar, ssh BatchMode), streaming baris per baris, timeout, cancel, riwayat per sesi, aturan keras Myosa tetap berlaku.
- WS `/ws/terminal` — event `started/stdout/stderr/done/cancelled/error` dengan task_id.
- REST `/api/terminal/run`, `/cancel`, `/history`, `/stats`.
- Tool agent `terminal` (local/remote, berbagi task_id dengan chat).
- Android v7.1.0: layar Terminal punya pemilih lingkungan "VPS ini / Remote (ssh)" + kolom host; memanggil `/api/terminal/run`.
