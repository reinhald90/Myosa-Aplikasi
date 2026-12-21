package com.myosa.myosa_app

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.graphics.Path
import android.os.Build
import android.os.Bundle
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import org.json.JSONArray
import org.json.JSONObject

/**
 * Layanan aksesibilitas Myosa.
 *
 * Tugas: memberi agent kemampuan melihat pohon UI dan melakukan tap/ketik/scroll.
 * Semua aksi tetap harus disetujui user di layar aplikasi (kartu izin),
 * dan layanan ini hanya aktif kalau user menyalakannya sendiri di
 * Pengaturan > Aksesibilitas.
 */
class MyosaAccessibilityService : AccessibilityService() {

    companion object {
        @Volatile
        var instance: MyosaAccessibilityService? = null
        const val MAX_NODES = 400

        /** Penanda di layar saat agent mengendalikan HP (null bila belum dibuat). */
        @Volatile
        var overlay: MyosaControlOverlay? = null

        fun overlayActive(): Boolean = overlay?.active == true

        /** Dipanggil saat giliran agent selesai: matikan penanda kendali. */
        fun endOverlay() {
            overlay?.endControl()
        }
    }

    override fun onServiceConnected() {
        super.onServiceConnected()
        instance = this
        if (overlay == null) overlay = MyosaControlOverlay(this)
    }

    override fun onDestroy() {
        overlay?.hide()
        if (instance === this) instance = null
        super.onDestroy()
    }

    /** Beri tahu user (lewat overlay) bahwa Myosa sedang menjalankan aksi ini. */
    private fun mark(action: String) {
        overlay?.notifyAction(action)
    }

    override fun onInterrupt() {}

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        // Tidak menyadap isi event; agent meminta dump secara eksplisit.
    }

    // ------------------------------------------------------------------ lihat layar

    fun rootNodeSafe(): AccessibilityNodeInfo? = rootInActiveWindow

    /** Pohon UI ringkas: teks, id, kelas, koordinat layar, dan apakah bisa diklik. */
    fun dumpUi(): String {
        mark("lihat layar")
        val root = rootInActiveWindow ?: return "ERROR: tidak ada jendela aktif"
        val sb = StringBuilder()
        val pkg = root.packageName?.toString() ?: "?"
        sb.append("paket: ").append(pkg).append('\n')
        val counter = intArrayOf(0)
        walk(root, sb, 0, counter)
        if (counter[0] >= MAX_NODES) sb.append("...(dipotong di ").append(MAX_NODES).append(" node)\n")
        return sb.toString()
    }

    private fun walk(n: AccessibilityNodeInfo?, sb: StringBuilder, depth: Int, counter: IntArray) {
        if (n == null || counter[0] >= MAX_NODES) return
        counter[0]++
        val label = buildLabel(n)
        if (label.isNotEmpty()) {
            sb.append("  ".repeat(depth.coerceAtMost(12))).append(label).append('\n')
        }
        for (i in 0 until n.childCount) {
            walk(n.getChild(i), sb, depth + 1, counter)
        }
    }

    private fun buildLabel(n: AccessibilityNodeInfo): String {
        val text = n.text?.toString()?.trim().orEmpty()
        val desc = n.contentDescription?.toString()?.trim().orEmpty()
        val id = n.viewIdResourceName?.substringAfterLast('/').orEmpty()
        val cls = n.className?.toString()?.substringAfterLast('.').orEmpty()
        if (text.isEmpty() && desc.isEmpty() && id.isEmpty() && !n.isClickable && !n.isEditable) return ""
        val r = android.graphics.Rect()
        n.getBoundsInScreen(r)
        val cx = (r.left + r.right) / 2
        val cy = (r.top + r.bottom) / 2
        val parts = mutableListOf<String>()
        parts.add(cls.ifEmpty { "Node" })
        if (id.isNotEmpty()) parts.add("#$id")
        if (text.isNotEmpty()) parts.add("\"${text.take(120)}\"")
        if (desc.isNotEmpty() && desc != text) parts.add("desc=\"${desc.take(80)}\"")
        if (n.isClickable) parts.add("klik")
        if (n.isEditable) parts.add("input")
        if (n.isScrollable) parts.add("scroll")
        parts.add("[$cx,$cy]")
        return parts.joinToString(" ")
    }

    /** Cari node berdasarkan teks/desc, kembalikan JSON berisi koordinat tengah. */
    fun findNodes(needle: String): String {
        mark("cari \"$needle\"")
        val root = rootInActiveWindow ?: return "ERROR: tidak ada jendela aktif"
        val hits = JSONArray()
        val counter = intArrayOf(0)
        search(root, needle.lowercase(), hits, counter)
        val obj = JSONObject()
        obj.put("count", hits.length())
        obj.put("items", hits)
        return obj.toString(2)
    }

    private fun search(n: AccessibilityNodeInfo?, needle: String, hits: JSONArray, counter: IntArray) {
        if (n == null || hits.length() >= 20 || counter[0] >= MAX_NODES * 3) return
        counter[0]++
        val text = n.text?.toString().orEmpty()
        val desc = n.contentDescription?.toString().orEmpty()
        val id = n.viewIdResourceName?.substringAfterLast('/').orEmpty()
        if (text.lowercase().contains(needle) || desc.lowercase().contains(needle) || id.lowercase().contains(needle)) {
            val r = android.graphics.Rect()
            n.getBoundsInScreen(r)
            val item = JSONObject()
            item.put("text", text.take(120))
            item.put("id", id)
            item.put("class", n.className?.toString()?.substringAfterLast('.').orEmpty())
            item.put("clickable", n.isClickable)
            item.put("editable", n.isEditable)
            item.put("x", (r.left + r.right) / 2)
            item.put("y", (r.top + r.bottom) / 2)
            hits.put(item)
        }
        for (i in 0 until n.childCount) search(n.getChild(i), needle, hits, counter)
    }

    /** Fokuskan kotak input pertama yang bisa diedit, lalu isi teksnya. */
    fun setTextOnFocused(text: String): Boolean {
        mark("isi teks")
        val root = rootInActiveWindow ?: return false
        val target = focusedEditable(root) ?: firstEditable(root)
        if (target == null) return false
        val args = Bundle()
        args.putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, text)
        return target.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, args)
    }

    private fun focusedEditable(n: AccessibilityNodeInfo?): AccessibilityNodeInfo? {
        if (n == null) return null
        if (n.isEditable && n.isFocused) return n
        for (i in 0 until n.childCount) {
            val hit = focusedEditable(n.getChild(i))
            if (hit != null) return hit
        }
        return null
    }

    private fun firstEditable(n: AccessibilityNodeInfo?): AccessibilityNodeInfo? {
        if (n == null) return null
        if (n.isEditable) return n
        for (i in 0 until n.childCount) {
            val hit = firstEditable(n.getChild(i))
            if (hit != null) return hit
        }
        return null
    }

    // -------------------------------------------------------------------- gestur

    /** Klik pada koordinat layar. */
    fun tap(x: Int, y: Int, durationMs: Long = 60): Boolean {
        mark("tap $x,$y")
        val path = Path().apply { moveTo(x.toFloat(), y.toFloat()) }
        return dispatch(path, 0, durationMs)
    }

    fun longPress(x: Int, y: Int): Boolean {
        mark("tekan $x,$y")
        val path = Path().apply { moveTo(x.toFloat(), y.toFloat()) }
        return dispatch(path, 0, 700)
    }

    fun swipe(x1: Int, y1: Int, x2: Int, y2: Int, durationMs: Long = 300): Boolean {
        mark("geser")
        val path = Path().apply {
            moveTo(x1.toFloat(), y1.toFloat())
            lineTo(x2.toFloat(), y2.toFloat())
        }
        return dispatch(path, 0, durationMs)
    }

    /** Scroll layar dengan menggeser dari tengah layar. */
    fun scroll(direction: String): Boolean {
        val metrics = resources.displayMetrics
        val cx = metrics.widthPixels / 2
        val cy = metrics.heightPixels / 2
        val span = (metrics.heightPixels * 0.3f).toInt()
        val (x1, y1, x2, y2) = when (direction.lowercase()) {
            "up" -> intArrayOf(cx, cy + span, cx, cy - span)
            "down" -> intArrayOf(cx, cy - span, cx, cy + span)
            "left" -> intArrayOf(cx + span, cy, cx - span, cy)
            else -> intArrayOf(cx - span, cy, cx + span, cy)
        }
        return swipe(x1, y1, x2, y2, 350)
    }

    private fun dispatch(path: Path, start: Long, duration: Long): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return false
        val stroke = GestureDescription.StrokeDescription(path, start, duration.coerceAtLeast(1))
        val gesture = GestureDescription.Builder().addStroke(stroke).build()
        return dispatchGesture(gesture, null, null)
    }

    // ------------------------------------------------------------- aksi global

    fun globalAction(key: String): Boolean {
        val code = when (key.lowercase()) {
            "back" -> GLOBAL_ACTION_BACK
            "home" -> GLOBAL_ACTION_HOME
            "recents" -> GLOBAL_ACTION_RECENTS
            "notifications" -> GLOBAL_ACTION_NOTIFICATIONS
            "quick_settings" -> GLOBAL_ACTION_QUICK_SETTINGS
            else -> return false
        }
        mark("tombol $key")
        return performGlobalAction(code)
    }
}
