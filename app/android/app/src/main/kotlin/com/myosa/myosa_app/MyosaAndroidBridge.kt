package com.myosa.myosa_app

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.BatteryManager
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.StatFs
import android.os.SystemClock
import android.os.VibrationEffect
import android.os.Vibrator
import android.speech.tts.TextToSpeech
import android.widget.Toast
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import org.json.JSONArray
import org.json.JSONObject
import java.util.Locale

/**
 * MyosaAndroidBridge — akses langsung ke API sistem Android.
 *
 * Ini lapisan integrasi utama Myosa: info perangkat, sensor, jaringan,
 * penyimpanan, izin, dan aksi Intent. Tidak butuh Termux maupun root.
 *
 * Setiap operasi melaporkan hasil sebenarnya: kalau izin belum ada atau
 * perangkat keras tidak tersedia, hasilnya `ok=false` dengan alasan jelas.
 */
object MyosaAndroidBridge {

    // Izin runtime yang relevan dengan fitur Myosa.
    val DANGEROUS_PERMISSIONS = listOf(
        android.Manifest.permission.CAMERA,
        android.Manifest.permission.ACCESS_FINE_LOCATION,
        android.Manifest.permission.ACCESS_COARSE_LOCATION,
        android.Manifest.permission.READ_CONTACTS,
        android.Manifest.permission.READ_SMS,
        "android.permission.POST_NOTIFICATIONS",
    )

    fun granted(ctx: Context, perm: String): Boolean =
        ContextCompat.checkSelfPermission(ctx, perm) == PackageManager.PERMISSION_GRANTED

    // ------------------------------------------------------------ info

    fun deviceInfo(ctx: Context): JSONObject {
        val o = JSONObject()
        o.put("manufacturer", Build.MANUFACTURER)
        o.put("brand", Build.BRAND)
        o.put("model", Build.MODEL)
        o.put("device", Build.DEVICE)
        o.put("product", Build.PRODUCT)
        o.put("hardware", Build.HARDWARE)
        o.put("android_version", Build.VERSION.RELEASE)
        o.put("sdk", Build.VERSION.SDK_INT)
        o.put("security_patch", if (Build.VERSION.SDK_INT >= 23) Build.VERSION.SECURITY_PATCH else "")
        o.put("uptime_ms", SystemClock.elapsedRealtime())
        o.put("package", ctx.packageName)

        val am = ctx.getSystemService(Context.ACTIVITY_SERVICE) as android.app.ActivityManager
        val mi = android.app.ActivityManager.MemoryInfo()
        am.getMemoryInfo(mi)
        o.put("ram_total", mi.totalMem)
        o.put("ram_avail", mi.availMem)
        o.put("ram_low", mi.lowMemory)
        o.put("cpu_cores", Runtime.getRuntime().availableProcessors())

        o.put("battery", battery(ctx))
        o.put("storage", storage(ctx))
        o.put("network", network(ctx))
        return o
    }

    fun battery(ctx: Context): JSONObject {
        val o = JSONObject()
        val bm = ctx.getSystemService(Context.BATTERY_SERVICE) as BatteryManager
        val pct = bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)
        o.put("level", pct) // persen
        val intent = ctx.registerReceiver(null, android.content.IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        if (intent != null) {
            val status = intent.getIntExtra(BatteryManager.EXTRA_STATUS, -1)
            o.put("charging", status == BatteryManager.BATTERY_STATUS_CHARGING ||
                status == BatteryManager.BATTERY_STATUS_FULL)
            o.put("plugged", intent.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) != 0)
            o.put("temperature_c", intent.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, 0) / 10.0)
            o.put("health", intent.getIntExtra(BatteryManager.EXTRA_HEALTH, -1))
            o.put("voltage_mv", intent.getIntExtra(BatteryManager.EXTRA_VOLTAGE, -1))
        }
        if (Build.VERSION.SDK_INT >= 21) {
            o.put("current_ua", bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CURRENT_NOW))
            o.put("charge_counter", bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CHARGE_COUNTER))
        }
        return o
    }

    fun storage(ctx: Context): JSONObject {
        val o = JSONObject()
        val data = StatFs(Environment.getDataDirectory().path)
        o.put("internal_total", data.blockCountLong * data.blockSizeLong)
        o.put("internal_free", data.availableBlocksLong * data.blockSizeLong)
        o.put("app_files_dir", ctx.filesDir.absolutePath)
        o.put("app_cache_dir", ctx.cacheDir.absolutePath)
        o.put("external_storage_state", Environment.getExternalStorageState())
        val ext = ctx.getExternalFilesDir(null)
        if (ext != null) {
            val ef = StatFs(ext.path)
            o.put("external_app_dir", ext.absolutePath)
            o.put("external_free", ef.availableBlocksLong * ef.blockSizeLong)
        }
        return o
    }

    fun network(ctx: Context): JSONObject {
        val o = JSONObject()
        val cm = ctx.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val active = cm.activeNetwork
        val caps = if (active != null) cm.getNetworkCapabilities(active) else null
        o.put("connected", caps != null)
        val types = JSONArray()
        if (caps != null) {
            if (caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) types.put("wifi")
            if (caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR)) types.put("cellular")
            if (caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)) types.put("ethernet")
            if (caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)) types.put("vpn")
            if (caps.hasTransport(NetworkCapabilities.TRANSPORT_BLUETOOTH)) types.put("bluetooth")
            o.put("internet_capability", caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET))
            o.put("validated", caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED))
            o.put("metered", !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED))
            o.put("downstream_kbps", caps.linkDownstreamBandwidthKbps)
            o.put("upstream_kbps", caps.linkUpstreamBandwidthKbps)
        }
        o.put("types", types)

        // SSID Wi-Fi hanya bisa dibaca dengan izin lokasi (batasan Android 8.1+).
        @Suppress("DEPRECATION")
        val wifi = ctx.applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        if (granted(ctx, android.Manifest.permission.ACCESS_FINE_LOCATION) ||
            granted(ctx, android.Manifest.permission.ACCESS_COARSE_LOCATION)) {
            @Suppress("DEPRECATION")
            val info = wifi.connectionInfo
            o.put("wifi_ssid", info?.ssid ?: "")
            o.put("wifi_rssi", info?.rssi ?: 0)
            o.put("wifi_link_mbps", info?.linkSpeed ?: 0)
        } else {
            o.put("wifi_ssid", "")
            o.put("wifi_note", "SSID butuh izin lokasi (batasan Android)")
        }
        return o
    }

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

    fun sensors(ctx: Context): JSONArray {
        val sm = ctx.getSystemService(Context.SENSOR_SERVICE) as SensorManager
        val arr = JSONArray()
        for (s in sm.getSensorList(Sensor.TYPE_ALL)) {
            arr.put(JSONObject()
                .put("name", s.name)
                .put("vendor", s.vendor)
                .put("type", s.type)
                .put("type_name", sensorTypeName(s.type))
                .put("version", s.version))
        }
        return arr
    }

    fun sensorTypeName(type: Int): String = when (type) {
        Sensor.TYPE_ACCELEROMETER -> "accelerometer"
        Sensor.TYPE_GYROSCOPE -> "gyroscope"
        Sensor.TYPE_PROXIMITY -> "proximity"
        Sensor.TYPE_LIGHT -> "light"
        Sensor.TYPE_MAGNETIC_FIELD -> "magnetometer"
        Sensor.TYPE_PRESSURE -> "pressure"
        Sensor.TYPE_GRAVITY -> "gravity"
        Sensor.TYPE_ROTATION_VECTOR -> "rotation"
        Sensor.TYPE_STEP_COUNTER -> "step_counter"
        Sensor.TYPE_AMBIENT_TEMPERATURE -> "temperature"
        Sensor.TYPE_RELATIVE_HUMIDITY -> "humidity"
        else -> "other($type)"
    }

    /** Baca satu nilai sensor (maks tunggu [timeoutMs]). */
    fun readSensor(ctx: Context, type: Int, timeoutMs: Long, callback: (JSONObject) -> Unit) {
        val sm = ctx.getSystemService(Context.SENSOR_SERVICE) as SensorManager
        val sensor = sm.getDefaultSensor(type)
        if (sensor == null) {
            callback(JSONObject().put("ok", false)
                .put("error", "sensor ${sensorTypeName(type)} tidak tersedia di perangkat ini"))
            return
        }
        val handler = Handler(Looper.getMainLooper())
        var done = false
        val listener = object : SensorEventListener {
            override fun onSensorChanged(e: SensorEvent) {
                if (done) return
                done = true
                sm.unregisterListener(this)
                handler.removeCallbacksAndMessages(null)
                val values = JSONArray()
                for (v in e.values) values.put(v.toDouble())
                callback(JSONObject().put("ok", true).put("type_name", sensorTypeName(type))
                    .put("values", values).put("timestamp_ns", e.timestamp))
            }

            override fun onAccuracyChanged(s: Sensor?, accuracy: Int) {}
        }
        sm.registerListener(listener, sensor, SensorManager.SENSOR_DELAY_NORMAL)
        handler.postDelayed({
            if (!done) {
                done = true
                sm.unregisterListener(listener)
                callback(JSONObject().put("ok", false)
                    .put("error", "sensor tidak mengirim data dalam ${timeoutMs}ms"))
            }
        }, timeoutMs.coerceIn(500, 10000))
    }

    // ------------------------------------------------------------ aksi

    fun toast(ctx: Context, text: String): JSONObject {
        Handler(Looper.getMainLooper()).post {
            Toast.makeText(ctx, text.take(300), Toast.LENGTH_SHORT).show()
        }
        return JSONObject().put("ok", true).put("result", "toast ditampilkan")
    }

    fun vibrate(ctx: Context, ms: Long): JSONObject {
        if (!granted(ctx, android.Manifest.permission.VIBRATE) &&
            ctx.checkSelfPermission(android.Manifest.permission.VIBRATE) != PackageManager.PERMISSION_GRANTED) {
            return JSONObject().put("ok", false).put("error", "izin VIBRATE tidak ada")
        }
        val v = ctx.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
        if (!v.hasVibrator()) return JSONObject().put("ok", false).put("error", "perangkat tidak punya vibrator")
        val d = ms.coerceIn(50, 2000)
        if (Build.VERSION.SDK_INT >= 26) {
            v.vibrate(VibrationEffect.createOneShot(d, VibrationEffect.DEFAULT_AMPLITUDE))
        } else {
            @Suppress("DEPRECATION")
            v.vibrate(d)
        }
        return JSONObject().put("ok", true).put("result", "getar ${d}ms")
    }

    fun notification(ctx: Context, title: String, text: String): JSONObject {
        if (Build.VERSION.SDK_INT >= 33 && !granted(ctx, "android.permission.POST_NOTIFICATIONS")) {
            return JSONObject().put("ok", false)
                .put("error", "izin POST_NOTIFICATIONS belum diberikan")
        }
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val ch = "myosa_native"
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(NotificationChannel(ch, "Myosa", NotificationManager.IMPORTANCE_DEFAULT))
        }
        val n = NotificationCompat.Builder(ctx, ch)
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle(title.take(80))
            .setContentText(text.take(300))
            .setAutoCancel(true)
            .build()
        nm.notify((SystemClock.elapsedRealtime() % 100000).toInt(), n)
        return JSONObject().put("ok", true).put("result", "notifikasi dikirim")
    }

    fun clipboardGet(ctx: Context): JSONObject {
        val cm = ctx.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        val text = cm.primaryClip?.getItemAt(0)?.coerceToText(ctx)?.toString() ?: ""
        return JSONObject().put("ok", true).put("result", text)
    }

    fun clipboardSet(ctx: Context, text: String): JSONObject {
        val cm = ctx.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        cm.setPrimaryClip(ClipData.newPlainText("myosa", text))
        return JSONObject().put("ok", true).put("result", "clipboard diisi ${text.length} karakter")
    }

    /** TTS butuh init asinkron; laporkan hasil sebenarnya. */
    fun speak(ctx: Context, text: String, callback: (JSONObject) -> Unit) {
        var tts: TextToSpeech? = null
        var answered = false
        val handler = Handler(Looper.getMainLooper())
        fun finish(o: JSONObject) {
            if (answered) return
            answered = true
            handler.removeCallbacksAndMessages(null)
            try { tts?.shutdown() } catch (_: Exception) {}
            callback(o)
        }
        tts = TextToSpeech(ctx) { status ->
            if (status != TextToSpeech.SUCCESS) {
                finish(JSONObject().put("ok", false).put("error", "mesin TTS tidak tersedia"))
            } else {
                tts?.language = Locale.getDefault()
                tts?.speak(text.take(1000), TextToSpeech.QUEUE_FLUSH, null, "myosa")
                handler.postDelayed({ finish(JSONObject().put("ok", true).put("result", "TTS dimulai")) }, 400)
            }
        }
        handler.postDelayed({ finish(JSONObject().put("ok", false).put("error", "TTS timeout")) }, 5000)
    }

    fun openUrl(ctx: Context, url: String): JSONObject {
        if (!url.startsWith("http://") && !url.startsWith("https://")) {
            return JSONObject().put("ok", false).put("error", "hanya URL http/https yang dibuka")
        }
        return try {
            ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            JSONObject().put("ok", true).put("result", "membuka $url")
        } catch (e: Exception) {
            JSONObject().put("ok", false).put("error", "${e.javaClass.simpleName}: ${e.message}")
        }
    }

    fun dial(ctx: Context, number: String): JSONObject {
        val clean = number.filter { it.isDigit() || it == '+' || it == '*' || it == '#' }
        if (clean.isEmpty()) return JSONObject().put("ok", false).put("error", "nomor kosong")
        return try {
            ctx.startActivity(Intent(Intent.ACTION_DIAL, Uri.parse("tel:$clean"))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            JSONObject().put("ok", true).put("result", "membuka panggilan ke $clean (user yang menekan panggil)")
        } catch (e: Exception) {
            JSONObject().put("ok", false).put("error", "${e.javaClass.simpleName}: ${e.message}")
        }
    }

    fun shareText(ctx: Context, text: String): JSONObject = try {
        val send = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_TEXT, text)
        }
        ctx.startActivity(Intent.createChooser(send, "Bagikan").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        JSONObject().put("ok", true).put("result", "dialog bagikan dibuka")
    } catch (e: Exception) {
        JSONObject().put("ok", false).put("error", "${e.javaClass.simpleName}: ${e.message}")
    }

    fun cameraInfo(ctx: Context): JSONObject {
        val has = ctx.packageManager.hasSystemFeature(PackageManager.FEATURE_CAMERA_ANY)
        val perm = granted(ctx, android.Manifest.permission.CAMERA)
        return JSONObject().put("available", has).put("permission", perm)
    }
}
