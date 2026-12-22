package com.myosa.myosa_app

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * MyosaCacheCleaner — bersihkan cache aplikasi Myosa sendiri (v7.6.0).
 *
 * Yang dibersihkan (aman, hanya milik aplikasi ini):
 *   - cacheDir (cache internal aplikasi)
 *   - externalCacheDir (cache di penyimpanan luar milik aplikasi)
 *   - files/attachments (lampiran lama, bila ada)
 *   - files/diambil (hasil SAF import, bila ada)
 *   - files/home/tmp (folder sementara terminal)
 *
 * TIDAK menyentuh: database, shared_preferences, folder sesi, atau data
 * aplikasi lain (butuh root / tidak diizinkan Android).
 */
object MyosaCacheCleaner {

    private fun dirSize(f: File): Long {
        if (!f.exists()) return 0
        if (f.isFile) return f.length()
        var total = 0L
        try {
            f.listFiles()?.forEach { total += dirSize(it) }
        } catch (_: Exception) {
        }
        return total
    }

    private fun countFiles(f: File): Int {
        if (!f.exists()) return 0
        if (f.isFile) return 1
        var n = 0
        try {
            f.listFiles()?.forEach { n += countFiles(it) }
        } catch (_: Exception) {
        }
        return n
    }

    private fun wipe(f: File): Pair<Long, Int> {
        val bytes = dirSize(f)
        val files = countFiles(f)
        if (f.isDirectory) {
            try {
                f.listFiles()?.forEach { it.deleteRecursively() }
            } catch (_: Exception) {
            }
        } else if (f.exists()) {
            try {
                f.delete()
            } catch (_: Exception) {
            }
        }
        return Pair(bytes, files)
    }

    /** Laporan ukuran cache (tanpa menghapus apa pun). */
    fun stats(ctx: Context): JSONObject {
        val arr = JSONArray()
        var total = 0L
        for ((name, dir) in targets(ctx)) {
            val b = dirSize(dir)
            total += b
            arr.put(JSONObject()
                .put("name", name)
                .put("path", dir.absolutePath)
                .put("bytes", b)
                .put("files", countFiles(dir)))
        }
        return JSONObject().put("ok", true).put("total_bytes", total).put("parts", arr)
    }

    /** Hapus isi semua target. Kembalikan jumlah byte & file yang dibebaskan. */
    fun clean(ctx: Context, which: String = "all"): JSONObject {
        val arr = JSONArray()
        var freed = 0L
        var freedFiles = 0
        for ((name, dir) in targets(ctx)) {
            if (which != "all" && which != name) continue
            val (b, n) = wipe(dir)
            freed += b
            freedFiles += n
            arr.put(JSONObject().put("name", name).put("bytes", b).put("files", n))
        }
        return JSONObject()
            .put("ok", true)
            .put("freed_bytes", freed)
            .put("freed_files", freedFiles)
            .put("which", which)
            .put("parts", arr)
            .put("result", "cache dibersihkan: $freedFiles berkas, $freed byte")
    }

    private fun targets(ctx: Context): List<Pair<String, File>> {
        val out = mutableListOf<Pair<String, File>>()
        ctx.cacheDir?.let { out.add("cache" to it) }
        ctx.externalCacheDir?.let { out.add("external_cache" to it) }
        out.add("attachments" to File(ctx.filesDir, "attachments"))
        out.add("diambil" to File(ctx.filesDir, "diambil"))
        out.add("home_tmp" to File(ctx.filesDir, "home/tmp"))
        return out
    }
}
