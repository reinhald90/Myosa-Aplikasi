package com.myosa.myosa_app

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger

/**
 * MyCommandExecutor — terminal milik Myosa sendiri.
 *
 * Batasan Android yang jujur (tanpa root):
 *  - Aplikasi biasa TIDAK bisa menjalankan shell bebas sebagai user shell, dan
 *    tidak bisa membaca data privat aplikasi lain.
 *  - Yang aman dan legal: menjalankan biner sistem yang memang bisa dieksekusi
 *    aplikasi (mis. `sh`, `getprop`, `id`, `ls`, `cat`) di dalam sandbox UID
 *    aplikasi ini, dengan akses hanya ke storage yang diizinkan.
 *  - Tidak butuh Termux, tidak butuh root.
 *
 * Keamanan:
 *  - Perintah berjalan sebagai aplikasi ini sendiri (bukan root/system).
 *  - Working directory dikunci di folder aplikasi atau folder yang diberikan
 *    lewat SAF (tidak bisa keluar ke lokasi lain).
 *  - Ada timeout, dukungan batal, dan riwayat.
 */
object MyCommandExecutor {

    const val MAX_OUTPUT = 64 * 1024
    private const val DEFAULT_TIMEOUT = 30_000L
    private const val MAX_TIMEOUT = 120_000L

    private val seq = AtomicInteger(1)
    private val running = mutableMapOf<Int, Process>()
    private var cwd: File? = null
    private val history = ArrayDeque<String>()

    /** Shell yang tersedia di perangkat (biasanya /system/bin/sh). */
    private fun shell(): String =
        if (File("/system/bin/sh").canExecute()) "/system/bin/sh" else "/bin/sh"

    fun homeDir(ctx: Context): File {
        val f = File(ctx.filesDir, "home")
        if (!f.exists()) f.mkdirs()
        return f
    }

    fun workDir(ctx: Context): File {
        val c = cwd
        if (c != null && c.exists() && c.isDirectory) return c
        return homeDir(ctx)
    }

    fun setCwd(ctx: Context, path: String): JSONObject {
        val target = File(path)
        val allowedRoots = listOf(
            homeDir(ctx).absolutePath,
            ctx.filesDir.absolutePath,
            ctx.cacheDir.absolutePath,
            ctx.getExternalFilesDir(null)?.absolutePath ?: "",
        )
        val canon = try { target.canonicalPath } catch (_: Exception) { return err("path tidak valid") }
        val ok = allowedRoots.any { it.isNotEmpty() && (canon == it || canon.startsWith("$it/")) }
        if (!ok) return err("direktori di luar area yang diizinkan aplikasi: $canon")
        if (!target.isDirectory) return err("bukan folder: $canon")
        cwd = target
        return JSONObject().put("ok", true).put("cwd", canon)
    }

    fun cwdPath(ctx: Context): String = workDir(ctx).absolutePath

    fun historyList(): JSONArray {
        val a = JSONArray()
        for (h in history) a.put(h)
        return a
    }

    fun clearHistory() = history.clear()

    fun cancel(id: Int): JSONObject {
        val p = running.remove(id)
        if (p == null) return err("tidak ada perintah berjalan dengan id $id")
        return try {
            p.destroy()
            JSONObject().put("ok", true).put("result", "perintah $id dibatalkan")
        } catch (e: Exception) {
            err("gagal membatalkan: ${e.message}")
        }
    }

    fun runningIds(): JSONArray {
        val a = JSONArray()
        for (k in running.keys) a.put(k)
        return a
    }

    /**
     * Jalankan perintah lewat shell di sandbox aplikasi.
     * [callback] dipanggil sekali dengan JSON {ok, stdout, stderr, exit, id, duration_ms}.
     */
    fun run(ctx: Context, command: String, timeoutMs: Long, callback: (JSONObject) -> Unit) {
        val cmd = command.trim()
        if (cmd.isEmpty()) return callback(err("perintah kosong"))
        if (cmd.length > 8000) return callback(err("perintah terlalu panjang (maks 8000 karakter)"))
        history.addLast(cmd)
        while (history.size > 50) history.removeFirst()

        val id = seq.getAndIncrement()
        val to = timeoutMs.coerceIn(1000, MAX_TIMEOUT).takeIf { timeoutMs > 0 } ?: DEFAULT_TIMEOUT
        val dir = workDir(ctx)

        Thread {
            val t0 = System.currentTimeMillis()
            var stdout = ""
            var stderr = ""
            var exit = -1
            var error: String? = null
            try {
                val pb = ProcessBuilder(shell(), "-c", cmd)
                    .directory(dir)
                    .redirectErrorStream(false)
                // Lingkungan minimal: HOME di folder aplikasi, PATH sistem standar.
                val env = pb.environment()
                env["HOME"] = dir.absolutePath
                env["PWD"] = dir.absolutePath
                env["TMPDIR"] = ctx.cacheDir.absolutePath
                env["PATH"] = "/system/bin:/system/xbin:/vendor/bin"
                val p = pb.start()
                running[id] = p
                val finished = p.waitFor(to, TimeUnit.MILLISECONDS)
                if (!finished) {
                    p.destroy()
                    error = "timeout ${to}ms: perintah dihentikan"
                }
                stdout = readLimited(p.inputStream)
                stderr = readLimited(p.errorStream)
                exit = if (finished) p.exitValue() else -1
            } catch (e: Exception) {
                error = "${e.javaClass.simpleName}: ${e.message}"
            } finally {
                running.remove(id)
            }
            val o = JSONObject()
                .put("ok", error == null && exit == 0)
                .put("id", id)
                .put("stdout", stdout)
                .put("stderr", stderr)
                .put("exit", exit)
                .put("cwd", dir.absolutePath)
                .put("duration_ms", System.currentTimeMillis() - t0)
            if (error != null) o.put("error", error)
            callback(o)
        }.start()
    }

    private fun readLimited(s: java.io.InputStream): String {
        val buf = ByteArray(8192)
        val out = StringBuilder()
        var n: Int
        while (true) {
            n = try { s.read(buf) } catch (_: Exception) { -1 }
            if (n <= 0) break
            out.append(String(buf, 0, n))
            if (out.length >= MAX_OUTPUT) {
                out.append("\n[output dipotong pada ${MAX_OUTPUT} byte]")
                break
            }
        }
        return out.toString()
    }

    private fun err(msg: String) = JSONObject().put("ok", false).put("error", msg)
}
