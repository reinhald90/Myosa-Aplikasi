# FORENSICS — Myosa V3.0.0: kenapa perintah dari Agent gagal di HP

Tanggal: 2026-12-22 · Metode: baca kode + uji langsung + log backend.

## Bukti yang dikumpulkan

| Sumber | Hasil |
|---|---|
| `adb devices -l` (platform-tools di `/root/android-sdk`) | **List of devices attached (kosong)** → tidak ada perangkat fisik; logcat tidak bisa diambil |
| `journalctl -u myosa-backend` | tidak ada error loop; server sehat |
| Uji langsung: `asyncio.run(engine.run_tool_async(...))` | lihat bawah |
| Uji langsung: `engine.run_tool(...)` dari dalam loop | **RuntimeError** sebelum perbaikan |

## AKAR MASALAH (terkonfirmasi lewat kode + uji)

`engine.run_turn` berjalan di event loop FastAPI (asyncio). Di dalamnya,
tool dieksekusi **sinkron**:

```python
out = run_tool(session, name, c["args"])     # engine.py (sebelum perbaikan)
```

Untuk tool yang butuh HP (`app`, `device.*`, `apps.*`, `automation.*`,
`media.*`, `terminal`), fungsi sinkron `_t_app` / `_t_v3` / `_t_terminal`
membuat **event loop baru** lalu memanggil `run_until_complete(BRIDGE.run(...))`
— padahal sedang ada loop yang berjalan. Python menolak:

    RuntimeError: Cannot run the event loop while another loop is running

Hasilnya: setiap perintah agent ke HP gagal sebelum sampai ke WebSocket
(karena itu backend "sehat" tapi HP tidak pernah menerima perintah).

Bukti: uji `uji_v330.py` — sebelum perbaikan `terminal` lewat `run_tool_async`
gagal; sesudah perbaikan lulus (`echo dari-loop` → `dari-loop`).

## Perbaikan

1. `engine.py`: tambah `run_tool_async(session, name, raw_args)` yang
   `await BRIDGE.run(...)` / `await terminal.run(...)` di **loop yang sama**.
2. `run_turn`: `out = await run_tool_async(session, name, c["args"])`.
3. Fungsi sinkron `_t_app/_t_v3/_t_terminal`: kalau dipanggil saat loop sudah
   berjalan, kembalikan ERROR jelas ("harus lewat run_tool_async") alih-alih
   membuat loop baru; tetap jalan dari thread tanpa loop (kompatibilitas).
4. `uji_v330.py`: 7 tes regresi untuk koridor ini.

## Yang belum bisa diverifikasi (tidak diklaim)

- **Logcat perangkat fisik**: tidak ada perangkat tersambung (`adb devices`
  kosong). Tidak ada klaim uji fisik.
- **Flutter → Kotlin → HP**: jalur native di Android (bridge_health, info,
  device.*) belum teruji end-to-end karena tidak ada HP; yang terbukti baru
  sisi backend: perintah sekarang benar-benar dikirim ke `BRIDGE.run` (tanpa
  error loop) dan gagal dengan pesan jujur "HP tidak tersambung".
- Flutter: tidak ada perubahan di sisi Dart pada investigasi ini.
