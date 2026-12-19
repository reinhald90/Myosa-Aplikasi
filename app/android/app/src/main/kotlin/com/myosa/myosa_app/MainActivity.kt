package com.myosa.myosa_app

import android.content.Context
import android.content.Intent
import android.os.Build
import android.provider.Settings
import android.text.TextUtils
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Jembatan Dart <-> Android.
 *
 * Channel: "myosa/device"
 *   status            -> {enabled, running, model, android, package}
 *   openSettings      -> buka halaman Aksesibilitas sistem
 *   run {action,args} -> jalankan satu aksi HP, kembalikan {ok, result} / {ok:false, error}
 *
 * Keamanan: tidak ada aksi yang berjalan tanpa layanan aksesibilitas aktif,
 * dan agent tetap harus mendapat izin user di kartu izin aplikasi.
 */
class MainActivity : FlutterActivity() {
    private val channelName = "myosa/device"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result -> handle(call, result) }
    }

    private fun isAccessibilityEnabled(): Boolean {
        val expected = "$packageName/${MyosaAccessibilityService::class.java.name}"
        val enabled = Settings.Secure.getString(
            contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES
        ) ?: return false
        val splitter = TextUtils.SimpleStringSplitter(':')
        splitter.setString(enabled)
        while (splitter.hasNext()) {
            if (splitter.next().equals(expected, ignoreCase = true)) return true
        }
        return false
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "status" -> result.success(mapOf(
                "enabled" to isAccessibilityEnabled(),
                "running" to (MyosaAccessibilityService.instance != null),
                "notifEnabled" to isNotificationAccessEnabled(),
                "notifRunning" to (MyosaNotificationService.instance != null),
                "model" to "${Build.MANUFACTURER} ${Build.MODEL}",
                "android" to Build.VERSION.SDK_INT,
                "package" to packageName
            ))

            "openSettings" -> {
                startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                result.success(true)
            }

            "openNotificationSettings" -> {
                startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                result.success(true)
            }

            "openApp" -> {
                val pkg = call.argument<String>("package") ?: ""
                if (pkg.isEmpty()) {
                    result.success(mapOf("ok" to false, "error" to "package kosong"))
                    return
                }
                try {
                    val intent = packageManager.getLaunchIntentForPackage(pkg)
                        ?: return result.success(mapOf("ok" to false, "error" to "aplikasi tidak ditemukan: $pkg"))
                    intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    startActivity(intent)
                    result.success(mapOf("ok" to true, "result" to "membuka $pkg"))
                } catch (e: Exception) {
                    result.success(mapOf("ok" to false, "error" to "${e.javaClass.simpleName}: ${e.message}"))
                }
            }

            "run" -> runAction(call, result)

            else -> result.notImplemented()
        }
    }

    /** Apakah layanan pembaca notifikasi sudah diizinkan user. */
    private fun isNotificationAccessEnabled(): Boolean {
        val flat = Settings.Secure.getString(contentResolver, "enabled_notification_listeners") ?: return false
        val expected = "$packageName/${MyosaNotificationService::class.java.name}"
        return flat.split(':').any { it.equals(expected, ignoreCase = true) }
    }

    private fun runAction(call: MethodCall, result: MethodChannel.Result) {
        val svc = MyosaAccessibilityService.instance
        val action = call.argument<String>("action") ?: ""
        val args = call.argument<Map<String, Any?>>("args") ?: emptyMap()

        if (action == "status") {
            result.success(mapOf("ok" to true, "result" to "enabled=${isAccessibilityEnabled()} running=${svc != null}"))
            return
        }
        if (svc == null) {
            result.success(mapOf("ok" to false,
                "error" to "Layanan aksesibilitas belum aktif. Buka Pengaturan > Aksesibilitas dan nyalakan Myosa Agent."))
            return
        }

        try {
            when (action) {
                "dump" -> result.success(mapOf("ok" to true, "result" to svc.dumpUi()))
                "find" -> result.success(mapOf("ok" to true,
                    "result" to svc.findNodes(args["text"] as? String ?: "")))
                "tap" -> ok(result, svc.tap(num(args, "x"), num(args, "y")))
                "long_press" -> ok(result, svc.longPress(num(args, "x"), num(args, "y")))
                "swipe" -> ok(result, svc.swipe(
                    num(args, "x1"), num(args, "y1"), num(args, "x2"), num(args, "y2"),
                    (args["duration_ms"] as? Number)?.toLong() ?: 300L))
                "scroll" -> ok(result, svc.scroll(args["direction"] as? String ?: "down"))
                "input_text" -> ok(result, svc.setTextOnFocused(args["text"] as? String ?: ""))
                "key" -> ok(result, svc.globalAction(args["key"] as? String ?: "back"))
                "notifications" -> result.success(mapOf("ok" to true,
                    "result" to notificationsSummary(args["text"] as? String ?: "")))
                else -> result.success(mapOf("ok" to false, "error" to "aksi tidak dikenal: $action"))
            }
        } catch (e: Exception) {
            result.success(mapOf("ok" to false, "error" to "${e.javaClass.simpleName}: ${e.message}"))
        }
    }

    private fun num(args: Map<String, Any?>, key: String): Int =
        (args[key] as? Number)?.toInt() ?: 0

    private fun ok(result: MethodChannel.Result, success: Boolean) {
        if (success) result.success(mapOf("ok" to true, "result" to "berhasil"))
        else result.success(mapOf("ok" to false, "error" to "aksi ditolak sistem (layar terkunci atau target tidak ada)"))
    }

    /**
     * Ringkasan notifikasi dari MyosaNotificationService.
     * Kalau izin belum diberikan, kembalikan pesan jelas (bukan data karangan)
     * plus penanda need_access supaya aplikasi bisa membuka Pengaturan.
     */
    private fun notificationsSummary(query: String): String {
        if (!isNotificationAccessEnabled()) {
            return "ERROR: izin akses notifikasi belum aktif. Buka Pengaturan > Aksesibilitas > " +
                "Myosa Agent > Akses notifikasi, lalu nyalakan."
        }
        val svc = MyosaNotificationService.instance
            ?: return "ERROR: layanan notifikasi belum tersambung. Tutup lalu buka lagi aplikasi " +
                "Myosa Agent, atau nyalakan ulang izin akses notifikasi."
        return svc.summary(query)
    }
}
