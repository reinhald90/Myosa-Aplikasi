package com.myosa.myosa_app

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * MyosaStorageBridge — akses file lewat mekanisme resmi Android (SAF).
 *
 *  - Folder yang dipilih user lewat dialog sistem disimpan dengan izin persisten
 *    (ambil izin baca/tulis untuk URI tree).
 *  - Semua baca/tulis hanya di dalam folder yang diberikan user.
 *  - Folder aplikasi sendiri selalu bisa dipakai tanpa izin tambahan.
 */
object MyosaStorageBridge {

    private var treeUri: Uri? = null

    fun setTree(uri: Uri?) {
        treeUri = uri
    }

    fun tree(): Uri? = treeUri

    fun treePath(): String = treeUri?.toString() ?: ""

    /** Simpan izin persisten untuk folder yang dipilih user. */
    fun takePersistable(activity: Activity, uri: Uri): Boolean = try {
        activity.contentResolver.takePersistableUriPermission(
            uri, Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
        treeUri = uri
        true
    } catch (_: Exception) {
        false
    }

    fun list(activity: Activity): JSONObject {
        val t = treeUri ?: return JSONObject().put("ok", false)
            .put("error", "belum ada folder yang dipilih. Pakai SAF picker dulu.")
        val docId = android.provider.DocumentsContract.getTreeDocumentId(t)
        val children = "${android.provider.DocumentsContract.buildChildDocumentsUriUsingTree(t, docId)}"
        val out = JSONArray()
        try {
            activity.contentResolver.query(Uri.parse(children), null, null, null, null)?.use { c ->
                val idCol = c.getColumnIndex(android.provider.DocumentsContract.Document.COLUMN_DOCUMENT_ID)
                val nameCol = c.getColumnIndex(android.provider.DocumentsContract.Document.COLUMN_DISPLAY_NAME)
                val sizeCol = c.getColumnIndex(android.provider.DocumentsContract.Document.COLUMN_SIZE)
                val mimeCol = c.getColumnIndex(android.provider.DocumentsContract.Document.COLUMN_MIME_TYPE)
                while (c.moveToNext()) {
                    out.put(JSONObject()
                        .put("id", c.getString(idCol))
                        .put("name", c.getString(nameCol))
                        .put("size", if (sizeCol >= 0 && !c.isNull(sizeCol)) c.getLong(sizeCol) else 0)
                        .put("mime", if (mimeCol >= 0) c.getString(mimeCol) else ""))
                }
            }
        } catch (e: Exception) {
            return JSONObject().put("ok", false).put("error", "${e.javaClass.simpleName}: ${e.message}")
        }
        return JSONObject().put("ok", true).put("tree", t.toString()).put("entries", out)
    }

    fun read(activity: Activity, docId: String): JSONObject {
        val t = treeUri ?: return JSONObject().put("ok", false).put("error", "belum ada folder yang dipilih")
        val uri = android.provider.DocumentsContract.buildDocumentUriUsingTree(t, docId)
        return try {
            val text = activity.contentResolver.openInputStream(uri)?.use { s ->
                val b = s.readBytes()
                if (b.size > 512 * 1024) return JSONObject().put("ok", false)
                    .put("error", "file terlalu besar untuk dibaca (${b.size} byte, maks 512KB)")
                String(b)
            } ?: return JSONObject().put("ok", false).put("error", "tidak bisa membuka file")
            JSONObject().put("ok", true).put("content", text)
        } catch (e: Exception) {
            JSONObject().put("ok", false).put("error", "${e.javaClass.simpleName}: ${e.message}")
        }
    }

    fun write(activity: Activity, name: String, content: String): JSONObject {
        val t = treeUri ?: return JSONObject().put("ok", false).put("error", "belum ada folder yang dipilih")
        val docId = android.provider.DocumentsContract.getTreeDocumentId(t)
        val parent = android.provider.DocumentsContract.buildDocumentUriUsingTree(t, docId)
        return try {
            val uri = android.provider.DocumentsContract.createDocument(
                activity.contentResolver, parent, "text/plain", name)
                ?: return JSONObject().put("ok", false).put("error", "gagal membuat dokumen")
            activity.contentResolver.openOutputStream(uri)?.use { it.write(content.toByteArray()) }
            JSONObject().put("ok", true).put("uri", uri.toString()).put("bytes", content.toByteArray().size)
        } catch (e: Exception) {
            JSONObject().put("ok", false).put("error", "${e.javaClass.simpleName}: ${e.message}")
        }
    }

    /**
     * v7.4.0: ambil SEMUA berkas di folder SAF yang dipilih user dan salin ke
     * folder aplikasi (workspace), lalu kembalikan daftar + ukuran nyata.
     * Dipakai layar "Ambil File" supaya hasilnya bisa dikirim ke chat.
     */
    fun copyTreeToApp(ctx: android.content.Context, subdir: String = "diambil"): JSONObject {
        val t = treeUri ?: return JSONObject().put("ok", false)
            .put("error", "belum ada folder yang dipilih. Pakai tombol Pilih folder dulu.")
        val dest = File(ctx.filesDir, subdir).apply { mkdirs() }
        val arr = JSONArray()
        var total = 0L
        try {
            val docId = android.provider.DocumentsContract.getTreeDocumentId(t)
            val children = android.provider.DocumentsContract.buildChildDocumentsUriUsingTree(t, docId)
            ctx.contentResolver.query(children, null, null, null, null)?.use { c ->
                val idCol = c.getColumnIndex(android.provider.DocumentsContract.Document.COLUMN_DOCUMENT_ID)
                val nameCol = c.getColumnIndex(android.provider.DocumentsContract.Document.COLUMN_DISPLAY_NAME)
                val sizeCol = c.getColumnIndex(android.provider.DocumentsContract.Document.COLUMN_SIZE)
                val mimeCol = c.getColumnIndex(android.provider.DocumentsContract.Document.COLUMN_MIME_TYPE)
                while (c.moveToNext()) {
                    val id = c.getString(idCol)
                    val name = c.getString(nameCol) ?: "file"
                    val mime = if (mimeCol >= 0) c.getString(mimeCol) ?: "" else ""
                    if (mime == android.provider.DocumentsContract.Document.MIME_TYPE_DIR) continue
                    val uri = android.provider.DocumentsContract.buildDocumentUriUsingTree(t, id)
                    val out = File(dest, name.replace("/", "_"))
                    try {
                        ctx.contentResolver.openInputStream(uri)?.use { ins ->
                            out.outputStream().use { o -> ins.copyTo(o) }
                        }
                        total += out.length()
                        arr.put(JSONObject().put("name", name).put("path", out.absolutePath)
                            .put("size", out.length()).put("mime", mime))
                    } catch (e: Exception) {
                        arr.put(JSONObject().put("name", name).put("error", e.javaClass.simpleName))
                    }
                }
            }
        } catch (e: Exception) {
            return JSONObject().put("ok", false).put("error", "${e.javaClass.simpleName}: ${e.message}")
        }
        return JSONObject().put("ok", true).put("count", arr.length())
            .put("total_bytes", total).put("dir", dest.absolutePath).put("files", arr)
    }

    /** Daftar file di folder aplikasi sendiri (tanpa izin tambahan). */
    fun appFiles(ctx: android.content.Context): JSONObject {
        val root = ctx.getExternalFilesDir(null) ?: ctx.filesDir
        val arr = JSONArray()
        fun walk(f: File, depth: Int) {
            if (depth > 2) return
            f.listFiles()?.sortedBy { it.name }?.take(100)?.forEach {
                arr.put(JSONObject().put("path", it.absolutePath)
                    .put("name", it.name).put("dir", it.isDirectory).put("size", it.length()))
                if (it.isDirectory) walk(it, depth + 1)
            }
        }
        walk(root, 0)
        return JSONObject().put("ok", true).put("root", root.absolutePath).put("entries", arr)
    }

    fun fileName(activity: Activity, uri: Uri): String {
        var name = uri.lastPathSegment ?: "file"
        try {
            activity.contentResolver.query(uri, null, null, null, null)?.use { c ->
                val i = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (i >= 0 && c.moveToFirst()) name = c.getString(i)
            }
        } catch (_: Exception) {
        }
        return name
    }
}
