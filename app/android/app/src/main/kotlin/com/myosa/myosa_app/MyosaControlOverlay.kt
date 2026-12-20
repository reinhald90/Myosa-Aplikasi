package com.myosa.myosa_app

import android.content.Context
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.LinearLayout
import android.widget.TextView

/**
 * MyosaControlOverlay — penanda kecil di layar HP saat Myosa mengendalikan layar.
 *
 * Kenapa lewat layanan aksesibilitas:
 *  - Tipe jendela TYPE_ACCESSIBILITY_OVERLAY hanya boleh dipakai layanan
 *    aksesibilitas yang sudah diaktifkan user, jadi tidak perlu izin
 *    "gambar di atas aplikasi lain" (SYSTEM_ALERT_WINDOW).
 *  - Overlay tidak fokus dan tidak bisa disentuh: tidak menghalangi tap user.
 *
 * Status yang ditampilkan jujur:
 *  - "mengontrol · <aksi>"   selama agent menjalankan aksi.
 *  - otomatis hilang kalau tidak ada aksi baru selama HIDE_AFTER_MS, jadi
 *    user tahu kapan kendali sudah berhenti.
 */
class MyosaControlOverlay(private val ctx: Context) {

    companion object {
        const val HIDE_AFTER_MS = 8000L
        private const val BG = 0xF01C1D20.toInt()
        private const val ACCENT = 0xFF7C6CF0.toInt()
        private const val TEXT = 0xFFE4E4E6.toInt()
    }

    private val wm = ctx.getSystemService(Context.WINDOW_SERVICE) as WindowManager
    private var view: View? = null
    private var label: TextView? = null
    private val handler = Handler(Looper.getMainLooper())
    private var pulse = 0

    /** True selama overlay tampil (agent masih mengendalikan layar). */
    @Volatile
    var active: Boolean = false
        private set

    @Volatile
    var lastActionAt: Long = 0
        private set

    @Volatile
    var lastAction: String = ""
        private set

    private val hideRunnable = Runnable {
        active = false
        removeView()
    }

    private val pulseRunnable = object : Runnable {
        override fun run() {
            pulse = (pulse + 1) % 3
            label?.text = buildText()
            handler.postDelayed(this, 550)
        }
    }

    private fun buildText(): String {
        val dots = ".".repeat(pulse + 1)
        val act = lastAction.ifEmpty { "menyiapkan" }
        return "Myosa mengontrol · $act$dots"
    }

    /** Tampilkan/refresh indikator untuk satu aksi agent. */
    fun notifyAction(action: String) {
        lastAction = action
        lastActionAt = System.currentTimeMillis()
        post {
            active = true
            if (view == null) addView()
            label?.text = buildText()
            handler.removeCallbacks(hideRunnable)
            handler.postDelayed(hideRunnable, HIDE_AFTER_MS)
            handler.removeCallbacks(pulseRunnable)
            handler.post(pulseRunnable)
        }
    }

    /** Sembunyikan segera (mis. layanan dimatikan atau user menekan Stop). */
    fun hide() {
        post {
            active = false
            handler.removeCallbacks(hideRunnable)
            handler.removeCallbacks(pulseRunnable)
            removeView()
        }
    }

    private fun post(block: () -> Unit) {
        if (Looper.myLooper() == Looper.getMainLooper()) block() else handler.post(block)
    }

    private fun addView() {
        val row = LinearLayout(ctx).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(10), dp(6), dp(12), dp(6))
            background = GradientDrawable().apply {
                cornerRadius = dp(20).toFloat()
                setColor(BG)
                setStroke(dp(1), ACCENT)
            }
        }
        // Logo resmi aplikasi (ikon peluncur) sebagai penanda kecil.
        val icon = android.widget.ImageView(ctx).apply {
            setImageResource(R.mipmap.ic_launcher)
            layoutParams = LinearLayout.LayoutParams(dp(16), dp(16))
        }
        label = TextView(ctx).apply {
            text = buildText()
            setTextColor(TEXT)
            textSize = 11f
            typeface = Typeface.DEFAULT
            setPadding(dp(7), 0, 0, 0)
            maxLines = 1
        }
        row.addView(icon)
        row.addView(label)

        val lp = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL
            y = dp(28)
        }
        try {
            wm.addView(row, lp)
            view = row
        } catch (e: Exception) {
            view = null
            active = false
        }
    }

    private fun removeView() {
        val v = view ?: return
        try {
            wm.removeView(v)
        } catch (_: Exception) {
        }
        view = null
        label = null
    }

    private fun dp(v: Int): Int =
        (v * ctx.resources.displayMetrics.density).toInt()
}
