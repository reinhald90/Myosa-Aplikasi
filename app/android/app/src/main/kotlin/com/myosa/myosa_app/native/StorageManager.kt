package com.myosa.myosa_app.native

import android.content.Context
import android.os.Environment
import android.os.StatFs
import org.json.JSONObject

/** StorageManager — kapasitas penyimpanan lewat StatFs (tanpa izin khusus). */
object StorageManager {

    fun read(ctx: Context): JSONObject {
        val o = JSONObject()
        val data = StatFs(Environment.getDataDirectory().path)
        o.put("internal_total", data.blockCountLong * data.blockSizeLong)
        o.put("internal_free", data.availableBlocksLong * data.blockSizeLong)
        o.put("app_files_dir", ctx.filesDir.absolutePath)
        o.put("app_cache_dir", ctx.cacheDir.absolutePath)
        o.put("external_storage_state", Environment.getExternalStorageState())
        val ext = ctx.getExternalFilesDir(null)
        if (ext != null) {
            val ef = StatFs(ext.path)
            o.put("external_app_dir", ext.absolutePath)
            o.put("external_free", ef.availableBlocksLong * ef.blockSizeLong)
        }
        return o
    }
}
