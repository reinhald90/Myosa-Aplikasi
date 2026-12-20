package com.myosa.myosa_app.native

import android.content.Context
import android.content.pm.PackageManager
import org.json.JSONObject

/** CameraManagerModule — ketersediaan kamera dan status izinnya. */
object CameraManagerModule {

    fun info(ctx: Context): JSONObject {
        val has = ctx.packageManager.hasSystemFeature(PackageManager.FEATURE_CAMERA_ANY)
        val perm = PermissionManager.granted(ctx, PermissionManager.CAMERA)
        return JSONObject().put("available", has).put("permission", perm)
    }
}
