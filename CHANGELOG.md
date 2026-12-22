# Changelog — Myosa

## Myosa Backend V3.3.0 + Android v8.4.0 (2026-12-22) — Token, TTS, Bagikan & Splash

### Backend
- `engine.py`: event `done` membawa `tokens: {in, out, total}` NYATA dari provider
  (`stream_options.include_usage` untuk OpenAI-compatible; usage dari Anthropic/Gemini/Responses).
  Bila provider menolak `stream_options`, otomatis dicoba ulang tanpa opsi itu.
- `providers.py`: semua adaptor melaporkan event `usage` seragam.
- `server.py`: `usage_record` memakai token nyata (perkiraan kasar hanya bila provider tidak melaporkan).
- `versions.py`: backend 3.3.0, app 8.4.0.

### Android v8.4.0 (build 42)
- Indikator token: baris tipis di bawah output tool (dekat Salin/Bagikan):
  `token 1.5k · masuk 1.2k · keluar 300`. Juga di ringkasan giliran.
- TTS diperbaiki (penyebab force close): satu instance `TextToSpeech` dipakai ulang
  dengan `applicationContext`, semua di main thread, reply idempoten + timeout 8 dtk,
  `stopSpeak` tidak shutdown bersamaan, bahasa fallback ke `Locale.US`, tombol
  "dengar" menampilkan pesan galat jelas.
- Bagikan diperbaiki: tombol Bagikan memanggil channel `myosa/device` (`share`) lalu
  fallback ke `native:share`; `shareText` mengecek aplikasi penerima, memakai
  `FLAG_ACTIVITY_NEW_TASK` di chooser, mengembalikan `targets` nyata, error jelas.
- SplashScreen baru: logo berdenyut halus, wordmark MYOSA / AGENT, bar progres
  bergerak, status nyata proses init, dan versi build.
- `AppVersion` 8.4.0 (42), pubspec 8.4.0+42, codename "Token, TTS, Bagikan & Splash".

## Myosa Backend V3.2.0 + Android v8.3.0 (2026-12-22) — Deep Research & Perpustakaan

### Backend
- `riset.py` — tiga fitur baru dengan data nyata:
  - **Deep Research** (`/api/research`): susun sub-pertanyaan → cari web lewat
    Chromium (`browser.search`) → baca halaman → petakan temuan ke sub-pertanyaan
    → laporan Markdown dengan sitasi `[n]` + daftar sumber. Jalan di latar,
    status bisa dipantau (`queued/running/done/failed`), langkah tercatat.
    `use_model=true` memperkaya laporan dengan model (gagal → laporan template tetap).
  - **Perpustakaan Pengetahuan** (`/api/knowledge`): ingest teks / file teks server /
    seluruh pesan sesi chat → potongan ~800 karakter → indeks **BM25 nyata**
    (k1=1.5, b=0.75, IDF korpus) → cari dengan skor + cuplikan, hapus dokumen.
  - **Bandingkan Model** (`/api/compare`): satu prompt ke 2-4 model paralel lewat
    `providers.stream`, hasil berisi jawaban, waktu (ms), jumlah karakter, galat.
- Tool agent baru: `research`, `knowledge_add`, `knowledge_search`, `compare_models`
  (`compare_models` lewat `run_tool_async`).
- `versions.py`: backend 3.2.0, app 8.3.0.

### Android v8.3.0 (build 41)
- Layar baru: **Deep Research** (mulai, pantau langkah, baca laporan + sumber),
  **Pengetahuan** (tambah, cari dengan skor, hapus), **Bandingkan Model**
  (jawaban berdampingan + waktu nyata).
- Terdaftar di drawer, judul layar, dan deep link (`?view=research|knowledge|compare`).
- `AppVersion` 8.3.0 (41), pubspec 8.3.0+41, codename "Deep Research & Perpustakaan".

### Uji
- `backend/uji_v830.py` — 29/29 lulus (riset nyata ke web, BM25, compare paralel).
- Uji lama lulus semua (v300 40/40, v310 25/25, v320 18/18, v330 7/7, v400 22/22,
  v810 8/8, v820 30/30, attachments 20/20, riwayat 12/12, integrasi 24/24, jembatan 8/8).
- `flutter analyze` bersih; `flutter test` 155 lulus (termasuk `v830_screens_test.dart`).
- APK: `myosa-agent-8.3.0.apk` (25.3 MB), sha256 `0175966a1707ad011385c77883ba724bd5915606ec0ef557e68274cbb9ec39dd`.

## Myosa Backend V3.1.0 + Android v8.2.0 (2026-12-22) — Cache Nyata & Browser Web

### Backend
- `browser.py` — pencarian & baca halaman dengan **Chromium sungguhan** (Playwright):
  mesin utama Yahoo, cadangan Bing & Marginalia; halaman hasil dibaca setelah
  JavaScript dirender (`_extract` + tunggu jaringan tenang). Diuji dari VPS ini:
  DDG 403, Brave 429, Ecosia 403, Yandex captcha, Bing kadang kosong -> Yahoo dipilih.
- `chatplus.web_search` memakai browser dulu; field `engine` = `browser:yahoo` /
  `http:duckduckgo` (jujur sumber mana yang dipakai), jatuh ke HTTP bila browser gagal.
- `v820.py` — fitur baru dengan data nyata:
  - `/api/cache` & `/api/cache/clean` — `cache_stats`/`cache_clean` HP lewat DeviceBridge
    + ukuran cache server yang diukur langsung dari disk + riwayat permintaan.
  - `/api/insight` — agregasi nyata usage.json, sesi, pesan, lampiran, tugas, penyimpanan.
  - `/api/templates` (CRUD + `/render`) — template prompt di `~/.myosa-app/templates.json`.
  - `/api/search-all` — cari di sesi, catatan, lampiran, dan file kerja nyata.
  - `/api/snapshot` — buat/daftar/pulihkan/hapus snapshot data aplikasi (tanpa rahasia).
  - `/api/webbrowse` + `/api/webbrowse/status` — browser web (cari atau buka URL).
- Tool agent baru: `cache_stats`, `cache_clean`, `web_browse`, `snapshot`
  (`cache_*` lewat jalur async bridge, teruji dengan bridge palsu).
- `versions.py`: backend 3.1.0, app 8.2.0. Uji versi lama dibuat fleksibel (`>= 3.x`).

### Android v8.2.0 (build 40)
- `MyosaCacheCleaner`: bagian yang tidak ada/tak terbaca diberi alasan nyata
  (`exists`, `readable`, `note`), `which` benar-benar dihormati, `code_cache` ikut,
  `total_files` dilaporkan. `cache_stats`/`cache_clean` juga didukung lewat Pigeon
  (`NativeApiImpl`).
- Layar baru: **Cache** (HP + server + riwayat), **Insight**, **Template Prompt**,
  **Pencarian Global**, **Snapshot**, **Browser Web** — terdaftar di drawer,
  judul layar, dan deep link (`?view=cache|insight|templates|searchall|snapshot|webbrowse`).
- Panel cache di tab HP menampilkan jumlah berkas dan alasan bagian kosong.
- `AppVersion` 8.2.0 (40), pubspec 8.2.0+40, codename "Cache Nyata & Browser Web".

### Uji
- `backend/uji_v820.py` — 30/30 lulus (cache HP/server, insight, template, search-all,
  snapshot, browser Chromium nyata).
- Seluruh uji backend lama lulus (v300 40/40, v310 25/25, v320 18/18, v330 7/7,
  v400 22/22, v810 8/8, attachments 20/20, riwayat 12/12, integrasi 24/24, jembatan 8/8).
- `flutter analyze` bersih; `flutter test` 151 lulus (termasuk `v820_screens_test.dart`).
- APK: `myosa-agent-8.2.0.apk` (25,2 MB), sha256 `72ab7b02d16cc92a4e0a4a1b7057fff10e27112b6871990e3ade28ae5eac3f9f`.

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
