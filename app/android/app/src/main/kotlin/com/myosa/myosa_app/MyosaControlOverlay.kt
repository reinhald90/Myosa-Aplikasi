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
 * MyosaControlOverlay — penanda di layar HP saat Myosa mengendalikan layar.
 *
 * Kenapa lewat layanan aksesibilitas:
 *  - Tipe jendela TYPE_ACCESSIBILITY_OVERLAY hanya boleh dipakai layanan
 *    aksesibilitas yang sudah diaktifkan user, jadi tidak perlu izin
 *    "gambar di atas aplikasi lain" (SYSTEM_ALERT_WINDOW).
 *  - Overlay tidak fokus dan tidak bisa disentuh: tidak menghalangi tap user.
 *
 * Status yang ditampilkan jujur:
 *  - "Myosa mengendalikan · <aksi>" selama agent menjalankan aksi.
 *  - Tetap tampil selama kendali berlangsung (tidak hilang saat agent berpikir).
 *  - Hilang otomatis bila tidak ada aktivitas selama HIDE_AFTER_MS, atau
 *    segera lewat hide() ketika kendali berakhir.
 */
class MyosaControlOverlay(private val ctx: Context) {

    companion object {
        /**
         * Overlay bertahan singkat setelah aksi terakhir. Dulu 45 detik: user
         * mengeluh island "mengganggu" karena masih tampil lama setelah agent
         * selesai mengendalikan HP. Agent yang berpikir lama bisa memicu
         * notifyAction lagi saat aksi berikutnya datang.
         */
        const val HIDE_AFTER_MS = 12000L
        private const val BG = 0xF01C1D20.toInt()
        private const val ACCENT = 0xFF7C6CF0.toInt()
        private const val TEXT = 0xFFE4E4E6.toInt()
        private const val TEXT_DIM = 0xFF9BA0A8.toInt()
    }

    private val wm = ctx.getSystemService(Context.WINDOW_SERVICE) as WindowManager
    private var view: View? = null
    private var label: TextView? = null
    private var subLabel: TextView? = null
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

    /** Jumlah aksi sejak kendali dimulai (untuk rincian). */
    @Volatile
    var actionCount: Int = 0
        private set

    /** Waktu mulai kendali (ms). */
    @Volatile
    var startedAt: Long = 0
        private set

    /** Token generasi: runnable hide lama tidak boleh menghapus overlay baru. */
    @Volatile
    private var generation: Long = 0

    private val hideRunnable = Runnable {
        // hanya sembunyikan bila tidak ada aksi baru sejak dijadwalkan
        if (System.currentTimeMillis() - lastActionAt >= HIDE_AFTER_MS - 500) {
            active = false
            startedAt = 0L
            actionCount = 0
            handler.removeCallbacks(pulseRunnable)
            removeView()
        }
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
        return "Myosa mengendalikan · $act$dots"
    }

    private fun buildSubText(): String {
        if (startedAt <= 0L) return ""
        val sec = ((System.currentTimeMillis() - startedAt) / 1000).coerceAtLeast(0)
        val waktu = if (sec < 60) "${sec}s" else "${sec / 60}m ${sec % 60}s"
        return "$actionCount aksi · $waktu"
    }

    /**
     * Tampilkan/refresh indikator untuk satu aksi agent.
     *
     * @param action label singkat, mis. "tap 540,1200" atau "lihat layar"
     * @param reset  true bila kendali dimulai ulang (hitung waktu dari awal)
     */
    fun notifyAction(action: String, reset: Boolean = false) {
        lastAction = action
        lastActionAt = System.currentTimeMillis()
        if (reset || startedAt == 0L) startedAt = lastActionAt
        actionCount += 1
        generation += 1
        post {
            active = true
            if (view == null) addView()
            label?.text = buildText()
            subLabel?.text = buildSubText()
            handler.removeCallbacks(hideRunnable)
            handler.postDelayed(hideRunnable, HIDE_AFTER_MS)
            handler.removeCallbacks(pulseRunnable)
            handler.post(pulseRunnable)
        }
    }

    /** Kendali selesai (giliran agent berakhir): hilangkan overlay sekarang. */
    fun endControl() {
        generation += 1
        post {
            active = false
            startedAt = 0L
            actionCount = 0
            lastAction = ""
            handler.removeCallbacks(hideRunnable)
            handler.removeCallbacks(pulseRunnable)
            removeView()
        }
    }

    /** Sembunyikan segera (mis. layanan dimatikan atau user menekan Stop). */
    fun hide() {
        post {
            active = false
            startedAt = 0L
            actionCount = 0
            handler.removeCallbacks(hideRunnable)
            handler.removeCallbacks(pulseRunnable)
            removeView()
        }
    }

    private fun post(block: () -> Unit) {
        if (Looper.myLooper() == Looper.getMainLooper()) block() else handler.post(block)
    }

    private fun addView() {
        val col = LinearLayout(ctx).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(14), dp(9), dp(14), dp(9))
            background = GradientDrawable().apply {
                setColor(BG)
                cornerRadius = dp(26).toFloat()
                setStroke(dp(1), ACCENT)
            }
        }

        val row = LinearLayout(ctx).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }

        val dot = View(ctx).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(ACCENT)
            }
            layoutParams = LinearLayout.LayoutParams(dp(8), dp(8)).apply {
                marginEnd = dp(8)
            }
        }

        label = TextView(ctx).apply {
            text = buildText()
            setTextColor(TEXT)
            textSize = 12f
            setTypeface(Typeface.create(Typeface.MONOSPACE, Typeface.BOLD))
            maxLines = 1
        }

        subLabel = TextView(ctx).apply {
            text = buildSubText()
            setTextColor(TEXT_DIM)
            textSize = 10f
            setTypeface(Typeface.MONOSPACE)
            maxLines = 1
        }

        row.addView(dot)
        row.addView(label)
        col.addView(row)
        col.addView(subLabel)

        val lp = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL
            y = dp(52)
        }

        try {
            wm.addView(col, lp)
            view = col
        } catch (_: Exception) {
            // izin overlay tidak tersedia: biarkan tanpa penanda
            view = null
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
        subLabel = null
    }

    private fun dp(v: Int): Int = (v * ctx.resources.displayMetrics.density).toInt()
}
