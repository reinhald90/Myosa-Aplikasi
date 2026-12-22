package com.myosa.myosa_app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import org.json.JSONObject
import java.util.concurrent.CopyOnWriteArrayList

/**
 * MyosaBackgroundService — Myosa jalan di latar belakang (v7.4.0).
 *
 * Foreground service (notifikasi permanen) supaya WebSocket perangkat,
 * task automasi, dan pengambilan berkas tidak dimatikan Android saat layar
 * mati. Semua pekerjaan dicatat ke riwayat (hasil nyata, bukan karangan).
 *
 * Dikendalikan lewat method channel `myosa/device`:
 *   backgroundStart / backgroundStop / backgroundStatus / backgroundHistory
 */
class MyosaBackgroundService : Service() {

    companion object {
        const val CHANNEL_ID = "myosa_background"
        const val NOTIF_ID = 4711

        @Volatile
        var running: Boolean = false
            private set

        @Volatile
        var startedAt: Long = 0
            private set

        @Volatile
        var lastResult: String = ""
            private set

        private val history = CopyOnWriteArrayList<JSONObject>()

        fun history(): List<JSONObject> = history.toList()

        fun start(ctx: Context): JSONObject = try {
            val i = Intent(ctx, MyosaBackgroundService::class.java)
            if (Build.VERSION.SDK_INT >= 26) ctx.startForegroundService(i) else ctx.startService(i)
            JSONObject().put("ok", true).put("result", "layanan latar belakang dimulai")
        } catch (e: Exception) {
            JSONObject().put("ok", false).put("error", "${e.javaClass.simpleName}: ${e.message}")
        }

        fun stop(ctx: Context): JSONObject = try {
            ctx.stopService(Intent(ctx, MyosaBackgroundService::class.java))
            JSONObject().put("ok", true).put("result", "layanan latar belakang dihentikan")
        } catch (e: Exception) {
            JSONObject().put("ok", false).put("error", "${e.javaClass.simpleName}: ${e.message}")
        }

        fun status(): JSONObject = JSONObject()
            .put("ok", true)
            .put("running", running)
            .put("started_at", startedAt)
            .put("uptime_s", if (running) (System.currentTimeMillis() - startedAt) / 1000 else 0)
            .put("last_result", lastResult)
            .put("history_count", history.size)

        /** Catat satu hasil pekerjaan latar belakang (dipanggil modul lain). */
        fun record(kind: String, ok: Boolean, detail: String) {
            val o = JSONObject()
                .put("ts", System.currentTimeMillis())
                .put("kind", kind)
                .put("ok", ok)
                .put("detail", detail.take(500))
            history.add(o)
            while (history.size > 50) history.removeAt(0)
            lastResult = detail.take(300)
            updateNotificationText(detail.take(120))
        }

        private var serviceRef: MyosaBackgroundService? = null

        private fun updateNotificationText(text: String) {
            try {
                serviceRef?.let { it.notifyText(text) }
            } catch (_: Exception) {
            }
        }
    }

    private var wakeLock: PowerManager.WakeLock? = null

    override fun onCreate() {
        super.onCreate()
        serviceRef = this
        running = true
        startedAt = System.currentTimeMillis()
        createChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val n = buildNotification("Myosa berjalan di latar belakang")
        try {
            if (Build.VERSION.SDK_INT >= 29) {
                startForeground(NOTIF_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
            } else {
                startForeground(NOTIF_ID, n)
            }
        } catch (e: Exception) {
            try {
                startForeground(NOTIF_ID, n)
            } catch (_: Exception) {
            }
        }
        try {
            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
            wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "myosa:background")
            wakeLock?.acquire(10 * 60 * 1000L)
        } catch (_: Exception) {
        }
        return START_STICKY
    }

    override fun onDestroy() {
        running = false
        serviceRef = null
        try {
            wakeLock?.release()
        } catch (_: Exception) {
        }
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun createChannel() {
        if (Build.VERSION.SDK_INT >= 26) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (nm.getNotificationChannel(CHANNEL_ID) == null) {
                val ch = NotificationChannel(
                    CHANNEL_ID, "Myosa latar belakang", NotificationManager.IMPORTANCE_LOW)
                ch.description = "Notifikasi saat Myosa bekerja di latar belakang"
                nm.createNotificationChannel(ch)
            }
        }
    }

    private fun buildNotification(text: String): Notification {
        val open = Intent(this, MainActivity::class.java)
        val pi = PendingIntent.getActivity(this, 0, open,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("Myosa Agent")
            .setContentText(text)
            .setSmallIcon(android.R.drawable.stat_notify_sync)
            .setOngoing(true)
            .setContentIntent(pi)
            .build()
    }

    private fun notifyText(text: String) {
        try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.notify(NOTIF_ID, buildNotification(text))
        } catch (_: Exception) {
        }
    }
}
