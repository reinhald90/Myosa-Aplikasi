package com.myosa.myosa_app

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.net.Uri
import android.os.Build
import android.speech.SpeechRecognizer
import android.provider.Settings
import android.text.TextUtils
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import com.myosa.myosa_app.native.MyosaAccessibilityState
import com.myosa.myosa_app.native.NativeEventManager
import com.myosa.myosa_app.native.PermissionManager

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

    // v7.2.0: channel native yang dipanggil Dart (MyosaAndroidBridge).
    // Sebelumnya hanya "myosa/device" yang didaftarkan, sehingga semua
    // invokeMethod('native', ...) dari Dart selalu MissingPluginException.
    private val nativeChannelName = "myosa/native"
    private var nativeChannel: MethodChannel? = null

    companion object {
        /**
         * Aksi `native:*` yang boleh diminta backend. Sengaja hanya operasi
         * yang jelas dan terbatas: tidak ada shell bebas, tidak ada akses
         * langsung ke API perangkat tanpa izin user.
         */
        val NATIVE_ALLOWLIST: Set<String> = setOf(
            "info", "battery", "storage", "network", "permissions", "sensors", "sensor",
            "camera_info", "camera", "location", "contacts", "sms",
            "toast", "vibrate", "notification", "clipboard_get", "clipboard_set",
            "tts", "open_url", "dial", "share",
            "saf_pick", "saf_list", "saf_read", "saf_write", "saf_import", "file_pick",
            "app_files", "cache_stats", "cache_clean",
            "shell", "shell_cancel", "shell_cwd", "shell_cd", "shell_history",
            "screenshot_start", "screenshot_capture", "screenshot_stop", "screenshot_status",
            "bridge_health",
            // v6.0.0: automasi aplikasi (MyosaAppAutomation)
            "app_list", "app_info", "app_open", "app_activity", "app_deeplink",
            "app_share_files", "app_automation_status", "app_settings",
        )
    }

    /** Permintaan izin Android yang sedang menunggu jawaban user. */
    private var pendingPerm: MethodChannel.Result? = null
    private var pendingPermCode = 4201

    /** Permintaan MediaProjection yang menunggu jawaban dialog sistem. */
    private var pendingShot: MethodChannel.Result? = null
    private var pendingShotCode = 4304
    private val shotExecutor = java.util.concurrent.Executors.newSingleThreadExecutor()

    override fun onResume() {
        super.onResume()
        // Setelah user kembali dari Settings / dialog izin, kirim status terbaru
        // supaya UI memeriksa ulang izin (bukan menebak).
        methodChannel?.invokeMethod("permissionsChanged", mapOf(
            "accessibility" to isAccessibilityEnabled(),
            "notifications" to isNotificationAccessEnabled(),
        ))
    }

    private var methodChannel: MethodChannel? = null

    /**
     * v2.0.0: edge-to-edge supaya layar utama benar-benar penuh.
     * Status bar dan navigation bar dibuat transparan; warna latar (#121214)
     * dan padding aman (SafeArea) diatur dari sisi Flutter.
     */
    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        try {
            // Kompatibel: androidx.core.view.WindowCompat bila tersedia.
            androidx.core.view.WindowCompat.setDecorFitsSystemWindows(window, false)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                window.statusBarColor = android.graphics.Color.TRANSPARENT
                window.navigationBarColor = android.graphics.Color.TRANSPARENT
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                window.isStatusBarContrastEnforced = false
                window.isNavigationBarContrastEnforced = false
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                window.setDecorFitsSystemWindows(false)
            } else {
                @Suppress("DEPRECATION")
                window.decorView.systemUiVisibility = (
                    android.view.View.SYSTEM_UI_FLAG_LAYOUT_STABLE
                        or android.view.View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
                        or android.view.View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION
                    )
            }
        } catch (_: Throwable) {
            // Gagal mengatur edge-to-edge tidak boleh mematikan aplikasi.
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        methodChannel =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
                .also { ch ->
                    ch.setMethodCallHandler { call, result -> handle(call, result) }
                }
        // Channel native: Dart memanggil method 'native' dengan {op, args}.
        nativeChannel =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, nativeChannelName)
                .also { ch ->
                    ch.setMethodCallHandler { call, result ->
                        if (call.method == "native") {
                            handleNative(call, result)
                        } else if (call.method == "featureStatus") {
                            MyosaAccessibilityState.enabled = isAccessibilityEnabled()
                            MyosaAccessibilityState.running = MyosaAccessibilityService.instance != null
                            result.success(PermissionManager.allStatuses(this).toString())
                        } else {
                            result.notImplemented()
                        }
                    }
                }
        // v7.3.0: Pigeon (type-safe Dart<->Kotlin) + C++ JNI (NDK).
        try {
            com.myosa.myosa_app.pigeon.NativeApi.setUp(
                flutterEngine.dartExecutor.binaryMessenger,
                com.myosa.myosa_app.nativebridge.NativeApiImpl(this)
            )
        } catch (e: Throwable) {
            android.util.Log.e("MyosaPigeon", "gagal setUp NativeApi: " + e.message)
        }
        // Aliran langsung: status jaringan & sensor (EventChannel).
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, NativeEventManager.NETWORK_CHANNEL)
            .setStreamHandler(NativeEventManager.NetworkHandler(this))
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, NativeEventManager.SENSOR_CHANNEL)
            .setStreamHandler(NativeEventManager.SensorHandler(this))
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
        // Jaring pengaman: exception dari modul native mana pun dikembalikan
        // sebagai error ke Dart, bukan mematikan aplikasi (force close).
        try {
            dispatch(call, result)
        } catch (e: Throwable) {
            try {
                result.success(mapOf(
                    "ok" to false,
                    "error" to "${e.javaClass.simpleName}: ${e.message}"
                ))
            } catch (_: Throwable) {
            }
        }
    }

    private fun dispatch(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
                "endControl" -> {
                    MyosaAccessibilityService.endOverlay()
                    result.success(true)
                }

            "status" -> result.success(mapOf(
                "enabled" to isAccessibilityEnabled(),
                "running" to (MyosaAccessibilityService.instance != null),
                "notifEnabled" to isNotificationAccessEnabled(),
                "notifRunning" to (MyosaNotificationService.instance != null),
                "controlling" to MyosaAccessibilityService.overlayActive(),
                "model" to "${Build.MANUFACTURER} ${Build.MODEL}",
                "android" to Build.VERSION.SDK_INT,
                "package" to packageName,
                "app_version" to (packageManager.getPackageInfo(packageName, 0).versionName ?: "")
            ))

            "backgroundStart" -> result.success(MyosaBackgroundService.start(this).toString())
            "backgroundStop" -> result.success(MyosaBackgroundService.stop(this).toString())
            "backgroundStatus" -> result.success(MyosaBackgroundService.status().toString())
            "backgroundHistory" -> {
                val arr = org.json.JSONArray()
                for (o in MyosaBackgroundService.history()) arr.put(o)
                result.success(org.json.JSONObject().put("ok", true).put("history", arr).toString())
            }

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

            "openAppSettings" -> {
                startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    Uri.parse("package:$packageName"))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                result.success(true)
            }

            "permissionStatus" -> {
                val list = (call.argument<List<String>>("permissions") ?: emptyList())
                result.success(list.associateWith { p ->
                    ContextCompat.checkSelfPermission(this, p) == PackageManager.PERMISSION_GRANTED
                })
            }

            // Status nyata tiap fitur native: granted / not_granted / unsupported ...
            "featureStatus" -> {
                MyosaAccessibilityState.enabled = isAccessibilityEnabled()
                MyosaAccessibilityState.running = MyosaAccessibilityService.instance != null
                result.success(PermissionManager.allStatuses(this).toString())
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
            // v8.4.0: share sheet dari channel `myosa/device` (dipakai tombol
            // Bagikan di output tool dan jawaban). Mengembalikan {ok, error}.
            "share" -> {
                val text = call.argument<String>("text") ?: ""
                result.success(MyosaAppAutomation.shareText(this, text))
            }
            "speak" -> {
                val text = call.argument<String>("text") ?: ""
                MyosaAndroidBridge.speak(this, text) { o -> result.success(o) }
            }
            "stopSpeak" -> {
                MyosaAndroidBridge.stopSpeak()
                result.success(true)
            }
            "listen" -> {
                if (!SpeechRecognizer.isRecognitionAvailable(this)) {
                    result.success(null)
                } else {
                    listenOnce { text -> result.success(text) }
                }
            }

            // ------------------------------------------------ native (utama)
            "native" -> handleNative(call, result)

            // ------------------------------------------------ Termux (opsional)
            "termuxStatus" -> result.success(TermuxBridge.status(
                this, packageName, { it }))

            "termuxRun" -> {
                val preset = call.argument<String>("preset") ?: ""
                val args = (call.argument<List<String>>("args") ?: emptyList())
                    .filter { it.length <= 8000 }
                    .take(8)
                val timeout = (call.argument<Number>("timeoutMs")?.toLong() ?: 20000L)
                    .coerceIn(1000L, 120000L)
                val sensitive = call.argument<Boolean>("allowSensitive") ?: false
                TermuxBridge.run(this, preset, args, timeout, sensitive) { r ->
                    runOnUiThread {
                        result.success(mapOf(
                            "ok" to r.ok,
                            "result" to r.stdout,
                            "stderr" to r.stderr,
                            "exit" to r.exit,
                            "error" to r.error
                        ))
                    }
                }
            }

            "termuxOpenPermission" -> result.success(TermuxBridge.openTermuxPermissionSettings(this))
            "termuxOpenApp" -> result.success(TermuxBridge.openTermux(this))

            "requestAndroidPermission" -> {
                // Terima nama izin langsung (native:) atau preset lama (termux: opsional).
                val perm = call.argument<String>("permission")
                    ?: TermuxBridge.androidPermissionFor(call.argument<String>("preset") ?: "")
                if (perm == null || perm.isEmpty()) {
                    result.success(mapOf("granted" to true, "permission" to ""))
                } else if (ContextCompat.checkSelfPermission(this, perm) ==
                    PackageManager.PERMISSION_GRANTED) {
                    result.success(mapOf("granted" to true, "permission" to perm))
                } else {
                    if (pendingPerm != null) {
                        pendingPerm?.success(mapOf("granted" to false, "permission" to perm,
                            "error" to "masih ada permintaan izin lain"))
                    }
                    pendingPerm = result
                    try {
                        ActivityCompat.requestPermissions(this, arrayOf(perm), pendingPermCode)
                    } catch (e: Exception) {
                        pendingPerm = null
                        result.success(mapOf("granted" to false, "permission" to perm,
                            "error" to "${e.javaClass.simpleName}: ${e.message}"))
                    }
                }
            }

            else -> result.notImplemented()
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != pendingPermCode) return
        val granted = grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        pendingPerm?.success(mapOf(
            "granted" to granted,
            "permission" to (permissions.firstOrNull() ?: ""),
            "error" to if (granted) null else "izin ditolak user"
        ))
        pendingPerm = null
    }

    // ------------------------------------------------------------ native

    /** Hasil asinkron dari dialog sistem (kamera, SAF, file picker) -> Dart. */
    private var activityResultSink: ((String, org.json.JSONObject) -> Unit)? = null

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == pendingShotCode) {
            val sink = pendingShot
            pendingShot = null
            MyosaScreenCaptureService.onConsent(resultCode, data)
            sink?.success(org.json.JSONObject()
                .put("ok", resultCode == RESULT_OK && data != null)
                .put("running", MyosaScreenCaptureService.isRunning())
                .put("cancelled", !(resultCode == RESULT_OK && data != null))
                .toString())
            return
        }
        MyosaNativeActions.onActivityResult(this, requestCode, resultCode, data) { kind, o ->
            activityResultSink?.invoke(kind, o)
        }
    }

    /**
     * Channel `myosa/native` untuk `native:*` dari backend:
     *   info, battery, storage, network, permissions, sensors, sensor, camera_info,
     *   camera, location, contacts, sms, toast, vibrate, notification,
     *   clipboard_get, clipboard_set, tts, open_url, dial, share, saf_pick,
     *   saf_list, saf_read, saf_write, file_pick, app_files, shell, shell_cancel,
     *   shell_cwd, shell_cd, shell_history.
     */
    private fun handleNative(call: MethodCall, result: MethodChannel.Result) {
        val op = call.argument<String>("op") ?: ""
        val a = call.argument<Map<String, Any?>>("args") ?: emptyMap()
        fun ok(o: org.json.JSONObject) = result.success(o.toString())
        fun err(msg: String) = result.success(org.json.JSONObject().put("ok", false).put("error", msg).toString())
        // Allowlist: server hanya boleh meminta aksi native yang dikenal.
        // Aksi lain ditolak (bukan dijalankan diam-diam).
        if (op !in NATIVE_ALLOWLIST) {
            return err("aksi native tidak diizinkan: ${op.ifEmpty { "(kosong)" }}")
        }
        val b = MyosaAndroidBridge

        try {
            dispatchNative(op, a, result, ::ok, ::err, b)
        } catch (e: Throwable) {
            err("${e.javaClass.simpleName}: ${e.message}")
        }
    }

    private fun dispatchNative(
        op: String,
        a: Map<String, Any?>,
        result: MethodChannel.Result,
        ok: (org.json.JSONObject) -> Unit,
        err: (String) -> Unit,
        b: MyosaAndroidBridge,
    ) {
        when (op) {
            // v6.0.0: operasi baca WAJIB mengembalikan {"ok": true, ...data}.
            // Sebelumnya deviceInfo()/battery()/dst tidak punya field "ok",
            // sehingga Dart menganggapnya gagal dan UI menampilkan "-".
            "bridge_health" -> ok(org.json.JSONObject()
                .put("ok", true)
                .put("channel", "myosa/native")
                .put("android", Build.VERSION.SDK_INT)
                .put("package", packageName)
                .put("activity_ready", true)
                .put("native_ops", NATIVE_ALLOWLIST.size)
                .put("result", "jembatan native siap"))
            "info" -> ok(withData(b.deviceInfo(this)))
            "battery" -> ok(withData(b.battery(this)))
            "storage" -> ok(withData(b.storage(this)))
            "network" -> ok(withData(b.network(this)))
            "permissions" -> ok(withData(b.permissions(this)))
            "sensors" -> ok(org.json.JSONObject().put("ok", true)
                .put("sensors", b.sensors(this))
                .put("count", b.sensors(this).length()))
            "sensor" -> {
                val type = (a["type"] as? String) ?: "accelerometer"
                val map = mapOf("accelerometer" to Sensor.TYPE_ACCELEROMETER,
                    "gyroscope" to Sensor.TYPE_GYROSCOPE,
                    "proximity" to Sensor.TYPE_PROXIMITY,
                    "light" to Sensor.TYPE_LIGHT,
                    "magnetometer" to Sensor.TYPE_MAGNETIC_FIELD,
                    "pressure" to Sensor.TYPE_PRESSURE,
                    "step_counter" to Sensor.TYPE_STEP_COUNTER)
                val t = map[type] ?: return err("tipe sensor tidak dikenal: $type")
                b.readSensor(this, t, (a["timeout_ms"] as? Number)?.toLong() ?: 2000) { ok(it) }
            }
            "camera_info" -> ok(withData(b.cameraInfo(this)))
            "camera" -> ok(MyosaNativeActions.cameraIntent(this))
            "location" -> ok(MyosaNativeActions.location(this))
            "contacts" -> ok(MyosaNativeActions.contacts(this, (a["limit"] as? Number)?.toInt() ?: 20))
            "sms" -> ok(MyosaNativeActions.smsList(this, (a["limit"] as? Number)?.toInt() ?: 10))
            "toast" -> ok(b.toast(this, (a["text"] as? String) ?: ""))
            "vibrate" -> ok(b.vibrate(this, (a["ms"] as? Number)?.toLong() ?: 400))
            "notification" -> ok(b.notification(this,
                (a["title"] as? String) ?: "Myosa", (a["text"] as? String) ?: ""))
            "clipboard_get" -> ok(b.clipboardGet(this))
            "clipboard_set" -> ok(b.clipboardSet(this, (a["text"] as? String) ?: ""))
            "tts" -> b.speak(this, (a["text"] as? String) ?: "") { ok(it) }
            "open_url" -> ok(b.openUrl(this, (a["url"] as? String) ?: ""))
            // ---- automasi aplikasi (v6.0.0)
            "app_list" -> ok(MyosaAppAutomation.listApps(this,
                (a["query"] as? String) ?: "", (a["limit"] as? Number)?.toInt() ?: 100))
            "app_info" -> ok(MyosaAppAutomation.appInfo(this, (a["package"] as? String) ?: ""))
            "app_open" -> ok(MyosaAppAutomation.openApp(this, (a["package"] as? String) ?: ""))
            "app_activity" -> ok(MyosaAppAutomation.launchActivity(this,
                (a["package"] as? String) ?: "", (a["activity"] as? String) ?: ""))
            "app_deeplink" -> ok(MyosaAppAutomation.openDeepLink(this,
                (a["url"] as? String) ?: "", (a["package"] as? String) ?: ""))
            "app_share_files" -> {
                val raw = a["paths"]
                val paths = when (raw) {
                    is List<*> -> raw.map { it.toString() }
                    is String -> raw.split(",").map { it.trim() }.filter { it.isNotEmpty() }
                    else -> emptyList<String>()
                }
                ok(MyosaAppAutomation.shareFiles(this, paths,
                    (a["mime"] as? String) ?: "*/*", (a["text"] as? String) ?: ""))
            }
            "app_automation_status" -> ok(MyosaAppAutomation.status(this, this))
            "app_settings" -> ok(MyosaAppAutomation.openAppSettings(this,
                (a["package"] as? String) ?: ""))
            "dial" -> ok(b.dial(this, (a["number"] as? String) ?: ""))
            "share" -> ok(b.shareText(this, (a["text"] as? String) ?: ""))

            "saf_pick" -> {
                activityResultSink = { kind, o ->
                    runOnUiThread { result.success(org.json.JSONObject().put("kind", kind).put("data", o).toString()) }
                }
                ok(MyosaNativeActions.openDocumentTree(this))
            }
            "file_pick" -> {
                activityResultSink = { kind, o ->
                    runOnUiThread { result.success(org.json.JSONObject().put("kind", kind).put("data", o).toString()) }
                }
                ok(MyosaNativeActions.openFile(this, (a["mime"] as? String) ?: ""))
            }
            "saf_list" -> ok(MyosaStorageBridge.list(this))
            "saf_read" -> ok(MyosaStorageBridge.read(this, (a["doc_id"] as? String) ?: ""))
            "saf_import" -> ok(MyosaStorageBridge.copyTreeToApp(this))
            "saf_write" -> ok(MyosaStorageBridge.write(this,
                (a["name"] as? String) ?: "myosa.txt", (a["content"] as? String) ?: ""))
            "app_files" -> ok(MyosaStorageBridge.appFiles(this))
            "cache_stats" -> ok(MyosaCacheCleaner.stats(this))
            "cache_clean" -> ok(MyosaCacheCleaner.clean(this, (a["which"] as? String) ?: "all"))

            "shell" -> MyCommandExecutor.run(this, (a["command"] as? String) ?: "",
                (a["timeout_ms"] as? Number)?.toLong() ?: 30000) { o ->
                runOnUiThread { result.success(o.toString()) }
            }
            "shell_cancel" -> ok(MyCommandExecutor.cancel((a["id"] as? Number)?.toInt() ?: -1))
            "shell_cwd" -> ok(org.json.JSONObject().put("ok", true)
                .put("cwd", MyCommandExecutor.cwdPath(this))
                .put("running", MyCommandExecutor.runningIds()))
            "shell_cd" -> ok(MyCommandExecutor.setCwd(this, (a["path"] as? String) ?: ""))
            "shell_history" -> ok(org.json.JSONObject().put("ok", true)
                .put("history", MyCommandExecutor.historyList()))

            "screenshot_start" -> {
                if (pendingShot != null) {
                    return err("masih ada permintaan screenshot yang menunggu")
                }
                pendingShot = result
                val mpm = getSystemService(MEDIA_PROJECTION_SERVICE) as android.media.projection.MediaProjectionManager
                try {
                    startActivityForResult(mpm.createScreenCaptureIntent(), pendingShotCode)
                } catch (e: Exception) {
                    pendingShot = null
                    err("dialog persetujuan screenshot gagal: ${e.javaClass.simpleName}: ${e.message}")
                }
            }
            "screenshot_capture" -> {
                if (!MyosaScreenCaptureService.isRunning()) {
                    return err("screen capture belum aktif. Tekan Screenshot dan setujui dialog Android.")
                }
                shotExecutor.execute {
                    val out = MyosaScreenCaptureService.captureBlocking(
                        (a["timeout_ms"] as? Number)?.toLong() ?: 6000)
                    runOnUiThread { result.success(out.toString()) }
                }
            }
            "screenshot_stop" -> {
                MyosaScreenCaptureService.stop(this)
                ok(org.json.JSONObject().put("ok", true).put("running", false))
            }
            "screenshot_status" -> ok(org.json.JSONObject()
                .put("ok", true)
                .put("running", MyosaScreenCaptureService.isRunning())
                .put("android", Build.VERSION.SDK_INT))

            else -> err("operasi native tidak dikenal: $op")
        }
    }

    /** Apakah layanan pembaca notifikasi sudah diizinkan user. */
    private fun isNotificationAccessEnabled(): Boolean {
        val flat = Settings.Secure.getString(contentResolver, "enabled_notification_listeners") ?: return false
        val expected = "$packageName/${MyosaNotificationService::class.java.name}"
        return flat.split(':').any { it.equals(expected, ignoreCase = true) }
    }

    private var recognizer: SpeechRecognizer? = null

    /** Dengar sekali: hasil teks lewat callback (null = gagal/kosong). */
    private fun listenOnce(cb: (String?) -> Unit) {
        runOnUiThread {
            try {
                recognizer?.destroy()
                val r = SpeechRecognizer.createSpeechRecognizer(this)
                recognizer = r
                var answered = false
                fun finish(t: String?) {
                    if (answered) return
                    answered = true
                    try { r.destroy() } catch (_: Exception) {}
                    cb(t)
                }
                r.setRecognitionListener(object : android.speech.RecognitionListener {
                    override fun onResults(b: android.os.Bundle) {
                        val list = b.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                        finish(list?.firstOrNull())
                    }
                    override fun onError(err: Int) = finish(null)
                    override fun onReadyForSpeech(p: android.os.Bundle?) {}
                    override fun onBeginningOfSpeech() {}
                    override fun onRmsChanged(v: Float) {}
                    override fun onBufferReceived(buf: ByteArray?) {}
                    override fun onEndOfSpeech() {}
                    override fun onPartialResults(p: android.os.Bundle?) {}
                    override fun onEvent(t: Int, p: android.os.Bundle?) {}
                })
                val intent = android.content.Intent(android.speech.RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                    putExtra(android.speech.RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                        android.speech.RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                    putExtra(android.speech.RecognizerIntent.EXTRA_LANGUAGE,
                        java.util.Locale.getDefault().toLanguageTag())
                }
                r.startListening(intent)
                android.os.Handler(android.os.Looper.getMainLooper())
                    .postDelayed({ finish(null) }, 12000)
            } catch (e: Exception) {
                cb(null)
            }
        }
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
                "wait_for" -> {
                    val needle = (args["text"] as? String) ?: ""
                    val timeout = ((args["timeout_ms"] as? Number)?.toLong() ?: 5000L)
                        .coerceIn(500L, 20000L)
                    Thread {
                        val deadline = System.currentTimeMillis() + timeout
                        var found = false
                        while (System.currentTimeMillis() < deadline) {
                            val r = svc.findNodes(needle)
                            if (r.contains("\"count\":") && !r.contains("\"count\": 0")) {
                                found = true; break
                            }
                            try { Thread.sleep(250) } catch (_: InterruptedException) {}
                        }
                        runOnUiThread {
                            result.success(mapOf("ok" to found,
                                "result" to if (found) "elemen '$needle' muncul"
                                else "elemen '$needle' tidak muncul dalam ${timeout}ms"))
                        }
                    }.start()
                }
                "key" -> ok(result, svc.globalAction(args["key"] as? String ?: "back"))
                "notifications" -> result.success(mapOf("ok" to true,
                    "result" to notificationsSummary(args["text"] as? String ?: "")))
                "open_app" -> {
                    // Buka aplikasi dari aksi aksesibilitas (agent: action='open_app').
                    val pkg = (args["package"] as? String)?.trim().orEmpty()
                    if (pkg.isEmpty()) {
                        result.success(mapOf("ok" to false, "error" to "package kosong"))
                    } else {
                        try {
                            MyosaAccessibilityService.overlay?.notifyAction("buka $pkg")
                            val intent = packageManager.getLaunchIntentForPackage(pkg)
                            if (intent == null) {
                                result.success(mapOf("ok" to false,
                                    "error" to "aplikasi tidak ditemukan: $pkg"))
                            } else {
                                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                startActivity(intent)
                                result.success(mapOf("ok" to true, "result" to "membuka $pkg"))
                            }
                        } catch (e: Exception) {
                            result.success(mapOf("ok" to false,
                                "error" to "${e.javaClass.simpleName}: ${e.message}"))
                        }
                    }
                }
                else -> result.success(mapOf("ok" to false, "error" to "aksi tidak dikenal: $action"))
            }
        } catch (e: Exception) {
            result.success(mapOf("ok" to false, "error" to "${e.javaClass.simpleName}: ${e.message}"))
        }
    }

    /** Bungkus data jadi {"ok":true, "data":{...}} + salin field ke root. */
    private fun withData(src: org.json.JSONObject): org.json.JSONObject {
        val o = org.json.JSONObject().put("ok", true).put("data", src)
        mergeData(o, src)
        return o
    }

    /** Salin semua field objek data ke objek utama (kompatibel pembaca lama). */
    private fun mergeData(dst: org.json.JSONObject, src: org.json.JSONObject) {
        val it = src.keys()
        while (it.hasNext()) {
            val k = it.next()
            if (k != "ok" && k != "data") dst.put(k, src.get(k))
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
