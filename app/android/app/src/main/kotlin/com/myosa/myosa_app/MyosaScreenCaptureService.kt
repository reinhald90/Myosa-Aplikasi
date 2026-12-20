package com.myosa.myosa_app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.PixelFormat
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.ImageReader
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.os.Looper
import android.util.DisplayMetrics
import android.view.WindowManager
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.atomic.AtomicBoolean

/**
 * MyosaScreenCaptureService — screenshot layar perangkat lewat MediaProjection.
 *
 * Aturan yang dipegang:
 *  - Selalu lewat dialog persetujuan Android (MediaProjectionManager.createScreenCaptureIntent).
 *    Tidak ada tangkapan diam-diam; kalau user menolak, hasilnya error yang jelas.
 *  - Selama proyeksi aktif ada notifikasi berjalan (wajib Android 10+) dengan
 *    tombol Stop, plus tombol Stop di aplikasi. Tidak bisa disembunyikan.
 *  - Tangkapan satu kali: VirtualDisplay dibuat, satu frame diambil, lalu ditutup.
 *  - Konten berflag FLAG_SECURE (mis. layar bank / DRM) tetap hitam; itu
 *    pembatasan Android dan TIDAK diakali.
 *
 * Hasil: PNG di filesDir/screenshots/, dikembalikan ke Dart lewat MethodChannel.
 */
class MyosaScreenCaptureService : Service() {

    companion object {
        const val CHANNEL_ID = "myosa_screen_capture"
        const val NOTIF_ID = 7301
        const val SCOPE_CHANNEL = "myosa/screen_capture"
        const val ACTION_STOP = "com.myosa.myosa_app.STOP_CAPTURE"

        /** Hasil tangkapan terakhir (dipanggil di main thread). */
        @Volatile var onResult: ((JSONObject) -> Unit)? = null

        /** Permintaan persetujuan yang sedang menunggu jawaban activity. */
        @Volatile var pendingConsent: Boolean = false

        @Volatile var projection: MediaProjection? = null
        @Volatile var running: Boolean = false

        private var resultCode: Int = 0
        private var resultData: Intent? = null
        private var ready = false

        fun isRunning(): Boolean = running && projection != null

        /** Simpan hasil dialog persetujuan sistem (dipanggil MainActivity). */
        fun onConsent(code: Int, data: Intent?) {
            pendingConsent = false
            if (code != android.app.Activity.RESULT_OK || data == null) {
                ready = false
                val cb = onResult
                onResult = null
                cb?.invoke(JSONObject().put("ok", false).put("error", "screen capture dibatalkan user"))
                return
            }
            resultCode = code
            resultData = data
            ready = true
            val ctx = appCtx
            if (ctx != null) {
                val i = Intent(ctx, MyosaScreenCaptureService::class.java)
                if (Build.VERSION.SDK_INT >= 26) ctx.startForegroundService(i) else ctx.startService(i)
            }
        }

        /** Proses yang punya activity, dipakai untuk memulai service. */
        @Volatile var appCtx: Context? = null

        fun stop(ctx: Context?) {
            try {
                projection?.stop()
            } catch (_: Exception) {
            }
            projection = null
            running = false
            ready = false
            ctx?.stopService(Intent(ctx, MyosaScreenCaptureService::class.java))
        }

        /**
         * Ambil satu screenshot. Memblokir thread pemanggil (dijalankan di
         * executor, bukan main thread) sampai frame diterima atau timeout.
         */
        fun captureBlocking(timeoutMs: Long = 6000): JSONObject {
            val p = projection
                ?: return JSONObject().put("ok", false)
                    .put("error", "screen capture belum aktif (butuh persetujuan Android)")
            val ctx = appCtx ?: return JSONObject().put("ok", false).put("error", "konteks aplikasi hilang")
            val wm = ctx.getSystemService(Context.WINDOW_SERVICE) as WindowManager
            val metrics = DisplayMetrics()
            @Suppress("DEPRECATION")
            wm.defaultDisplay.getRealMetrics(metrics)
            val w = metrics.widthPixels
            val h = metrics.heightPixels
            val dpi = metrics.densityDpi

            val reader = ImageReader.newInstance(w, h, PixelFormat.RGBA_8888, 2)
            var vd: VirtualDisplay? = null
            try {
                vd = p.createVirtualDisplay(
                    "myosa-shot", w, h, dpi,
                    DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR, reader.surface, null, null)
                val deadline = System.currentTimeMillis() + timeoutMs
                while (System.currentTimeMillis() < deadline) {
                    val image = reader.acquireLatestImage()
                    if (image != null) {
                        try {
                            val plane = image.planes[0]
                            val rowStride = plane.rowStride
                            val pixelStride = plane.pixelStride
                            val buf = plane.buffer
                            val rowPadding = rowStride - pixelStride * w
                            val bmpW = w + rowPadding / pixelStride
                            val bmp = Bitmap.createBitmap(bmpW, h, Bitmap.Config.ARGB_8888)
                            bmp.copyPixelsFromBuffer(buf)
                            val cropped = Bitmap.createBitmap(bmp, 0, 0, w, h)
                            val dir = File(ctx.filesDir, "screenshots").apply { mkdirs() }
                            val out = File(dir, "shot-${System.currentTimeMillis()}.png")
                            FileOutputStream(out).use { cropped.compress(Bitmap.CompressFormat.PNG, 100, it) }
                            bmp.recycle()
                            cropped.recycle()
                            return JSONObject().put("ok", true)
                                .put("path", out.absolutePath)
                                .put("bytes", out.length())
                                .put("width", w).put("height", h)
                        } finally {
                            image.close()
                        }
                    }
                    Thread.sleep(60)
                }
                return JSONObject().put("ok", false).put("error", "layar tidak menghasilkan frame (timeout)")
            } catch (e: Exception) {
                return JSONObject().put("ok", false)
                    .put("error", "${e.javaClass.simpleName}: ${e.message}")
            } finally {
                try {
                    vd?.release()
                } catch (_: Exception) {
                }
                reader.close()
            }
        }
    }

    private var callback: MediaProjection.Callback? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        appCtx = applicationContext
        createChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stop(this)
            return START_NOT_STICKY
        }
        startForeground(NOTIF_ID, notification())
        if (projection == null && ready) {
            val mpm = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
            val p = try {
                mpm.getMediaProjection(resultCode, resultData!!)
            } catch (e: Exception) {
                null
            }
            if (p == null) {
                running = false
                ready = false
                stopSelf()
                return START_NOT_STICKY
            }
            projection = p
            running = true
            val cb = object : MediaProjection.Callback() {
                override fun onStop() {
                    running = false
                    projection = null
                }
            }
            callback = cb
            // Android 14+ mewajibkan callback didaftarkan sebelum createVirtualDisplay.
            p.registerCallback(cb, Handler(Looper.getMainLooper()))
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        val p = projection
        callback?.let {
            try {
                p?.unregisterCallback(it)
            } catch (_: Exception) {
            }
        }
        try {
            p?.stop()
        } catch (_: Exception) {
        }
        projection = null
        running = false
        ready = false
        super.onDestroy()
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT >= 26) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "Screen capture", NotificationManager.IMPORTANCE_LOW))
        }
    }

    /** Notifikasi berjalan: indikator jujur bahwa layar sedang ditangkap. */
    private fun notification(): Notification {
        val stopIntent = PendingIntent.getService(
            this, 1, Intent(this, MyosaScreenCaptureService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val open = PendingIntent.getActivity(
            this, 2, Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val b = if (Build.VERSION.SDK_INT >= 26)
            Notification.Builder(this, CHANNEL_ID)
        else
            @Suppress("DEPRECATION") Notification.Builder(this)
        return b.setContentTitle("Myosa: screen capture aktif")
            .setContentText("Layar bisa ditangkap sampai kamu menekan Stop.")
            .setSmallIcon(R.drawable.ic_stat_myosa)
            .setContentIntent(open)
            .setOngoing(true)
            .addAction(Notification.Action.Builder(null, "Stop", stopIntent).build())
            .build()
    }
}
