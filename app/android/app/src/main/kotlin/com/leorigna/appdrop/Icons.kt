package com.leorigna.appdrop

import android.content.Context
import android.content.pm.ApplicationInfo
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.drawable.AdaptiveIconDrawable
import android.graphics.drawable.Drawable
import org.json.JSONObject
import java.io.File

/** The icon of a build, also before the app is on the phone. Square: whoever shows it rounds the corners. */
class Icons(private val context: Context) {
    private val pm = context.packageManager

    /** Null when there is no icon to show. Throws an IOException when the server cannot be reached. */
    fun load(r: JSONObject): Bitmap? {
        local(r, installed = false)?.let { return it }
        if (Sharing(context).onServer(r)) fromServer(r)?.let { return it }
        return local(r)
    }

    /** Without the network. The icon of the [installed] version can be a bit older. */
    fun local(r: JSONObject, installed: Boolean = true): Bitmap? {
        BitmapFactory.decodeFile(cached(r).path)?.let { return it }
        return if (installed) attempt { draw(pm.getApplicationIcon(r.getString("package_name"))) } else null
    }

    private fun fromServer(r: JSONObject): Bitmap? {
        val pack = File.createTempFile("icon", ".apk", context.cacheDir)
        try {
            try {
                Api(Store(context)).downloadIcon(r.getInt("id"), pack)
            } catch (e: ApiException) {
                // No icon in the app, or a server that cannot send icons yet.
                if (e.code == 404) return null else throw e
            }
            val icon = attempt { draw(read(pack)!!) } ?: return null
            val file = cached(r).apply { parentFile!!.mkdirs() }
            file.outputStream().use { icon.compress(Bitmap.CompressFormat.PNG, 100, it) }
            return icon
        } finally {
            pack.delete()
        }
    }

    private fun read(pack: File): Drawable? {
        val info = pm.getPackageArchiveInfo(pack.path, 0)?.applicationInfo ?: return null
        val app = ApplicationInfo(info).apply {
            sourceDir = pack.path
            publicSourceDir = pack.path
        }
        return pm.getResourcesForApplication(app).getDrawable(app.icon, null)
    }

    private fun draw(icon: Drawable): Bitmap {
        val bitmap = Bitmap.createBitmap(SIZE, SIZE, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        if (icon is AdaptiveIconDrawable) {
            // The layers are 108 dp and only the 72 in the middle are seen.
            val edge = SIZE / 4
            for (layer in listOf(icon.background, icon.foreground)) {
                layer?.setBounds(-edge, -edge, SIZE + edge, SIZE + edge)
                layer?.draw(canvas)
            }
        } else {
            val edge = SIZE / 8
            canvas.drawColor(Color.WHITE)
            icon.setBounds(edge, edge, SIZE - edge, SIZE - edge)
            icon.draw(canvas)
        }
        return bitmap
    }

    private fun cached(r: JSONObject) = File(context.cacheDir, "icons/${r.getString("sha256")}.png")

    /** Other people's resources can fail in any way, even run out of memory. That only costs the icon. */
    private fun attempt(work: () -> Bitmap): Bitmap? = runCatching(work).getOrNull()

    companion object {
        private const val SIZE = 288
        const val MAX_BYTES = 32L * 1024 * 1024
    }
}
