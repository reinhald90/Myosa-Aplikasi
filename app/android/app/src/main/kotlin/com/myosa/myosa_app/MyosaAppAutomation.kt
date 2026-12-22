package com.myosa.myosa_app

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ResolveInfo
import android.net.Uri
import android.provider.Settings
import com.myosa.myosa_app.native.MyosaAccessibilityState
import org.json.JSONArray
import org.json.JSONObject

/**
 * MyosaAppAutomation — automasi aplikasi Android (v6.0.0).
 *
 * Semua lewat mekanisme resmi Android (PackageManager + Intent), tanpa root
 * dan tanpa Termux. Setiap fungsi mengembalikan JSON yang jujur:
 *
 *   {"ok": true, "result": "...", "data": {...}}   berhasil
 *   {"ok": false, "error": "alasan jelas"}          gagal / aplikasi tidak ada
 *
 * Aksi yang bisa membuka aplikasi lain atau mengirim data selalu melaporkan
 * apa yang benar-benar dilakukan (dialog yang tampil, bukan tebakan).
 */
object MyosaAppAutomation {

    private const val MAX_APPS = 200

    /** Daftar aplikasi yang bisa dibuka (launcher) + label + package. */
    fun listApps(ctx: Context, query: String = "", limit: Int = 100): JSONObject {
        val pm = ctx.packageManager
        val intent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        val resolved: List<ResolveInfo> = pm.queryIntentActivities(intent, 0)
        val q = query.trim().lowercase()
        val arr = JSONArray()
        var total = 0
        for (ri in resolved) {
            val pkg = ri.activityInfo?.packageName ?: continue
            val label = (ri.loadLabel(pm) ?: pkg).toString()
            if (q.isNotEmpty() && !label.lowercase().contains(q) &&
                !pkg.lowercase().contains(q)) continue
            total++
            if (arr.length() < limit.coerceIn(1, MAX_APPS)) {
                arr.put(JSONObject()
                    .put("package", pkg)
                    .put("label", label)
                    .put("activity", ri.activityInfo?.name ?: ""))
            }
        }
        return JSONObject()
            .put("ok", true)
            .put("count", total)
            .put("shown", arr.length())
            .put("apps", arr)
            .put("result", "$total aplikasi ditemukan" +
                if (q.isNotEmpty()) " untuk \"$query\"" else "")
    }

    /** Info satu aplikasi: terpasang? versi, label, dan apakah punya launcher. */
    fun appInfo(ctx: Context, pkg: String): JSONObject {
        val clean = pkg.trim()
        if (clean.isEmpty()) return JSONObject().put("ok", false).put("error", "package kosong")
        val pm = ctx.packageManager
        return try {
            val pi = pm.getPackageInfo(clean, 0)
            val launch = pm.getLaunchIntentForPackage(clean)
            val label = pi.applicationInfo?.loadLabel(pm)?.toString() ?: clean
            JSONObject()
                .put("ok", true)
                .put("package", clean)
                .put("label", label)
                .put("version_name", pi.versionName ?: "")
                .put("version_code", if (android.os.Build.VERSION.SDK_INT >= 28)
                    pi.longVersionCode else pi.versionCode.toLong())
                .put("launchable", launch != null)
                .put("enabled", pi.applicationInfo?.enabled == true)
                .put("result", "$label (${pi.versionName ?: "?"}) terpasang")
        } catch (e: PackageManager.NameNotFoundException) {
            JSONObject().put("ok", false)
                .put("installed", false)
                .put("package", clean)
                .put("error", "aplikasi tidak terpasang: $clean")
        } catch (e: Exception) {
            JSONObject().put("ok", false).put("error", "${e.javaClass.simpleName}: ${e.message}")
        }
    }

    /** Apakah aplikasi terpasang (cek ringkas untuk workflow). */
    fun isInstalled(ctx: Context, pkg: String): Boolean = try {
        ctx.packageManager.getPackageInfo(pkg.trim(), 0)
        true
    } catch (_: Exception) {
        false
    }

    /** Buka aplikasi lewat launcher intent. */
    fun openApp(ctx: Context, pkg: String): JSONObject {
        val clean = pkg.trim()
        if (clean.isEmpty()) return JSONObject().put("ok", false).put("error", "package kosong")
        return try {
            val intent = ctx.packageManager.getLaunchIntentForPackage(clean)
                ?: return JSONObject().put("ok", false)
                    .put("installed", isInstalled(ctx, clean))
                    .put("error", if (isInstalled(ctx, clean))
                        "aplikasi terpasang tetapi tidak punya layar utama (tidak bisa dibuka)"
                    else "aplikasi tidak terpasang: $clean")
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            ctx.startActivity(intent)
            JSONObject().put("ok", true).put("result", "membuka $clean")
        } catch (e: Exception) {
            JSONObject().put("ok", false).put("error", "${e.javaClass.simpleName}: ${e.message}")
        }
    }

    /**
     * Buka activity tertentu di dalam package:
     *   pkg + activity (mis. "com.app/.EditorActivity" atau nama lengkap).
     * Gagal jelas bila activity tidak ada / tidak diekspor.
     */
    fun launchActivity(ctx: Context, pkg: String, activity: String): JSONObject {
        val p = pkg.trim()
        val act = activity.trim()
        if (p.isEmpty() || act.isEmpty()) {
            return JSONObject().put("ok", false).put("error", "package dan activity wajib")
        }
        val full = if (act.startsWith(".")) "$p$act" else if (!act.contains(".")) "$p.$act" else act
        return try {
            val intent = Intent().setClassName(p, full).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            ctx.startActivity(intent)
            JSONObject().put("ok", true).put("result", "membuka $full")
        } catch (e: Exception) {
            JSONObject().put("ok", false)
                .put("error", "activity tidak bisa dibuka ($full): ${e.javaClass.simpleName}: ${e.message}")
        }
    }

    /** Buka deep link / URL (mis. myapp://... atau https://...). */
    fun openDeepLink(ctx: Context, url: String, pkg: String = ""): JSONObject {
        val u = url.trim()
        if (!u.contains("://")) {
            return JSONObject().put("ok", false).put("error", "bukan deep link/URL valid: $u")
        }
        return try {
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(u))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            if (pkg.isNotBlank()) intent.setPackage(pkg.trim())
            val hits = ctx.packageManager.queryIntentActivities(intent, 0)
            if (hits.isEmpty()) {
                return JSONObject().put("ok", false)
                    .put("error", "tidak ada aplikasi yang bisa membuka link ini" +
                        (if (pkg.isNotBlank()) " (package $pkg)" else ""))
            }
            ctx.startActivity(intent)
            JSONObject().put("ok", true)
                .put("handler", hits.first().activityInfo?.packageName ?: "")
                .put("result", "membuka $u")
        } catch (e: Exception) {
            JSONObject().put("ok", false).put("error", "${e.javaClass.simpleName}: ${e.message}")
        }
    }

    /** Kirim teks lewat dialog bagikan Android. */
    fun shareText(ctx: Context, text: String): JSONObject {
        val body = text.trim()
        if (body.isEmpty()) {
            return JSONObject().put("ok", false).put("error", "teks kosong, tidak ada yang dibagikan")
        }
        return try {
            // v8.4.0: FLAG_ACTIVITY_NEW_TASK harus ada di chooser (dipanggil dari
            // applicationContext); EXTRA_SUBJECT membantu aplikasi penerima.
            val send = Intent(Intent.ACTION_SEND).apply {
                type = "text/plain"
                putExtra(Intent.EXTRA_TEXT, body)
                putExtra(Intent.EXTRA_SUBJECT, "Myosa")
            }
            val chooser = Intent.createChooser(send, "Bagikan").apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            val targets = ctx.packageManager.queryIntentActivities(send, 0)
            if (targets.isEmpty()) {
                return JSONObject().put("ok", false)
                    .put("error", "tidak ada aplikasi yang bisa menerima teks untuk dibagikan")
            }
            ctx.startActivity(chooser)
            JSONObject().put("ok", true)
                .put("targets", targets.size)
                .put("result", "dialog bagikan dibuka (${targets.size} aplikasi)")
        } catch (e: Exception) {
            JSONObject().put("ok", false).put("error", "${e.javaClass.simpleName}: ${e.message}")
        }
    }

    /**
     * Kirim SATU ATAU BANYAK berkas lewat Android share sheet (ACTION_SEND_MULTIPLE).
     * Berkas diambil dari folder aplikasi (FileProvider) atau URI content://
     * yang sudah punya izin (hasil SAF picker).
     */
    fun shareFiles(ctx: Context, paths: List<String>, mime: String = "*/*",
                   text: String = ""): JSONObject {
        val clean = paths.map { it.trim() }.filter { it.isNotEmpty() }
        if (clean.isEmpty()) return JSONObject().put("ok", false).put("error", "tidak ada berkas")
        val uris = ArrayList<Uri>()
        val missing = ArrayList<String>()
        for (p in clean) {
            if (p.startsWith("content://")) {
                uris.add(Uri.parse(p))
                continue
            }
            val f = java.io.File(p)
            if (!f.isFile) { missing.add(p); continue }
            try {
                uris.add(androidx.core.content.FileProvider.getUriForFile(ctx, "${ctx.packageName}.fileprovider", f))
            } catch (e: Exception) {
                missing.add("$p (${e.javaClass.simpleName})")
            }
        }
        if (uris.isEmpty()) {
            return JSONObject().put("ok", false)
                .put("error", "berkas tidak bisa dibagikan: ${missing.joinToString(", ")}")
        }
        return try {
            val intent = if (uris.size == 1) {
                Intent(Intent.ACTION_SEND).apply {
                    type = mime
                    putExtra(Intent.EXTRA_STREAM, uris[0])
                    if (text.isNotEmpty()) putExtra(Intent.EXTRA_TEXT, text)
                }
            } else {
                Intent(Intent.ACTION_SEND_MULTIPLE).apply {
                    type = mime
                    putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
                    if (text.isNotEmpty()) putExtra(Intent.EXTRA_TEXT, text)
                }
            }
            intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            val chooser = Intent.createChooser(intent, "Bagikan ${uris.size} berkas")
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
            ctx.startActivity(chooser)
            JSONObject().put("ok", true)
                .put("count", uris.size)
                .put("skipped", missing.size)
                .put("result", "dialog bagikan dibuka untuk ${uris.size} berkas" +
                    if (missing.isNotEmpty()) " (${missing.size} dilewati)" else "")
        } catch (e: Exception) {
            JSONObject().put("ok", false).put("error", "${e.javaClass.simpleName}: ${e.message}")
        }
    }

    /** Status automasi: apa yang tersedia dan apa yang butuh izin. */
    fun status(ctx: Context, activity: Activity? = null): JSONObject {
        val a11y = MyosaAccessibilityService.instance != null
        val pm = ctx.packageManager
        val launcher = pm.queryIntentActivities(
            Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER), 0).size
        return JSONObject()
            .put("ok", true)
            .put("launcher_apps", launcher)
            .put("accessibility", a11y)
            .put("accessibility_enabled", MyosaAccessibilityState.enabled)
            .put("share_supported", true)
            .put("deep_link_supported", true)
            .put("activity_launch_supported", true)
            .put("file_provider", "${ctx.packageName}.fileprovider")
            .put("android", android.os.Build.VERSION.SDK_INT)
            .put("result", "$launcher aplikasi bisa dibuka; aksesibilitas " +
                (if (a11y) "aktif" else "belum aktif"))
    }

    /** Buka Pengaturan aplikasi tertentu (halaman info). */
    fun openAppSettings(ctx: Context, pkg: String): JSONObject = try {
        val i = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
            Uri.parse("package:${pkg.trim()}")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        ctx.startActivity(i)
        JSONObject().put("ok", true).put("result", "membuka pengaturan $pkg")
    } catch (e: Exception) {
        JSONObject().put("ok", false).put("error", "${e.javaClass.simpleName}: ${e.message}")
    }
}
