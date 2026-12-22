package com.myosa.myosa_app.nativebridge

import android.content.Context
import com.myosa.myosa_app.MyosaAndroidBridge
import com.myosa.myosa_app.MyosaCacheCleaner
import com.myosa.myosa_app.pigeon.NativeApi
import com.myosa.myosa_app.pigeon.NativeCall
import com.myosa.myosa_app.pigeon.NativeReply

/**
 * NativeApiImpl — implementasi Pigeon @HostApi (v7.3.0).
 *
 * Meneruskan operasi native ke MyosaAndroidBridge (Kotlin) dan C++ (JNI)
 * supaya Dart bisa memanggil lewat Pigeon yang type-safe:
 *   NativeApi.setUp(binaryMessenger, NativeApiImpl(ctx))
 */
class NativeApiImpl(private val ctx: Context) : NativeApi {

    override fun call(call: NativeCall): NativeReply {
        val op = call.op.trim()
        val args = try {
            org.json.JSONObject(call.argsJson.ifEmpty { "{}" })
        } catch (e: Exception) {
            org.json.JSONObject()
        }
        val b = MyosaAndroidBridge
        val out = try {
            when (op) {
                "bridge_health" -> org.json.JSONObject()
                    .put("ok", true)
                    .put("channel", "myosa/native+pigeon")
                    .put("android", android.os.Build.VERSION.SDK_INT)
                    .put("package", ctx.packageName)
                    .put("native_ops", 40)
                    .put("activity_ready", true)
                    .put("cpp", MyosaNativeCpp.version())
                    .put("cpp_available", MyosaNativeCpp.available)
                    .put("result", "jembatan native siap")
                "cpp_echo" -> org.json.JSONObject()
                    .put("ok", MyosaNativeCpp.available)
                    .put("version", MyosaNativeCpp.version())
                    .put("echo", MyosaNativeCpp.echo(args.optString("text", "")))
                    .put("result", MyosaNativeCpp.version())
                "cpp_sum" -> org.json.JSONObject()
                    .put("ok", MyosaNativeCpp.available)
                    .put("sum", MyosaNativeCpp.sum(args.optLong("a", 0), args.optLong("b", 0)))
                "info" -> b.deviceInfo(ctx)
                "battery" -> b.battery(ctx)
                "storage" -> b.storage(ctx)
                "network" -> b.network(ctx)
                "permissions" -> b.permissions(ctx)
                "camera_info" -> b.cameraInfo(ctx)
                // v8.2.0: cache_stats / cache_clean juga lewat Pigeon supaya
                // jalur type-safe (bukan cuma MethodChannel) ikut berfungsi.
                "cache_stats" -> MyosaCacheCleaner.stats(ctx)
                "cache_clean" -> MyosaCacheCleaner.clean(ctx, args.optString("which", "all"))
                else -> org.json.JSONObject().put("ok", false)
                    .put("error", "op belum didukung lewat Pigeon: $op")
            }
        } catch (e: Throwable) {
            org.json.JSONObject().put("ok", false)
                .put("error", "${e.javaClass.simpleName}: ${e.message}")
        }
        return NativeReply(out.toString())
    }

    override fun featureStatus(): String {
        return try {
            com.myosa.myosa_app.native.PermissionManager.allStatuses(ctx).toString()
        } catch (e: Throwable) {
            "{}"
        }
    }

    override fun bridgeHealth(): String {
        val o = org.json.JSONObject()
            .put("ok", true)
            .put("channel", "myosa/native+pigeon")
            .put("android", android.os.Build.VERSION.SDK_INT)
            .put("package", ctx.packageName)
            .put("native_ops", 40)
            .put("activity_ready", true)
            .put("cpp", MyosaNativeCpp.version())
            .put("cpp_available", MyosaNativeCpp.available)
            .put("result", "jembatan native siap (pigeon)")
        return o.toString()
    }

    override fun cppEcho(text: String): String {
        val o = org.json.JSONObject()
            .put("ok", MyosaNativeCpp.available)
            .put("version", MyosaNativeCpp.version())
            .put("echo", MyosaNativeCpp.echo(text))
            .put("sum", MyosaNativeCpp.sum(2, 3))
        return o.toString()
    }
}
