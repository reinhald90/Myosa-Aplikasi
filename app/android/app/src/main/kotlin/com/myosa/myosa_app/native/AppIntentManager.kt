package com.myosa.myosa_app.native

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.widget.Toast
import org.json.JSONObject

/** AppIntentManager — aksi lewat Intent Android resmi (browser, telepon, bagikan, toast). */
object AppIntentManager {

    fun toast(ctx: Context, text: String): JSONObject {
        Handler(Looper.getMainLooper()).post {
            Toast.makeText(ctx, text.take(300), Toast.LENGTH_SHORT).show()
        }
        return JSONObject().put("ok", true).put("result", "toast ditampilkan")
    }

    fun openUrl(ctx: Context, url: String): JSONObject {
        if (!url.startsWith("http://") && !url.startsWith("https://")) {
            return JSONObject().put("ok", false).put("error", "hanya URL http/https yang dibuka")
        }
        return try {
            ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            JSONObject().put("ok", true).put("result", "membuka $url")
        } catch (e: Exception) {
            JSONObject().put("ok", false).put("error", "${e.javaClass.simpleName}: ${e.message}")
        }
    }

    fun dial(ctx: Context, number: String): JSONObject {
        val clean = number.filter { it.isDigit() || it == '+' || it == '*' || it == '#' }
        if (clean.isEmpty()) return JSONObject().put("ok", false).put("error", "nomor kosong")
        return try {
            ctx.startActivity(Intent(Intent.ACTION_DIAL, Uri.parse("tel:$clean"))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            JSONObject().put("ok", true).put("result", "membuka panggilan ke $clean (user yang menekan panggil)")
        } catch (e: Exception) {
            JSONObject().put("ok", false).put("error", "${e.javaClass.simpleName}: ${e.message}")
        }
    }

    fun shareText(ctx: Context, text: String): JSONObject = try {
        val send = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_TEXT, text)
        }
        ctx.startActivity(Intent.createChooser(send, "Bagikan").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        JSONObject().put("ok", true).put("result", "dialog bagikan dibuka")
    } catch (e: Exception) {
        JSONObject().put("ok", false).put("error", "${e.javaClass.simpleName}: ${e.message}")
    }
}
