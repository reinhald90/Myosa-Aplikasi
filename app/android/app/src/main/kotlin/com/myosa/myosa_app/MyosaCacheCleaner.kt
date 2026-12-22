package com.myosa.myosa_app

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * MyosaCacheCleaner — cache_stats & cache_clean NYATA (v7.6.0, dirapikan v8.2.0).
 *
 * Yang diukur/dibersihkan (aman, hanya milik aplikasi ini):
 *   - cache            : cacheDir (cache internal aplikasi)
 *   - external_cache   : externalCacheDir (cache di penyimpanan luar milik aplikasi)
 *   - code_cache       : codeCacheDir (cache kode/dex)
 *   - attachments      : files/attachments (lampiran lama)
 *   - diambil          : files/diambil (hasil SAF import)
 *   - home_tmp         : files/home/tmp (folder sementara terminal)
 *
 * TIDAK menyentuh: database, shared_preferences, folder sesi, atau data
 * aplikasi lain (butuh root / tidak diizinkan Android).
 *
 * v8.2.0: setiap bagian yang tidak ada / tidak bisa dibaca diberi alasan
 * nyata (exists, readable) supaya UI tidak menampilkan "0 byte" tanpa
 * penjelasan. `which` benar-benar dihormati (all atau nama bagian).
 */
object MyosaCacheCleaner {

    private val PART_NAMES = listOf(
        "cache", "external_cache", "code_cache", "attachments", "diambil", "home_tmp"
    )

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

    private fun parts(ctx: Context): List<Pair<String, File?>> = listOf(
        "cache" to ctx.cacheDir,
        "external_cache" to ctx.externalCacheDir,
        "code_cache" to ctx.codeCacheDir,
        "attachments" to File(ctx.filesDir, "attachments"),
        "diambil" to File(ctx.filesDir, "diambil"),
        "home_tmp" to File(ctx.filesDir, "home/tmp"),
    )

    /** Laporan ukuran cache (tanpa menghapus apa pun). */
    fun stats(ctx: Context): JSONObject {
        val arr = JSONArray()
        var total = 0L
        var totalFiles = 0
        for ((name, dir) in parts(ctx)) {
            val exists = dir != null && dir.exists()
            val readable = exists && (dir?.canRead() == true)
            val b = if (readable) dirSize(dir!!) else 0L
            val n = if (readable) countFiles(dir!!) else 0
            total += b
            totalFiles += n
            arr.put(JSONObject()
                .put("name", name)
                .put("path", dir?.absolutePath ?: "")
                .put("bytes", b)
                .put("files", n)
                .put("exists", exists)
                .put("readable", readable)
                .put("note", when {
                    dir == null -> "tidak tersedia di perangkat ini"
                    !exists -> "folder belum ada (belum ada isi)"
                    !readable -> "tidak bisa dibaca"
                    else -> ""
                }))
        }
        return JSONObject()
            .put("ok", true)
            .put("total_bytes", total)
            .put("total_files", totalFiles)
            .put("parts", arr)
            .put("result", "cache ${total} byte · ${totalFiles} berkas")
    }

    /** Hapus isi bagian yang dipilih. Kembalikan jumlah byte & file dibebaskan. */
    fun clean(ctx: Context, which: String = "all"): JSONObject {
        val w = which.trim().ifEmpty { "all" }
        if (w != "all" && w !in PART_NAMES) {
            return JSONObject()
                .put("ok", false)
                .put("error", "bagian tidak dikenal: $w (pilih all|${PART_NAMES.joinToString("|")})")
        }
        val arr = JSONArray()
        var freed = 0L
        var freedFiles = 0
        for ((name, dir) in parts(ctx)) {
            if (w != "all" && w != name) continue
            if (dir == null) {
                arr.put(JSONObject().put("name", name).put("bytes", 0).put("files", 0)
                    .put("note", "tidak tersedia di perangkat ini"))
                continue
            }
            if (!dir.exists()) {
                arr.put(JSONObject().put("name", name).put("bytes", 0).put("files", 0)
                    .put("note", "folder belum ada"))
                continue
            }
            val (b, n) = wipe(dir)
            freed += b
            freedFiles += n
            arr.put(JSONObject().put("name", name).put("bytes", b).put("files", n))
        }
        return JSONObject()
            .put("ok", true)
            .put("freed_bytes", freed)
            .put("freed_files", freedFiles)
            .put("which", w)
            .put("parts", arr)
            .put("result", "cache dibersihkan: $freedFiles berkas, $freed byte")
    }
}
