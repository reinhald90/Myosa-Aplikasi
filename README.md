# Myosa Agent — Aplikasi Android + Backend terpisah

Aplikasi Dart/Flutter (Android) dengan backend Python/FastAPI yang berdiri sendiri.
Tampilan bertema **Antigravity**: gelap, kaca, aksen violet→cyan.

## Struktur

```
myosa-app/
├── backend/                 # server, TIDAK ikut ke dalam APK
│   ├── main.py              # FastAPI: auth token, provider, model, file, terminal, WS chat
│   ├── engine.py            # agent loop + tool (bash, ls, read, write, edit, grep, mkdir, cd)
│   ├── requirements.txt
│   ├── install-backend.sh   # pasang backend di VPS baru (systemd)
│   ├── mock_provider.py     # provider tiruan untuk uji tanpa API key
│   ├── uji_backend.py       # uji endpoint + WebSocket
│   └── uji_alur.py          # uji alur izin tool (setuju vs tolak)
└── app/                     # Flutter (Android)
    ├── lib/
    │   ├── main.dart          # shell 5 tab, glow latar
    │   ├── theme.dart         # palet + komponen Antigravity
    │   ├── api.dart           # ServerConfig + klien REST (alamat bisa diganti)
    │   ├── chat_controller.dart
    │   ├── chat_screen.dart   # streaming + kartu izin tool
    │   ├── files_screen.dart  # jelajah, baca, unggah, unduh, folder baru
    │   ├── terminal_screen.dart
    │   ├── provider_screen.dart  # pasang provider sendiri + ambil model
    │   └── server_screen.dart    # alamat backend, token, pindah VPS
    └── android/app/src/main/AndroidManifest.xml   # INTERNET + cleartext
```

## Cara pakai

### 1. Jalankan backend (di VPS)

```bash
cd myosa-app/backend
sudo bash install-backend.sh
```

Skrip itu membuat venv, memasang dependensi, mendaftarkan service
`myosa-backend` di systemd, lalu mencetak token.

Backend **hanya bind ke 127.0.0.1** (tidak terbuka ke internet). Pilih satu cara akses:

| Cara | Cocok untuk | Catatan |
|---|---|---|
| SSH tunnel dari HP (Termius) | cepat, aman | `ssh -L 8787:127.0.0.1:8787 root@IP_VPS`, lalu app pakai `http://127.0.0.1:8787` |
| WireGuard / Tailscale | dipakai harian | pakai IP privat VPS:8787 |
| Reverse proxy HTTPS (nginx) | paling praktis | domain + sertifikat, proxy ke 127.0.0.1:8787 |

### 2. Pasang APK

`app-release.apk` (22 MB) — `com.myosa.myosa_app`, label **Myosa Agent**.

### 3. Isi aplikasi

1. Tab **Server** → alamat backend + token (`~/.myosa-app/token.txt`) + ID sesi → **Simpan & Uji**
2. Tab **Provider** → nama, Base URL OpenAI-compatible, API key → **Ambil model** → pilih model
3. Tab **Chat** → mulai perintah

## Pindah VPS

Backend terpisah total dari aplikasi. Langkahnya:

1. Pasang backend di VPS baru: `sudo bash install-backend.sh`
2. Di aplikasi, tab **Server**, ganti alamat → **Simpan & Uji**

APK tidak perlu dibangun ulang. Konfigurasi provider (base URL, key, model) juga
disimpan di backend, jadi ikut pindah bila folder `~/.myosa-app` ikut disalin.

## Fitur UI (v1.1)

- Papan ketik baru: chip model (ketuk → daftar model dari provider) dan chip sesi
  (ketuk → buat sesi baru), kotak input melengkung, tombol kirim gradien, tombol stop.
- Pratinjau diff sebelum menyetujui `write_file` / `edit_file` (hijau tambah, merah hapus).
- Kartu tool bisa diketuk untuk membuka keluaran penuh; tombol gulir-ke-bawah otomatis.
- Palet Antigravity: violet→cyan di atas latar aurora, panel kaca, navbar pil gradien.

## Keamanan

- Token acak wajib di setiap request (`X-Token` atau `?token=` untuk unduhan).
- Tool yang mengubah sistem **menunggu izin user** di layar HP.
  Tool baca-saja (`ls`, `read_file`, `grep`) boleh otomatis.
- API key provider tidak pernah dikirim balik ke aplikasi; aplikasi hanya menerima versi tersamarkan.
- Konfigurasi disimpan `chmod 600` di `~/.myosa-app/config.json`.

## Kendali HP (v1.2)

Agent bisa mengendalikan HP Android lewat **AccessibilityService**, selalu dengan izin.

1. Tab **HP** → **Nyalakan Layanan** → di Pengaturan Aksesibilitas Android, nyalakan **Myosa Agent**.
2. Kembali ke aplikasi, tab **HP** → **Sambungkan HP** (kanal `WS /ws/device` ke backend).
3. Di tab **Chat**, minta misalnya: *"buka WhatsApp, cari chat Budi, kirim halo"*.
   Setiap aksi yang mengubah HP muncul sebagai kartu izin; `dump`/`find` (baca layar) berjalan otomatis.

Tool agent: `phone` dengan aksi `dump`, `find`, `tap`, `long_press`, `swipe`, `scroll`,
`input_text`, `key`, `open_app`, `notifications`. Pola wajib: `dump` dulu untuk tahu koordinat.

Berkas terkait:
- `backend/device.py` — jembatan WS + timeout 30s + satu perangkat aktif
- `backend/uji_device.py`, `backend/uji_izin_phone.py` — bukti bridge & aturan izin
- `app/lib/device_service.dart`, `app/lib/device_screen.dart` — klien kanal HP + tab HP
- `app/android/.../MyosaAccessibilityService.kt` — dump UI, gestur, set-text, aksi global
- `app/android/.../MainActivity.kt` — MethodChannel `myosa/device`

### Baca notifikasi (v1.3)

`phone notifications [text=...]` kini membaca isi notifikasi sungguhan lewat
`MyosaNotificationService` (NotificationListenerService, simpan 40 notifikasi terakhir di memori,
terbaru dulu).

1. Tab **HP** → panel **Baca Notifikasi** → **Nyalakan Izin Notifikasi** → nyalakan **Myosa Agent**.
2. Kembali ke app → **Chat**: *"apa saja notifikasi terakhir?"* atau *"ada notifikasi dari Budi?"*.

Tanpa izin, jawabannya ERROR yang jelas, bukan data karangan. Membaca notifikasi tidak minta kartu
izin (sama seperti `dump`/`find`): hanya membaca.

Batas jujur: riwayat notifikasi hanya di memori, hilang saat proses app dimatikan.
Layar terkunci membatasi gestur — Android tidak mengizinkannya.

## Uji yang sudah dijalankan

```bash
cd backend
.venv/bin/python uji_backend.py   # auth 401, daftar file, /api/run, WebSocket
.venv/bin/python mock_provider.py 8999 &   # provider tiruan
.venv/bin/python uji_alur.py      # izin "setuju" menjalankan bash, "tolak" tidak
.venv/bin/python uji_device.py    # /ws/device: token salah ditolak, perintah sampai, HP putus
.venv/bin/python uji_izin_phone.py  # dump otomatis, tap wajib izin, tanpa HP = ERROR jelas
```
