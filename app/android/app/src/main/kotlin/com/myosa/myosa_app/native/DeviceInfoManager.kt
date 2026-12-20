package com.myosa.myosa_app.native

import android.app.ActivityManager
import android.content.Context
import android.os.Build
import android.os.SystemClock
import org.json.JSONObject

/** DeviceInfoManager — identitas perangkat dan memori lewat API Android resmi. */
object DeviceInfoManager {

    fun info(ctx: Context): JSONObject {
        val o = JSONObject()
        o.put("manufacturer", Build.MANUFACTURER)
        o.put("brand", Build.BRAND)
        o.put("model", Build.MODEL)
        o.put("device", Build.DEVICE)
        o.put("product", Build.PRODUCT)
        o.put("hardware", Build.HARDWARE)
        o.put("android_version", Build.VERSION.RELEASE)
        o.put("sdk", Build.VERSION.SDK_INT)
        o.put("security_patch", if (Build.VERSION.SDK_INT >= 23) Build.VERSION.SECURITY_PATCH else "")
        o.put("uptime_ms", SystemClock.elapsedRealtime())
        o.put("package", ctx.packageName)

        val am = ctx.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val mi = ActivityManager.MemoryInfo()
        am.getMemoryInfo(mi)
        o.put("ram_total", mi.totalMem)
        o.put("ram_avail", mi.availMem)
        o.put("ram_low", mi.lowMemory)
        o.put("cpu_cores", Runtime.getRuntime().availableProcessors())

        o.put("battery", BatteryInfoManager.read(ctx))
        o.put("storage", StorageManager.read(ctx))
        o.put("network", NetworkManager.read(ctx))
        return o
    }
}
