# AUDIT — Myosa Ecosystem (sebelum upgrade V3.0.0 / Android v7.0.0)

Tanggal: 2026-12-22 · Auditor: Myosa Agent · Metode: baca kode sumber nyata
(`/root/myosa-app/backend`, `/root/myosa-app/app`), jalankan uji yang ada.

## 1. Inventaris yang diperiksa

| Bagian | Lokasi | Ukuran |
|---|---|---|
| Backend FastAPI | `backend/server.py` | 1.700+ baris |
| Engine agent | `backend/engine.py` | ~1.000 baris |
| Provider adaptor | `backend/providers.py` | Anthropic/Gemini/Responses/OpenAI |
| Device bridge | `backend/device.py` | WS `/ws/device` |
| MCP / chatplus / features2 | `backend/*.py` | 3.000+ baris |
| Flutter app | `app/lib` | 60+ file |
| Kotlin native | `app/android/.../*.kt` + `native/` | 10 file + 9 modul |
| Uji backend | `backend/uji_*.py` | 20 file |

## 2. Temuan

### B1 (BROKEN, sudah diperbaiki di v6.0.0) — info perangkat "-"
`MainActivity.dispatchNative` memanggil `deviceInfo()/battery()/storage()/network()/permissions()/camera_info()`
yang **tidak mengembalikan `"ok": true`**. Dart `NativeResult.fromJson` menilai `ok=false`
sehingga seluruh nilai perangkat dianggap gagal dan UI menampilkan `-`.
Perbaikan v6.0.0: helper `withData()` → `{"ok":true,"data":{…}}` + field disalin ke root.

### B2 (BROKEN) — deteksi "bukan Android" menelan error nyata
`MyosaAndroidBridge._call` menangkap `MissingPluginException` dan melaporkan
"jembatan native tidak tersedia (bukan Android)" — padahal bisa juga karena
method channel belum terdaftar / activity belum siap. Tidak ada pemisahan
antara "platform bukan Android" dan "jembatan rusak".
**Perbaikan v7.0.0**: health check `bridge_health` (op native) + pesan berbeda
per penyebab + field `platform` (`android`/`non-android`) dan `bridge_ok`.

### B3 (INCOMPLETE) — status izin tanpa alasan
`PermissionManager.allStatuses` mengembalikan boolean/status, tetapi UI tidak
menjelaskan kenapa sebuah fitur tidak tersedia (mis. kamera tidak ada vs izin
belum diberikan vs Android versi lama). `CameraManagerModule.info` hanya
`available`+`permission`, tanpa `reason`.

### B4 (INCOMPLETE) — tidak ada task store / event ber-ID
Eksekusi tool dan automasi tidak punya ID task yang persisten, tidak bisa
dibatalkan (`cancel`), dan tidak ada urutan event (`seq`) sehingga UI tidak
bisa menampilkan progres yang dapat dilacak (queued → running → completed).

### B5 (INCOMPLETE) — multi-device tidak didukung
`DeviceBridge` hanya menyimpan satu WS (`self._ws`); perangkat kedua
menggantikan yang lama. Tidak ada daftar perangkat, heartbeat, atau pemilihan
perangkat target.

### B6 (INCOMPLETE) — media/workspace belum ada di backend
Lampiran disimpan per pesan (`attachments.py`), tetapi tidak ada konsep
workspace proyek, hitung lampiran per sesi/proyek, atau validasi jumlah.

### B7 (INCOMPLETE) — kontrak versi bercampur
`VERSION = "3.0.0"` di `server.py` dipakai sekaligus sebagai versi backend dan
ditampilkan di `/health`. Tidak ada versi kontrak API, versi engine, atau versi
aplikasi yang terpisah dan terdaftar.

### B8 (DUPLICATE) — tool `app` vs aksi native
`app` (engine) memetakan ke `native:app_*`; `device.py` sudah memuat ops yang
sama. Tidak ada satu tabel kanonik → rawan mismatch saat menambah aksi.

### B9 (PLACEHOLDER) — aksesibilitas belum punya observasi UI-state
`MyosaAccessibilityService` bisa `dump/find/tap/input_text/key`, tetapi belum
ada API untuk menunggu perubahan UI (`wait_for` teks/kelas) atau lapor progres
otomatis.

### B10 (SECURITY, catatan) — token & endpoint
Semua `/api/*` wajib `X-Token` (teruji 401 tanpa token). Vault tidak membocorkan
nilai. Aturan keras (`features.hard_hit`) memblokir perintah destruktif.
Rekomendasi: rate-limit WS dan log akses perangkat.

### B11 (PERF, catatan) — `run_tool` sinkron di thread executor
`_t_app` membuat event loop baru tiap panggilan (bekerja, tapi boros). Bisa
dipindah ke `asyncio.run_coroutine_threadsafe` di penyempurnaan berikutnya.

## 3. Hasil uji yang ada (sebelum upgrade)

- `uji_v300.py` 40/40 · `uji_v400.py` 22/22 · `uji_integrasi.py` 24/24
- `flutter analyze` bersih · 135 tes Flutter lulus
- APK 6.0.0 terbangun; **tidak ada perangkat Android di server** → uji di
  perangkat fisik belum bisa dilakukan (dicatat sebagai batasan).

## 4. Rencana upgrade V3.0.0 (backend) / v7.0.0 (Android)

1. `versions.py` — versi terpisah: backend 3.0.0, API v3, engine 2, app 7.0.0.
2. `events.py` — event ber-ID + `seq` (task/tool/automation).
3. `tasks.py` — task store persisten, cancel, riwayat.
4. `device.py` — multi-device, heartbeat, dedup request.
5. `tools_v3.py` — tabel kanonik `device.* / apps.* / automation.* / media.*`.
6. Endpoint `/api/tasks`, `/api/devices`, `/api/automation`, `/api/info` lengkap.
7. Android: `bridge_health`, alasan izin, task tracking + cancel, Media Workspace,
   UI Phone Control baru (8 panel) + tool block inline Claude/Grok.
