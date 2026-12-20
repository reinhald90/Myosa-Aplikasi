package com.myosa.myosa_app

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.location.Location
import android.location.LocationManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.ContactsContract
import android.provider.MediaStore
import android.provider.Telephony
import androidx.core.content.FileProvider
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * Aksi Android yang butuh izin runtime atau hasil asinkron dari activity:
 * kamera, lokasi, kontak, SMS, dokumen (SAF), file picker.
 *
 * Semua izin bersifat eksplisit: kalau belum diberikan, hasilnya ok=false
 * dengan nama izin yang harus diminta, bukan diam-diam gagal.
 */
object MyosaNativeActions {

    fun hasCamera(ctx: Context): Boolean =
        ctx.packageManager.hasSystemFeature(android.content.pm.PackageManager.FEATURE_CAMERA_ANY)

    fun photoDir(ctx: Context): File {
        val d = File(ctx.getExternalFilesDir(null) ?: ctx.filesDir, "camera")
        if (!d.exists()) d.mkdirs()
        return d
    }

    /** Intent kamera native (hasil foto dikembalikan ke folder aplikasi). */
    fun cameraIntent(activity: Activity): JSONObject {
        if (!hasCamera(activity)) return JSONObject().put("ok", false).put("error", "perangkat tidak punya kamera")
        if (!MyosaAndroidBridge.granted(activity, android.Manifest.permission.CAMERA)) {
            return JSONObject().put("ok", false).put("error", "izin CAMERA belum diberikan")
        }
        return try {
            val file = File(photoDir(activity), "myosa-${System.currentTimeMillis()}.jpg")
            val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.fileprovider", file)
            val i = Intent(MediaStore.ACTION_IMAGE_CAPTURE)
                .putExtra(MediaStore.EXTRA_OUTPUT, uri)
                .addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
            activity.startActivityForResult(i, 4301)
            JSONObject().put("ok", true).put("pending", file.absolutePath)
        } catch (e: Exception) {
            JSONObject().put("ok", false).put("error", "${e.javaClass.simpleName}: ${e.message}")
        }
    }

    /** Lokasi terakhir dari provider yang tersedia (cepat, tanpa menunggu GPS). */
    fun location(ctx: Context): JSONObject {
        if (!MyosaAndroidBridge.granted(ctx, android.Manifest.permission.ACCESS_FINE_LOCATION) &&
            !MyosaAndroidBridge.granted(ctx, android.Manifest.permission.ACCESS_COARSE_LOCATION)) {
            return JSONObject().put("ok", false).put("error", "izin lokasi belum diberikan")
        }
        val lm = ctx.getSystemService(Context.LOCATION_SERVICE) as LocationManager
        val providers = lm.getProviders(true)
        var best: Location? = null
        for (p in providers) {
            val l = try { lm.getLastKnownLocation(p) } catch (_: SecurityException) { null } ?: continue
            if (best == null || l.time > best.time) best = l
        }
        val loc = best ?: return JSONObject().put("ok", false)
            .put("error", "belum ada lokasi terakhir. Aktifkan GPS/lokasi lalu coba lagi.")
        return JSONObject().put("ok", true)
            .put("latitude", loc.latitude).put("longitude", loc.longitude)
            .put("accuracy_m", loc.accuracy).put("provider", loc.provider ?: "")
            .put("age_s", (System.currentTimeMillis() - loc.time) / 1000)
    }

    fun contacts(ctx: Context, limit: Int): JSONObject {
        if (!MyosaAndroidBridge.granted(ctx, android.Manifest.permission.READ_CONTACTS)) {
            return JSONObject().put("ok", false).put("error", "izin READ_CONTACTS belum diberikan")
        }
        val arr = JSONArray()
        try {
            ctx.contentResolver.query(ContactsContract.CommonDataKinds.Phone.CONTENT_URI,
                null, null, null, null)?.use { c ->
                val nameI = c.getColumnIndex(ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME)
                val numI = c.getColumnIndex(ContactsContract.CommonDataKinds.Phone.NUMBER)
                while (c.moveToNext() && arr.length() < limit) {
                    arr.put(JSONObject().put("name", c.getString(nameI) ?: "")
                        .put("number", c.getString(numI) ?: ""))
                }
            }
        } catch (e: Exception) {
            return JSONObject().put("ok", false).put("error", "${e.javaClass.simpleName}: ${e.message}")
        }
        return JSONObject().put("ok", true).put("contacts", arr)
    }

    fun smsList(ctx: Context, limit: Int): JSONObject {
        if (!MyosaAndroidBridge.granted(ctx, android.Manifest.permission.READ_SMS)) {
            return JSONObject().put("ok", false).put("error", "izin READ_SMS belum diberikan")
        }
        val arr = JSONArray()
        try {
            ctx.contentResolver.query(Telephony.Sms.Inbox.CONTENT_URI,
                arrayOf(Telephony.Sms.ADDRESS, Telephony.Sms.BODY, Telephony.Sms.DATE),
                null, null, "${Telephony.Sms.DATE} DESC")?.use { c ->
                while (c.moveToNext() && arr.length() < limit) {
                    arr.put(JSONObject().put("from", c.getString(0) ?: "")
                        .put("body", (c.getString(1) ?: "").take(300))
                        .put("date", c.getLong(2)))
                }
            }
        } catch (e: Exception) {
            return JSONObject().put("ok", false).put("error", "${e.javaClass.simpleName}: ${e.message}")
        }
        return JSONObject().put("ok", true).put("messages", arr)
    }

    fun openDocumentTree(activity: Activity): JSONObject = try {
        activity.startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or
                Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION), 4302)
        JSONObject().put("ok", true).put("pending", "pilih folder di dialog sistem")
    } catch (e: Exception) {
        JSONObject().put("ok", false).put("error", "${e.javaClass.simpleName}: ${e.message}")
    }

    fun openFile(activity: Activity, mime: String): JSONObject = try {
        activity.startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType(if (mime.isBlank()) "*/*" else mime), 4303)
        JSONObject().put("ok", true).put("pending", "pilih file di dialog sistem")
    } catch (e: Exception) {
        JSONObject().put("ok", false).put("error", "${e.javaClass.simpleName}: ${e.message}")
    }

    fun uriInfo(activity: Activity, uri: Uri): JSONObject =
        JSONObject().put("ok", true).put("uri", uri.toString())
            .put("name", MyosaStorageBridge.fileName(activity, uri))

    /** Handler satu tempat untuk hasil activity (dipanggil MainActivity). */
    fun onActivityResult(activity: Activity, request: Int, result: Int, data: Intent?,
                         emit: (String, JSONObject) -> Unit) {
        val o = JSONObject().put("request", request)
        when (request) {
            4301 -> {
                if (result != Activity.RESULT_OK) {
                    emit("camera", o.put("ok", false).put("error", "pengambilan foto dibatalkan"))
                    return
                }
                val dir = photoDir(activity)
                val latest = dir.listFiles()?.sortedByDescending { it.lastModified() }?.firstOrNull()
                if (latest == null) {
                    emit("camera", o.put("ok", false).put("error", "tidak ada file foto dihasilkan"))
                } else {
                    emit("camera", o.put("ok", true).put("path", latest.absolutePath)
                        .put("bytes", latest.length()))
                }
            }
            4302 -> {
                val uri = data?.data
                if (result != Activity.RESULT_OK || uri == null) {
                    emit("saf_tree", o.put("ok", false).put("error", "pemilihan folder dibatalkan"))
                    return
                }
                val persisted = MyosaStorageBridge.takePersistable(activity, uri)
                emit("saf_tree", o.put("ok", true).put("uri", uri.toString())
                    .put("persisted", persisted))
            }
            4303 -> {
                val uri = data?.data
                if (result != Activity.RESULT_OK || uri == null) {
                    emit("file", o.put("ok", false).put("error", "pemilihan file dibatalkan"))
                    return
                }
                emit("file", uriInfo(activity, uri))
            }
        }
    }
}
