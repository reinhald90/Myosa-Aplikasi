<div align="center">

# Myosa App

**Klien Android + backend untuk Asisten AI yang bekerja di server.**

Kode sumber aplikasi Flutter dan backend FastAPI Myosa.

[![Rilis APK](https://img.shields.io/badge/APK-Myosa--Rilis-3DDC84?style=flat-square&logo=android&logoColor=white)](https://github.com/reinhald90/Myosa-Rilis/releases/latest)
[![Flutter](https://img.shields.io/badge/flutter-3.24%2B-02569B?style=flat-square&logo=flutter&logoColor=white)](#persyaratan)
[![FastAPI](https://img.shields.io/badge/backend-FastAPI%202.0.0-009688?style=flat-square&logo=fastapi&logoColor=white)](#backend)
[![Lisensi](https://img.shields.io/badge/lisensi-MIT-7C6CF0?style=flat-square)](#lisensi)

[**⬇ Unduh APK**](https://github.com/reinhald90/Myosa-Rilis/releases/latest) · [Catatan rilis](https://github.com/reinhald90/Myosa-Rilis/releases)

</div>

---

## Ringkasan

Repo ini berisi dua bagian yang bekerja berpasangan:

- **`app/`** — aplikasi Android (Flutter) sebagai antarmuka.
- **`backend/`** — server FastAPI yang menjalankan agent loop dan akses sistem.

APK siap pasang didistribusikan terpisah di repo publik
[**Myosa-Rilis**](https://github.com/reinhald90/Myosa-Rilis/releases/latest).

## Arsitektur

```
Aplikasi Android (Flutter)
   ├── WS  /ws/chat    → chat + agent loop (streaming)
   ├── WS  /ws/phone   → kanal perangkat (native + Termux:API)
   └── REST /api/*     → berkas, pengaturan, riwayat, doctor, tim
            ↓
Backend FastAPI (uvloop + httptools + orjson + gzip)
            ↓
Myosa Agent engine → Penyedia AI (OpenAI-compatible)
```

## Aplikasi (Flutter)

| Aspek | Keterangan |
|---|---|
| **Navigasi** | Rail ikon: Chat, Agent, Files, Terminal, Phone |
| **Chat** | Streaming real-time, blok kode dengan tombol salin, lampiran gambar |
| **Berkas** | Penjelajah berkas server, unggah dan unduh |
| **Terminal** | Perintah non-interaktif dengan keluaran berwarna |
| **Perangkat** | Baterai, penyimpanan, jaringan, sensor, kamera, lokasi, SMS, TTS |
| **Desain** | Palet charcoal, aksen violet terbatas, tipografi Inter |

### Menjalankan

```bash
cd app
flutter pub get
flutter run
flutter build apk --release
```

### Pengujian

```bash
cd app
flutter analyze
flutter test        # 47 tes
```

## Backend

Versi saat ini: **2.0.0** — fokus pada percepatan respons.

| Optimasi | Efek terukur |
|---|---|
| **uvloop + httptools** | Event loop dan parser HTTP lebih cepat |
| **GZipMiddleware** (min 1 KB) | Daftar 11,9 KB → 2,2 KB (**−82%**) |
| **orjson** | Serialisasi JSON lebih cepat, fallback otomatis |
| **Cache klien provider** | Pool koneksi dipakai ulang, tanpa handshake TLS berulang |
| **Cache system prompt** | 3,3 µs → 0,5 µs per langkah (**−83%**) |

Hasil ukur median lokal: `/health` 1,4 → 1,0 ms · `/api/info` 1,5 → 1,1 ms ·
`/api/sessions` 4,2 → 3,3 ms · `/api/files` 4,5 → 3,1 ms.

### Menjalankan

```bash
cd backend
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
uvicorn main:app --host 127.0.0.1 --port 8787 --loop uvloop --http httptools
```

Token dibuat otomatis di `~/.myosa-app/token.txt`.

### Pengujian

```bash
cd backend
for t in uji_*.py; do python3 "$t" || echo "GAGAL $t"; done
```

## Riwayat rilis

| Versi | Sorotan |
|---|---|
| **App 1.5.1** | Rail navigasi ikon, perbaikan kode inline markdown |
| App 1.4.0 | Poles UI/UX: token desain, komponen baru, header & composer baru |
| **Backend 2.0.0** | uvloop, gzip, orjson, cache klien dan prompt |

## Keamanan

- Setiap aksi yang mengubah sistem meminta persetujuan eksplisit di aplikasi.
- Aturan keras yang tidak bisa dibuka: hapus root/home, format disk, matikan
  server/SSH/firewall, hapus akun, hapus log.
- Token wajib pada seluruh endpoint REST dan kanal WebSocket.
- Kunci API penyedia disimpan di server, tidak pernah dibundel ke dalam APK.

## Persyaratan

- **Flutter 3.24+** dan Android SDK 34 (untuk membangun aplikasi)
- **Python 3.10+** (untuk backend)
- Android 5.0+ pada perangkat

## Lisensi

Dirilis di bawah **MIT License**.

---

<div align="center">

**Dibuat dan dipelihara oleh [Azure Tech](https://github.com/reinhald90) · [@reinhald90](https://github.com/reinhald90)**

</div>
