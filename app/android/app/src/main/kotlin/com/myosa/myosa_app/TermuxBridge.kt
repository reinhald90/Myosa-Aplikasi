package com.myosa.myosa_app

import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import androidx.core.content.ContextCompat
import org.json.JSONObject
import java.util.concurrent.atomic.AtomicInteger

/**
 * TermuxBridge — menjalankan perintah Termux:API dari aplikasi.
 *
 * Keamanan:
 *  - Hanya preset di [PRESETS] yang boleh jalan. Tidak ada shell bebas.
 *  - Perintah dikirim ke Termux lewat Intent RUN_COMMAND (butuh izin
 *    com.termux.permission.RUN_COMMAND yang diberikan user).
 *  - Butuh izin runtime Android untuk kamera/lokasi/kontak/SMS; kalau belum
 *    ada, kembalikan error jelas (tidak pernah mengaku berhasil).
 *  - Preset sensitif wajib diaktifkan user lewat toggle "izinkan aksi sensitif".
 */
object TermuxBridge {

    const val TERMUX_PKG = "com.termux"
    private const val RUN_PERM = "com.termux.permission.RUN_COMMAND"
    private const val BIN = "/data/data/com.termux/files/usr/bin/"

    /** preset -> (argv, butuh izin android, sensitif) */
    data class Preset(val argv: List<String>, val perm: String? = null, val sensitive: Boolean = false)

    val PRESETS: Map<String, Preset> = mapOf(
        // --- hanya baca, aman
        "device_info" to Preset(listOf(BIN + "termux-telephony-deviceinfo")),
        "battery" to Preset(listOf(BIN + "termux-battery-status")),
        "storage" to Preset(listOf("/system/bin/df", "-h", "/data")),
        "network" to Preset(listOf(BIN + "termux-wifi-connectioninfo")),
        "sensors" to Preset(listOf(BIN + "termux-sensor", "-l")),
        "sensor" to Preset(listOf(BIN + "termux-sensor", "-n", "1")),
        "audio_info" to Preset(listOf(BIN + "termux-audio-info")),
        "clipboard_get" to Preset(listOf(BIN + "termux-clipboard-get"), sensitive = true),

        // --- aksi nyata
        "toast" to Preset(listOf(BIN + "termux-toast")),
        "vibrate" to Preset(listOf(BIN + "termux-vibrate", "-d", "400")),
        "notification" to Preset(listOf(BIN + "termux-notification")),
        "clipboard_set" to Preset(listOf(BIN + "termux-clipboard-set"), sensitive = true),
        "tts" to Preset(listOf(BIN + "termux-tts-speak"), sensitive = true),

        // --- izin Android
        "camera_photo" to Preset(
            listOf(BIN + "termux-camera-photo", "-c", "0", "/data/data/com.termux/files/home/myosa-cam.jpg"),
            android.Manifest.permission.CAMERA, sensitive = true,
        ),
        "location" to Preset(
            listOf(BIN + "termux-location", "-p", "network"),
            android.Manifest.permission.ACCESS_FINE_LOCATION, sensitive = true,
        ),
        "contacts" to Preset(
            listOf(BIN + "termux-contact-list"),
            android.Manifest.permission.READ_CONTACTS, sensitive = true,
        ),
        "sms_list" to Preset(
            listOf(BIN + "termux-sms-list", "-l", "10"),
            android.Manifest.permission.READ_SMS, sensitive = true,
        ),

        // --- backend sekunder (Termux sebagai runtime Linux di HP) ---
        "termux_bash" to Preset(listOf(BIN + "bash"), sensitive = true),
        "termux_sh" to Preset(listOf(BIN + "sh"), sensitive = true),
    )

    private val seq = AtomicInteger(1)

    data class Result(val ok: Boolean, val stdout: String, val stderr: String, val exit: Int, val error: String?)

    // ------------------------------------------------------------ status

    fun installed(ctx: Context): Boolean = try {
        ctx.packageManager.getPackageInfo(TERMUX_PKG, 0)
        true
    } catch (_: PackageManager.NameNotFoundException) {
        false
    }

    fun hasRunPermission(ctx: Context): Boolean =
        ContextCompat.checkSelfPermission(ctx, RUN_PERM) == PackageManager.PERMISSION_GRANTED

    fun status(ctx: Context, packageName: String, json: (String) -> String): String {
        val o = JSONObject()
        o.put("termux_installed", installed(ctx))
        o.put("run_command_permission", hasRunPermission(ctx))
        o.put("presets", JSONObject(PRESETS.mapValues { (_, p) ->
            JSONObject().put("sensitive", p.sensitive).put("android_permission", p.perm ?: "")
        }))
        return o.toString()
    }

    fun fingerprint(ctx: Context, packageName: String): String {
        val pm = ctx.packageManager
        val install = when (pm.getInstallSourceInfo(packageName).installingPackageName) {
            "com.android.vending" -> "play"
            "com.google.android.packageinstaller", "com.android.packageinstaller" -> "sideload"
            else -> pm.getInstallSourceInfo(packageName).installingPackageName ?: "unknown"
        }
        return install
    }

    // ------------------------------------------------------------ izin Termux

    /**
     * Termux memakai izin normal (bukan dangerous), jadi tidak bisa diminta
     * lewat dialog runtime biasa. Cara resmi: buka halaman izin aplikasi Termux
     * atau minta user mengaktifkan "Allow external apps" di Termux sendiri.
     */
    fun openTermuxPermissionSettings(ctx: Context): Boolean {
        if (!installed(ctx)) return false
        val intents = listOf(
            Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.parse("package:$TERMUX_PKG")),
            Intent(Intent.ACTION_VIEW, Uri.parse("https://termux.dev/en/")),
        )
        for (i in intents) {
            i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            try {
                ctx.startActivity(i)
                return true
            } catch (_: Exception) {
            }
        }
        return false
    }

    fun openTermux(ctx: Context): Boolean {
        val i = ctx.packageManager.getLaunchIntentForPackage(TERMUX_PKG) ?: return false
        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        ctx.startActivity(i)
        return true
    }

    // ------------------------------------------------------------ eksekusi

    fun run(
        ctx: Context,
        preset: String,
        extraArgs: List<String>,
        timeoutMs: Long,
        allowSensitive: Boolean,
        callback: (Result) -> Unit,
    ) {
        val p = PRESETS[preset]
            ?: return callback(Result(false, "", "", -1, "preset tidak dikenal: $preset"))

        if (!installed(ctx)) {
            return callback(Result(false, "", "", -1,
                "Termux belum terpasang. Pasang Termux dari F-Droid, lalu Termux:API."))
        }
        if (!hasRunPermission(ctx)) {
            return callback(Result(false, "", "", -1,
                "Izin RUN_COMMAND Termux belum diberikan. Buka Phone > Izin Termux."))
        }
        if (p.sensitive && !allowSensitive) {
            return callback(Result(false, "", "", -1,
                "aksi sensitif '$preset' dimatikan. Aktifkan 'izinkan aksi sensitif' di tab HP."))
        }
        p.perm?.let { perm ->
            if (ContextCompat.checkSelfPermission(ctx, perm) != PackageManager.PERMISSION_GRANTED) {
                return callback(Result(false, "", "", -1,
                    "izin Android $perm belum diberikan. Minta izin dulu dari tab HP."))
            }
        }

        val argv = (p.argv + extraArgs).toTypedArray()
        val id = seq.getAndIncrement()
        // Nonce acak: receiver dinamis harus exported (Termux beda UID),
        // jadi action dibuat tidak bisa ditebak aplikasi lain.
        val nonce = java.util.UUID.randomUUID().toString().replace("-", "").take(16)
        val action = "com.myosa.TERMUX_RESULT.$id.$nonce"
        val out = arrayOfNulls<Result>(1)

        val receiver = object : BroadcastReceiver() {
            override fun onReceive(c: Context?, intent: Intent?) {
                val bundle: Bundle = intent?.getBundleExtra("result") ?: Bundle()
                val stdout = bundle.getString("stdout") ?: ""
                val stderr = bundle.getString("stderr") ?: ""
                val exit = bundle.getInt("exitCode", -1)
                val err = bundle.getString("errMsg")
                val ok = exit == 0 && err == null
                out[0] = Result(ok, stdout, stderr, exit, err ?: if (exit != 0) "exit $exit" else null)
                synchronized(out) { (out as Object).notifyAll() }
            }
        }

        val filter = IntentFilter(action)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            // Termux mengirim broadcast dari UID lain, jadi NOT_EXPORTED akan
            // membuang hasilnya. Nonce acak di action mencegah aplikasi lain
            // memalsukan hasil.
            ctx.registerReceiver(receiver, filter, Context.RECEIVER_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            ctx.registerReceiver(receiver, filter)
        }

        val pi = PendingIntent.getBroadcast(
            ctx, id, Intent(action).setPackage(ctx.packageName),
            PendingIntent.FLAG_ONE_SHOT or PendingIntent.FLAG_UPDATE_CURRENT or
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0,
        )

        val intent = Intent().apply {
            setClassName(TERMUX_PKG, "com.termux.app.RunCommandService")
            this.action = "com.termux.RUN_COMMAND"
            putExtra("com.termux.RUN_COMMAND_PATH", argv[0])
            putExtra("com.termux.RUN_COMMAND_ARGUMENTS", argv.copyOfRange(1, argv.size))
            putExtra("com.termux.RUN_COMMAND_WORKDIR", "/data/data/com.termux/files/home")
            putExtra("com.termux.RUN_COMMAND_BACKGROUND", true)
            putExtra("com.termux.RUN_COMMAND_SESSION_ACTION", "0")
            putExtra("com.termux.RUN_COMMAND_COMMAND_LABEL", "myosa:$preset")
            putExtra("com.termux.RUN_COMMAND_PENDING_INTENT", pi)
        }

        var replied = false
        val reply = { r: Result ->
            if (!replied) {
                replied = true
                try { ctx.unregisterReceiver(receiver) } catch (_: Exception) {}
                callback(r)
            }
        }

        try {
            ctx.startService(intent)
        } catch (e: Exception) {
            return reply(Result(false, "", "", -1,
                "gagal menghubungi Termux: ${e.javaClass.simpleName}: ${e.message}"))
        }

        // tunggu hasil siaran dari Termux
        val deadline = System.currentTimeMillis() + timeoutMs
        val handler = Handler(Looper.getMainLooper())
        fun poll() {
            val r = out[0]
            if (r != null) {
                reply(r)
            } else if (System.currentTimeMillis() >= deadline) {
                reply(Result(false, "", "", -1,
                    "Termux tidak menjawab dalam ${timeoutMs / 1000}s. Pastikan Termux:API terpasang."))
            } else {
                handler.postDelayed({ poll() }, 200)
            }
        }
        handler.postDelayed({ poll() }, 250)
    }

    /** Minta izin runtime Android untuk preset tertentu. */
    fun androidPermissionFor(preset: String): String? = PRESETS[preset]?.perm
}
