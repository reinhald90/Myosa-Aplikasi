package com.myosa.myosa_app.native

import android.content.Context
import android.content.pm.PackageManager
import androidx.core.content.ContextCompat
import org.json.JSONObject

/**
 * PermissionManager — satu sumber kebenaran untuk izin runtime Myosa.
 *
 * Status yang dilaporkan ke UI adalah keadaan sebenarnya menurut Android:
 *  - granted                 : izin sudah diberikan
 *  - not_granted             : izin bisa diminta lewat dialog runtime
 *  - permission_required     : fitur ada tapi izin khusus (Settings) belum aktif
 *  - unsupported             : perangkat/versi Android tidak punya fiturnya
 *  - temporarily_unavailable : hardware ada tapi sedang tidak bisa dipakai
 *
 * Tidak ada izin yang diminta otomatis dari sini: UI meminta satu izin
 * hanya ketika fitur yang membutuhkannya dipakai.
 */
object PermissionManager {

    const val CAMERA = android.Manifest.permission.CAMERA
    const val FINE_LOCATION = android.Manifest.permission.ACCESS_FINE_LOCATION
    const val COARSE_LOCATION = android.Manifest.permission.ACCESS_COARSE_LOCATION
    const val CONTACTS = android.Manifest.permission.READ_CONTACTS
    const val SMS = android.Manifest.permission.READ_SMS
    const val NOTIFICATIONS = "android.permission.POST_NOTIFICATIONS"

    /** fitur -> izin runtime yang dibutuhkan (null = tidak perlu izin). */
    val FEATURE_PERMISSION: Map<String, String?> = mapOf(
        "info" to null,
        "battery" to null,
        "storage" to null,
        "network" to null,
        "network_ssid" to FINE_LOCATION,
        "sensors" to null,
        "sensor" to null,
        "camera" to CAMERA,
        "camera_info" to null,
        "location" to FINE_LOCATION,
        "contacts" to CONTACTS,
        "sms" to SMS,
        "notification" to NOTIFICATIONS,
        "toast" to null,
        "vibrate" to null,
        "clipboard_get" to null,
        "clipboard_set" to null,
        "tts" to null,
        "open_url" to null,
        "dial" to null,
        "share" to null,
        "documents" to null,
        "file_picker" to null,
        "saf_pick" to null,
    )

    fun granted(ctx: Context, permission: String): Boolean =
        ContextCompat.checkSelfPermission(ctx, permission) == PackageManager.PERMISSION_GRANTED

    /** Izin yang dibutuhkan fitur, atau null bila tidak ada. */
    fun permissionFor(feature: String): String? = FEATURE_PERMISSION[feature]

    /** Status nyata satu fitur, termasuk alasan bila tidak bisa dipakai. */
    fun featureStatus(ctx: Context, feature: String): JSONObject {
        val o = JSONObject().put("feature", feature)
        val perm = permissionFor(feature)
        val declared = FEATURE_PERMISSION.containsKey(feature)
        if (!declared) {
            return o.put("status", "unsupported").put("reason", "fitur tidak dikenal")
        }
        if (perm != null && !granted(ctx, perm)) {
            return o.put("status", "not_granted").put("permission", perm)
                .put("reason", "izin ${perm.substringAfterLast('.')} belum diberikan")
        }
        // Fitur khusus hardware: laporkan bila perangkat tidak punya.
        val pm = ctx.packageManager
        when (feature) {
            "camera" -> if (!pm.hasSystemFeature(PackageManager.FEATURE_CAMERA_ANY)) {
                return o.put("status", "unsupported").put("reason", "perangkat tanpa kamera")
            }
            "sensors" -> {
                val sm = ctx.getSystemService(Context.SENSOR_SERVICE) as android.hardware.SensorManager
                if (sm.getSensorList(android.hardware.Sensor.TYPE_ALL).isEmpty()) {
                    return o.put("status", "unsupported").put("reason", "perangkat tanpa sensor")
                }
            }
        }
        return o.put("status", "granted").put("permission", perm ?: "")
    }

    /** Peta status semua fitur untuk layar HP. */
    fun allStatuses(ctx: Context): JSONObject {
        val out = JSONObject()
        for (f in FEATURE_PERMISSION.keys) out.put(f, featureStatus(ctx, f))
        out.put("accessibility", JSONObject()
            .put("status", if (MyosaAccessibilityState.running) "granted" else "permission_required")
            .put("reason", "harus diaktifkan manual di Settings > Aksesibilitas"))
        return out
    }
}

/** Status layanan aksesibilitas (diisi MainActivity/MyosaAccessibilityService). */
object MyosaAccessibilityState {
    @Volatile var enabled: Boolean = false
    @Volatile var running: Boolean = false
}
