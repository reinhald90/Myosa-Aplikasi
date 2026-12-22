<div align="center">

# Myosa App

**Asisten AI yang bekerja langsung di servermu — dari ponselmu.**

Distribusi resmi APK Myosa App (Android). Ditenagai backend FastAPI dengan agent loop, kendali berkas, terminal, dan kanal perangkat.

[![Rilis terbaru](https://img.shields.io/github/v/release/reinhald90/Myosa-Rilis?label=versi&style=flat-square)](https://github.com/reinhald90/Myosa-Rilis/releases/latest)
[![Unduhan](https://img.shields.io/github/downloads/reinhald90/Myosa-Rilis/total?label=unduhan&style=flat-square)](https://github.com/reinhald90/Myosa-Rilis/releases)
[![Platform](https://img.shields.io/badge/Android%205.0%2B-3DDC84?style=flat-square&logo=android&logoColor=white)](#persyaratan)
[![Lisensi](https://img.shields.io/badge/MIT-7C6CF0?style=flat-square)](#lisensi)

[**⬇ Unduh APK terbaru**](https://github.com/reinhald90/Myosa-Rilis/releases/latest) · [All releases](https://github.com/reinhald90/Myosa-Rilis/releases) · [Issues](https://github.com/reinhald90/Myosa-Rilis/issues)

**Bahasa / Languages:** [Indonesia](README.md) · [English](README_ENGLISH.md) · [Español](README_ES.md) · [日本語](README_JA.md) · [中文](README_ZH.md)

</div>

---

## Tangkapan layar

<div align="center">

  <img src="screenshots/01-chat.png" width="190" alt="Chat">
  <img src="screenshots/02-agent.png" width="190" alt="Agent">
  <img src="screenshots/03-files.png" width="190" alt="Files">
  <img src="screenshots/04-terminal.png" width="190" alt="Terminal">

  <img src="screenshots/05-vps.png" width="190" alt="VPS">
  <img src="screenshots/06-settings.png" width="190" alt="Settings">
  <img src="screenshots/07-about.png" width="190" alt="About">
  <img src="screenshots/08-phone.png" width="190" alt="Phone">

<sub>Diambil dari build 8.4.0 (25.3 MB) dengan data server nyata.</sub>

</div>

---

## Tentang

Myosa App adalah klien Android untuk **Myosa Agent** — asisten AI yang tidak hanya menjawab, tetapi benar-benar mengeksekusi: membaca dan menulis berkas, menjalankan perintah di server, memantau layanan, sampai mengendalikan perangkat Android.

Setiap aksi yang mengubah sistem ditampilkan sebagai permintaan izin. Tidak ada tindakan diam-diam.

## Fitur

| Kemampuan | Keterangan |
|---|---|
| **Chat streaming** | Jawaban mengalir real-time lewat WebSocket, blok kode dengan tombol salin |
| **Kendali server** | Baca/tulis berkas, terminal, pemantauan layanan, log, status sistem |
| **Kendali perangkat** | Baterai, penyimpanan, jaringan, sensor, kamera, lokasi, SMS, TTS |
| **Riwayat percakapan** | Tersimpan persisten di server, bisa dicari dan dibuka ulang |
| **Multimodal** | Kirim gambar sebagai lampiran, dikirim inline ke model |
| **Mode kerja** | dev, eng, ops, cyber, data, riset — masing-masing punya panduan perilaku |
| **Tingkat izin** | L0 baca-saja sampai L3 penuh, bisa diubah kapan saja |
| **Rail navigasi** | Chat, Agent, Files, Terminal, Phone selalu terjangkau satu ketukan |

## Unduh & Pasang

1. Buka halaman [Releases](https://github.com/reinhald90/Myosa-Rilis/releases/latest).
2. Unduh berkas `myosa-agent-<versi>.apk` terbaru.
3. Buka berkas di perangkat, izinkan **"instal dari sumber ini"** bila diminta.
4. Jalankan aplikasi, lalu isi **URL backend** dan **token** di tab Server.

> APK ditandatangani dengan kunci rilis yang sama, sehingga pembaruan dapat dipasang di atas versi sebelumnya tanpa menghapus data.

## Riwayat versi

| Versi | Build | Sorotan | Berkas |
|---|---|---|---|
| **8.4.0** | 42 | Indikator token di bawah output, TTS & Bagikan diperbaiki, SplashScreen baru | `myosa-agent-8.4.0.apk` |
| 8.3.0 | 41 | Deep Research (laporan + sitasi), Perpustakaan Pengetahuan (BM25), Bandingkan Model | `myosa-agent-8.3.0.apk` |
| 8.2.0 | 40 | Cache nyata (`cache_stats`/`cache_clean`), Insight, Template Prompt, Pencarian Global, Snapshot, Browser Web (Chromium) | `myosa-agent-8.2.0.apk` |
| 8.1.0 | 39 | Penanda tool pakai logo Myosa + garis keluaran tipis | `myosa-agent-8.1.0.apk` |
| 8.0.0 | 38 | Media lengkap: video/audio/PDF, lampiran 60 MB | `myosa-agent-8.0.0.apk` |
| 1.8.1 | 13 | Kartu perintah gaya Claude Code (`⏺ Tool(args)` + `⎿`) | `myosa-agent-1.8.1.apk` |
| **1.5.1** | 9 | Rail navigasi ikon, perbaikan kode inline markdown | `myosa-agent-1.5.1.apk` |
| 1.4.0 | 8 | Poles UI/UX: token desain, komponen baru, header & composer baru | `myosa-agent-1.4.0.apk` |
| 1.0.0 | 1 | Lampiran gambar inline ke model | `myosa-agent-multimodal.apk` |
| 1.0.0 | 1 | Build awal: chat streaming, kendali server & perangkat | `myosa-agent-v1.3.apk` |

Setiap rilis menyertakan catatan perubahan, ukuran berkas, dan sidik `sha256`.

## Verifikasi unduhan

```bash
sha256sum myosa-agent-8.4.0.apk
# 854c719c3082f46119946ce5f959f687749a9013bcbdd8988dca5e95d557ebda
```

```powershell
Get-FileHash myosa-agent-8.4.0.apk -Algorithm SHA256
```

## Persyaratan <a id="persyaratan"></a>

- **Android 5.0 (API 21)** atau lebih baru
- Server yang menjalankan **Myosa Backend** (FastAPI) dan dapat dijangkau perangkat
  (lewat HTTPS, SSH tunnel, atau WireGuard)
- Kunci API penyedia model (OpenAI-compatible) yang diisi lewat aplikasi

## Arsitektur

```
Android App (Flutter)
   ├── WS  /ws/chat    → chat + agent loop (streaming)
   ├── WS  /ws/phone   → device channel (native + Termux:API)
   └── REST /api/*     → files, settings, history, doctor, team
            ↓
FastAPI Backend 3.3.0 (uvloop + httptools + orjson + gzip)
            ↓
Myosa Agent engine → AI provider (OpenAI-compatible)
```

## Keamanan

- Setiap aksi yang mengubah sistem meminta izin eksplisit di aplikasi.
- Aturan keras yang tidak bisa dibuka lewat izin: menghapus root/home, memformat
  disk, mematikan server, mematikan SSH/firewall, menghapus akun, menghapus log.
- Token autentikasi wajib untuk seluruh endpoint dan kanal WebSocket.
- Kunci API dan token disimpan di server, bukan di dalam APK.

## Dukungan

- **Masalah atau saran:** [Issues](https://github.com/reinhald90/Myosa-Rilis/issues)
- **Catatan rilis:** [Releases](https://github.com/reinhald90/Myosa-Rilis/releases)

## Lisensi <a id="lisensi"></a>

Dirilis di bawah **MIT License**. Silakan gunakan, ubah, dan sebarkan dengan menyertakan atribusi.

---

<div align="center">

**Dibuat dan dipelihara oleh [Azure Tech](https://github.com/reinhald90) · [@reinhald90](https://github.com/reinhald90)**

<sub>Myosa App — asisten yang benar-benar bekerja, bukan sekadar menjawab.</sub>

</div>
