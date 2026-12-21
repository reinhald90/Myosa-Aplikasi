# Myosa Agent — Android + Backend

Aplikasi Android Myosa Agent (Flutter) dengan backend FastAPI yang sudah ada di
server ini. Dokumen ini menjelaskan instalasi, arsitektur, dan batas nyata.

**Versi aplikasi saat ini: 1.5.1 (build 9)** — codename *Navigation Rail & Markdown Fix*.
APK rilis: `myosa-agent-1.5.1.apk` (sha256 `d2a5e2964dde2ea3d6395b84584dad043163aed550cf678ca0182aa34afc1277`).

**Unduh APK (publik):** https://github.com/reinhald90/Myosa-Rilis/releases/latest
Repo ini bersifat **privat**, jadi halaman Release-nya tidak bisa diakses publik;
APK didistribusikan lewat repo publik `Myosa-Rilis`.

### Backend 2.0.0 — percepatan respons

- **uvloop + httptools** diaktifkan lewat service systemd
  (`--loop uvloop --http httptools`): event loop dan parser HTTP lebih cepat.
- **GZipMiddleware** (minimum 1 KB): respons `/api/files`, `/api/sessions`,
  `/api/notes` terkompresi otomatis — daftar 11,8 KB turun jadi 2,1 KB (~82%).
- **orjson** sebagai serializer JSON default (`ORJSONResponse`), dengan
  fallback ke json bawaan bila paket tidak tersedia.
- **Klien provider di-cache** per (base_url, api_key) — connection pool dipakai
  ulang, tidak lagi handshake TLS baru setiap request.
- **Cache system prompt** per (mode, deep, perm) — hemat ~83% waktu penyusunan
  prompt tiap langkah agent (2,8 µs → 0,5 µs per langkah).
- Catatan: perbaikan bug `int(session.deep)` yang membuat chat WS gagal dengan
  `ValueError: invalid literal for int() with base 10: 'normal'`.

Hasil ukur (median lokal, sebelum → sesudah): `/health` 1,4 → 1,0 ms,
`/api/info` 1,5 → 1,1 ms, `/api/sessions` 4,2 → 3,3 ms,
`/api/files` 4,5 → 3,1 ms. Seluruh `uji_*.py` lulus (exit 0).

### Perubahan 1.5.1 (hasil audit)

- **Rail navigasi baru** (`lib/nav_rail.dart`): ikon Chat / Agent / Files /
  Terminal / Phone selalu terlihat di sisi kiri, jadi tidak perlu buka drawer
  untuk pindah layar. Drawer tetap ada untuk riwayat, infrastruktur, konfigurasi.
- Item *Workspace* di drawer dipindah ke rail agar tidak duplikat; header layar
  non-chat tidak lagi menampilkan hamburger (menu ada di rail).
- **Perbaikan markdown**: kode inline pendek (`` `server.py` ``) tidak lagi
  dirender sebagai kartu kode penuh — hanya blok berpagar atau span multi-baris
  yang jadi kartu. Sebelumnya list dan paragraf jadi berantakan.
- Tes baru `test/ui_v151_audit_test.dart`: rail (5 destinasi, tap, tanpa overflow),
  pemisahan kode inline vs blok, dan drawer tanpa duplikasi Workspace.

### Perubahan 1.4.0

- Token desain terpusat di `lib/design_tokens.dart` (jarak, radius, durasi, bayangan tipis).
- Komponen baru di `theme.dart`: `StatusPill`, `MyosaAvatar`, `SuggestionCard`,
  `Pressable` (umpan balik tekan halus), `FadeSlideIn`, `SoftDivider`.
- Header chat: avatar resmi + pil status warna (online / berpikir / kendali HP).
- Layar kosong: hero "Halo, saya Myosa", pil status server, kartu saran berikon.
- Composer: kolom bulat yang menyala saat diketik, tombol lampiran bulat.
- Drawer: item menu menyorot layar aktif, pil versi aplikasi di footer.
- About: menampilkan versi aplikasi + versi backend berdampingan.
- Versi aplikasi bersumber tunggal di `lib/app_version.dart`.

## Arsitektur

```
Aplikasi Android (Flutter)
   ├── WS /ws/chat   → chat + agent loop (streaming)
   ├── WS /ws/phone  → kanal perangkat (Termux:API + aksesibilitas)
   └── REST /api/*   → files, settings, doctor, team, usage, logs
        ↓
Backend FastAPI (myosa-backend.service, 127.0.0.1:8787)
        ↓
Myosa Agent engine (engine.py, features.py)
        ↓
Provider AI (OpenAI-compatible)
```

Perangkat:

```
Agent tool `phone` → backend BRIDGE → WS /ws/phone → Termux:API → HP
```

## Instalasi Android

1. Pasang APK `myosa-agent.apk` (release).
2. Buka tab **SERVER**, isi URL backend (`http://host:8787`) dan token
   (`~/.myosa-app/token.txt` di server), tekan **Simpan & sambung**.
3. Buka tab **MODEL**, pilih provider dan model.
4. Selesai. Chat langsung memakai backend nyata.

### Kendali HP (Termux)

1. Pasang **Termux** (F-Droid) dan **Termux:API**, lalu `pkg install termux-api`.
2. Beri izin `com.termux.permission.RUN_COMMAND` ke Myosa Agent.
3. Tab **PHONE** → **Izin Termux** sampai status SIAP.
4. Izin runtime (kamera/lokasi/kontak/SMS) diminta saat preset pertama dipakai.
5. Aksi sensitif butuh toggle **Izinkan aksi sensitif**.

Preset yang tersedia (whitelist 19, tidak ada shell bebas):
`device_info, battery, storage, network, sensors, sensor, audio_info,
toast, vibrate, notification, tts, clipboard_get, clipboard_set,
camera_photo, location, contacts, sms_list, termux_bash, termux_sh`

`termux_bash`/`termux_sh` hanya dipakai untuk backend sekunder dan tetap
preset tetap (bukan perintah bebas dari agent).

## Tab aplikasi

| Tab | Isi |
|---|---|
| CHAT | Workspace utama: streaming, markdown, blok kode + salin, kartu tool, kartu izin |
| AGENT | Mode kerja (6), izin L0–L3, kedalaman berpikir, tim 6 agen, Doctor, Shield, catatan |
| FILES | Explorer, baca/tulis, unggah/unduh |
| TERM | Terminal fungsional ke backend |
| PHONE | Termux bridge, preset, izin, setelan aksesibilitas, log perintah |
| MODEL | Provider: tambah/ubah/hapus, API key, model |
| SERVER | Koneksi, monitoring nyata, failover, backend sekunder, layanan, log |

## Backend

```bash
systemctl status myosa-backend
systemctl restart myosa-backend
curl -s http://127.0.0.1:8787/health
```

Endpoint utama: `/health`, `/api/info`, `/api/usage`, `/api/doctor`,
`/api/shield`, `/api/settings`, `/api/notes`, `/api/team`, `/api/services`,
`/api/logs`, `/api/files/*`, `/api/device`, `/api/provider`, `/api/models`.
WebSocket: `/ws/chat`, `/ws/phone`, `/ws/device`.

Semua endpoint (kecuali `/health`) butuh header `X-Token`.

## Izin L0–L3

| Level | Arti |
|---|---|
| L0 BACA | hanya perintah/perkakas baca-saja |
| L1 NORMAL | tanya sebelum perintah tidak aman (bawaan) |
| L2 LEBAR | perubahan tanpa tanya, kecuali aturan keras |
| L3 PENUH | termasuk kontrol infrastruktur (pkg, layanan, docker, blokir IP) |

Aturan keras (blokir permanen, tidak bisa dibuka izin apa pun): hapus root/home,
format disk, matikan server, matikan SSH/firewall, hapus akun, hapus log.

## Backend sekunder + failover

- Tab **SERVER** → **backend sekunder**: isi URL (`http://127.0.0.1:8788`)
  dan port, lalu **Install** (membuat venv + paket di Termux), **Start**, **Stop**.
- Failover otomatis: pemeriksaan tiap 20 detik; pindah setelah **2 kegagalan
  berturut** dan sekunder sehat; kembali ke utama saat utama pulih.
- Failover **ditunda** kalau agent sedang bekerja atau ada izin menggantung.
- Android dapat menghentikan proses background kapan saja. Aplikasi hanya
  melaporkan status yang benar-benar terbaca; server sekunder tidak dijamin
  hidup terus.

## Uji

```bash
cd backend
./.venv/bin/python uji_integrasi.py    # auth, settings, WS, device, logs
./.venv/bin/python uji_jembatan.py     # kanal HP + whitelist preset
./.venv/bin/python uji_engine.py       # 10 tool server + penolakan input buruk
./.venv/bin/python uji_agent_nyata.py  # agent nyata lewat provider
./.venv/bin/python uji_features.py     # hard rules, izin, doctor, shield
./.venv/bin/python uji_team.py         # 6 sub-agen paralel

cd ../app
flutter analyze && flutter test
flutter build apk --release
```

## Batas yang perlu diketahui

- Eksekusi Termux:API **belum diuji di HP fisik** (server ini tanpa perangkat).
- Backend sekunder di Termux **belum diuji di HP fisik**.
- `docker_ps` melaporkan "docker tidak terpasang" bila docker memang tidak ada.
- `ssh`/`scp` hanya untuk host yang terdaftar di `~/.myosa/config.json`.
