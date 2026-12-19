package com.myosa.myosa_app

import android.app.Notification
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import org.json.JSONArray
import org.json.JSONObject

/**
 * Pembaca notifikasi Myosa.
 *
 * Hanya menyimpan ringkasan di memori (maks [MAX]) untuk dibaca agent lewat
 * aksi phone "notifications". Tidak ada yang dikirim keluar dari HP kecuali
 * agent memintanya, dan hanya kalau layanan ini dinyalakan user sendiri di
 * Pengaturan > Aksesibilitas > Myosa Agent > Akses notifikasi.
 *
 * ponytail: ringkasan di memori saja (hilang saat proses mati). Pindah ke
 * SharedPreferences kalau perlu riwayat lintas restart.
 */
class MyosaNotificationService : NotificationListenerService() {

    companion object {
        @Volatile
        var instance: MyosaNotificationService? = null
        const val MAX = 40
    }

    private val items = ArrayDeque<JSONObject>()

    override fun onListenerConnected() {
        instance = this
        snapshot()
    }

    override fun onListenerDisconnected() {
        if (instance === this) instance = null
    }

    override fun onDestroy() {
        if (instance === this) instance = null
        super.onDestroy()
    }

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        add(sbn)
    }

    override fun onNotificationRemoved(sbn: StatusBarNotification) {
        synchronized(items) {
            items.removeAll { it.optString("key") == sbn.key }
        }
    }

    /** Muat notifikasi yang sudah ada saat listener baru tersambung. */
    private fun snapshot() {
        try {
            activeNotifications?.forEach { add(it) }
        } catch (_: Exception) {
        }
    }

    private fun add(sbn: StatusBarNotification) {
        if (sbn.packageName == packageName) return
        val n = sbn.notification ?: return
        val ex = n.extras ?: return
        val title = ex.getCharSequence(Notification.EXTRA_TITLE)?.toString()?.trim().orEmpty()
        val text = (ex.getCharSequence(Notification.EXTRA_TEXT)
            ?: ex.getCharSequence(Notification.EXTRA_BIG_TEXT))?.toString()?.trim().orEmpty()
        if (title.isEmpty() && text.isEmpty()) return

        val obj = JSONObject().apply {
            put("key", sbn.key)
            put("package", sbn.packageName)
            put("app", labelOf(sbn.packageName))
            put("title", title.take(120))
            put("text", text.take(400))
            put("time", sbn.postTime)
            put("ongoing", sbn.isOngoing)
        }
        synchronized(items) {
            items.removeAll { it.optString("key") == sbn.key }
            items.addLast(obj)
            while (items.size > MAX) items.removeFirst()
        }
    }

    private fun labelOf(pkg: String): String = try {
        val pm = packageManager
        pm.getApplicationLabel(pm.getApplicationInfo(pkg, 0)).toString()
    } catch (_: Exception) {
        pkg
    }

    /** Semua notifikasi tersimpan, terbaru dulu. */
    fun list(): JSONArray = synchronized(items) {
        JSONArray(items.reversed().toList())
    }

    /** Cari notifikasi yang judul/teks/aplikasinya memuat [needle]. */
    fun search(needle: String): JSONArray {
        val q = needle.trim().lowercase()
        if (q.isEmpty()) return list()
        val out = JSONArray()
        synchronized(items) {
            items.reversed().forEach { o ->
                val hay = (o.optString("app") + " " + o.optString("title") + " " + o.optString("text")).lowercase()
                if (hay.contains(q)) out.put(o)
            }
        }
        return out
    }

    /** Ringkasan teks siap ditampilkan ke agent. */
    fun summary(needle: String = ""): String {
        val arr = if (needle.isBlank()) list() else search(needle)
        if (arr.length() == 0) {
            return if (needle.isBlank()) "Tidak ada notifikasi tersimpan."
            else "Tidak ada notifikasi yang cocok dengan \"$needle\"."
        }
        val sb = StringBuilder("${arr.length()} notifikasi")
        if (needle.isNotBlank()) sb.append(" cocok \"$needle\"")
        sb.append(" (terbaru dulu):\n")
        for (i in 0 until minOf(arr.length(), 20)) {
            val o = arr.getJSONObject(i)
            sb.append("- [${o.optString("app")}] ")
            val t = o.optString("title")
            if (t.isNotEmpty()) sb.append(t).append(": ")
            sb.append(o.optString("text")).append("\n")
        }
        return sb.toString().trim()
    }
}
