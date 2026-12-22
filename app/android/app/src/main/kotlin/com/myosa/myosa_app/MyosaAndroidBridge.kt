package com.myosa.myosa_app

import android.content.Context
import android.speech.tts.TextToSpeech
import android.os.Handler
import android.os.Looper
import com.myosa.myosa_app.native.AppIntentManager
import com.myosa.myosa_app.native.BatteryInfoManager
import com.myosa.myosa_app.native.CameraManagerModule
import com.myosa.myosa_app.native.DeviceInfoManager
import com.myosa.myosa_app.native.NetworkManager
import com.myosa.myosa_app.native.PermissionManager
import com.myosa.myosa_app.native.SensorManagerModule
import com.myosa.myosa_app.native.StorageManager
import org.json.JSONArray
import org.json.JSONObject
import java.util.Locale

/**
 * MyosaAndroidBridge — fasad tipis untuk modul native Myosa.
 *
 * Implementasi sebenarnya ada di package `com.myosa.myosa_app.native`
 * (PermissionManager, DeviceInfoManager, BatteryInfoManager, NetworkManager,
 * StorageManager, CameraManagerModule, SensorManagerModule, AppIntentManager,
 * NativeEventManager). Fasad ini mempertahankan nama fungsi lama supaya
 * MethodChannel dan pemanggil lain tidak rusak.
 *
 * Tidak butuh Termux maupun root: semua memakai Android SDK.
 */
object MyosaAndroidBridge {

    /** Izin runtime yang relevan dengan fitur Myosa (sumber: PermissionManager). */
    val DANGEROUS_PERMISSIONS = listOf(
        PermissionManager.CAMERA,
        PermissionManager.FINE_LOCATION,
        PermissionManager.COARSE_LOCATION,
        PermissionManager.CONTACTS,
        PermissionManager.SMS,
        PermissionManager.NOTIFICATIONS,
    )

    fun granted(ctx: Context, perm: String): Boolean = PermissionManager.granted(ctx, perm)

    // ------------------------------------------------------------ info

    fun deviceInfo(ctx: Context): JSONObject = DeviceInfoManager.info(ctx)

    fun battery(ctx: Context): JSONObject = BatteryInfoManager.read(ctx)

    fun storage(ctx: Context): JSONObject = StorageManager.read(ctx)

    fun network(ctx: Context): JSONObject = NetworkManager.read(ctx)

    fun permissions(ctx: Context): JSONObject {
        val o = JSONObject()
        for (p in DANGEROUS_PERMISSIONS) {
            o.put(p.substringAfterLast('.'), granted(ctx, p))
        }
        o.put("accessibility", MyosaAccessibilityService.instance != null)
        o.put("notification_listener", MyosaNotificationService.instance != null)
        return o
    }

    // ------------------------------------------------------------ sensor

    fun sensors(ctx: Context): JSONArray = SensorManagerModule.list(ctx)

    fun sensorTypeName(type: Int): String = SensorManagerModule.typeName(type)

    fun readSensor(ctx: Context, type: Int, timeoutMs: Long, callback: (JSONObject) -> Unit) =
        SensorManagerModule.read(ctx, type, timeoutMs, callback)

    // ------------------------------------------------------------ aksi

    fun toast(ctx: Context, text: String): JSONObject = AppIntentManager.toast(ctx, text)

    fun vibrate(ctx: Context, ms: Long): JSONObject {
        if (!ctx.packageManager.checkPermission(android.Manifest.permission.VIBRATE,
                ctx.packageName).let { it == android.content.pm.PackageManager.PERMISSION_GRANTED }) {
            return JSONObject().put("ok", false).put("error", "izin VIBRATE tidak ada")
        }
        val v = ctx.getSystemService(Context.VIBRATOR_SERVICE) as android.os.Vibrator
        if (!v.hasVibrator()) return JSONObject().put("ok", false).put("error", "perangkat tidak punya vibrator")
        val d = ms.coerceIn(50, 2000)
        if (android.os.Build.VERSION.SDK_INT >= 26) {
            v.vibrate(android.os.VibrationEffect.createOneShot(d, android.os.VibrationEffect.DEFAULT_AMPLITUDE))
        } else {
            @Suppress("DEPRECATION")
            v.vibrate(d)
        }
        return JSONObject().put("ok", true).put("result", "getar ${d}ms")
    }

    fun notification(ctx: Context, title: String, text: String): JSONObject {
        if (android.os.Build.VERSION.SDK_INT >= 33 &&
            !granted(ctx, PermissionManager.NOTIFICATIONS)) {
            return JSONObject().put("ok", false)
                .put("error", "izin POST_NOTIFICATIONS belum diberikan")
        }
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager
        val ch = "myosa_native"
        if (android.os.Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(
                android.app.NotificationChannel(ch, "Myosa", android.app.NotificationManager.IMPORTANCE_DEFAULT))
        }
        val n = androidx.core.app.NotificationCompat.Builder(ctx, ch)
            .setSmallIcon(R.drawable.ic_stat_myosa)
            .setContentTitle(title.take(80))
            .setContentText(text.take(300))
            .setAutoCancel(true)
            .build()
        nm.notify((android.os.SystemClock.elapsedRealtime() % 100000).toInt(), n)
        return JSONObject().put("ok", true).put("result", "notifikasi dikirim")
    }

    fun clipboardGet(ctx: Context): JSONObject {
        val cm = ctx.getSystemService(Context.CLIPBOARD_SERVICE) as android.content.ClipboardManager
        val text = cm.primaryClip?.getItemAt(0)?.coerceToText(ctx)?.toString() ?: ""
        return JSONObject().put("ok", true).put("result", text)
    }

    fun clipboardSet(ctx: Context, text: String): JSONObject {
        val cm = ctx.getSystemService(Context.CLIPBOARD_SERVICE) as android.content.ClipboardManager
        cm.setPrimaryClip(android.content.ClipData.newPlainText("myosa", text))
        return JSONObject().put("ok", true).put("result", "clipboard diisi ${text.length} karakter")
    }

    /** TTS (v8.4.0): satu instance TextToSpeech yang dipakai ulang. */
    private var activeTts: TextToSpeech? = null
    private var ttsReady = false

    /** Hentikan TTS yang sedang berjalan (Read Aloud). */
    fun stopSpeak() {
        try {
            Handler(Looper.getMainLooper()).post {
                try { activeTts?.stop() } catch (_: Exception) {}
            }
        } catch (_: Exception) {}
    }

    fun speak(ctx: Context, text: String, callback: (JSONObject) -> Unit) {
        val app = ctx.applicationContext
        val handler = Handler(Looper.getMainLooper())
        val clean = text.trim()
        if (clean.isEmpty()) {
            callback(JSONObject().put("ok", false).put("error", "teks kosong"))
            return
        }
        var answered = false
        val timeout = Runnable {
            if (!answered) {
                answered = true
                callback(JSONObject().put("ok", false)
                    .put("error", "TTS timeout (mesin tidak menjawab)"))
            }
        }
        handler.postDelayed(timeout, 8000)
        fun reply(o: JSONObject) {
            if (answered) return
            answered = true
            handler.removeCallbacks(timeout)
            callback(o)
        }
        fun doSpeak(t: TextToSpeech) {
            try {
                val res = t.setLanguage(Locale.getDefault())
                if (res == TextToSpeech.LANG_MISSING_DATA || res == TextToSpeech.LANG_NOT_SUPPORTED) {
                    t.setLanguage(Locale.US)
                }
                t.setSpeechRate(1.0f)
                val r = t.speak(clean.take(4000), TextToSpeech.QUEUE_FLUSH, null, "myosa")
                if (r == TextToSpeech.SUCCESS) {
                    reply(JSONObject().put("ok", true)
                        .put("result", "TTS dimulai (${clean.length} karakter)"))
                } else {
                    reply(JSONObject().put("ok", false)
                        .put("error", "mesin TTS menolak bicara (kode $r)"))
                }
            } catch (e: Exception) {
                reply(JSONObject().put("ok", false)
                    .put("error", "${e.javaClass.simpleName}: ${e.message}"))
            }
        }
        handler.post {
            try {
                val existing = activeTts
                if (existing != null && ttsReady) {
                    doSpeak(existing)
                } else {
                    activeTts = TextToSpeech(app) { status ->
                        handler.post {
                            if (status != TextToSpeech.SUCCESS) {
                                ttsReady = false
                                activeTts = null
                                reply(JSONObject().put("ok", false)
                                    .put("error", "mesin TTS tidak tersedia di perangkat ini"))
                            } else {
                                ttsReady = true
                                val t = activeTts
                                if (t != null) doSpeak(t)
                                else reply(JSONObject().put("ok", false)
                                    .put("error", "TTS hilang saat init"))
                            }
                        }
                    }
                }
            } catch (e: Exception) {
                reply(JSONObject().put("ok", false)
                    .put("error", "gagal membuat TTS: ${e.javaClass.simpleName}: ${e.message}"))
            }
        }
    }

    fun openUrl(ctx: Context, url: String): JSONObject = AppIntentManager.openUrl(ctx, url)

    fun dial(ctx: Context, number: String): JSONObject = AppIntentManager.dial(ctx, number)

    fun shareText(ctx: Context, text: String): JSONObject = AppIntentManager.shareText(ctx, text)

    fun cameraInfo(ctx: Context): JSONObject = CameraManagerModule.info(ctx)
}
