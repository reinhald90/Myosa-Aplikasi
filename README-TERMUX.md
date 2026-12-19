# Termux:API bridge — setup

1. Pasang **Termux** (F-Droid, bukan Play Store) dan **Termux:API**.
2. Di Termux: `pkg install termux-api`.
3. Beri izin `RUN_COMMAND` ke Myosa Agent:
   - Termux > Preferences (atau `termux-setup-storage` sekali), atau
   - Settings > Apps > Termux > Advanced > Additional permissions,
   - atau jalankan di Termux:
     `am start -a android.settings.APPLICATION_DETAILS_SETTINGS -d package:com.termux`
4. Buka Myosa Agent > tab **PHONE** > **Izin Termux**. Status berubah jadi SIAP.
5. Izin runtime (kamera/lokasi/kontak/SMS) diminta saat preset pertama kali dipanggil.
6. Aksi sensitif butuh toggle **Izinkan aksi sensitif** di tab PHONE.

## Aksi yang tersedia ke agent (`phone`)

Aksesibilitas: `dump, find, tap, long_press, swipe, scroll, input_text, key, open_app, notifications`

Termux preset (`phone` dengan `action: "termux:<preset>"`):
`device_info, battery, storage, network, sensors, sensor, audio_info, heartbeat(no), toast, vibrate, notification, tts, clipboard_get, clipboard_set, camera_photo, location, contacts, sms_list`

Tidak ada shell bebas: TermuxBridge hanya menjalankan nama preset dari whitelist.
