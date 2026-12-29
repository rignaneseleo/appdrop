package com.leorigna.appdrop

import android.content.ClipData
import android.content.Context
import android.content.Intent
import androidx.core.content.FileProvider
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.util.concurrent.TimeUnit

private const val APK_MIME = "application/vnd.android.package-archive"

/** Hands an APK to another app as a file. */
class Sharing(private val context: Context) {
    private val installer = Installer(context)

    /** The server deletes an APK once it is installed, declined or replaced. */
    fun onServer(release: JSONObject): Boolean {
        val status = release.getString("status")
        return release.optBoolean("has_apk", status == "pending" || status == "installing" || status == "failed")
    }

    /** The APK of the installed app, if that is this version and a single file. */
    fun onPhone(release: JSONObject): File? {
        val current = installer.installed(release.getString("package_name")) ?: return null
        val app = current.applicationInfo ?: return null
        if (current.longVersionCode != release.getLong("version_code") || !app.splitSourceDirs.isNullOrEmpty()) return null
        return File(app.sourceDir)
    }

    /** Copies or downloads the APK, and returns the share sheet for it. */
    fun prepare(release: JSONObject): Intent {
        val folder = File(context.cacheDir, "shared")
        // The other app may read the file long after the share sheet closed.
        val old = System.currentTimeMillis() - TimeUnit.DAYS.toMillis(1)
        folder.listFiles()?.filter { it.lastModified() < old }?.forEach { it.deleteRecursively() }

        val target = File(File(folder, release.getString("sha256")).apply { mkdirs() }, fileName(release))
        if (!target.exists()) {
            val part = File(target.path + ".part")
            try {
                val local = if (release.getString("status") == "installed") onPhone(release) else null
                if (local != null) local.copyTo(part, overwrite = true) else download(release, part)
                if (!part.renameTo(target)) throw IOException("Could not save the APK.")
            } finally {
                part.delete()
            }
        }

        val uri = FileProvider.getUriForFile(context, "${context.packageName}.files", target)
        val send = Intent(Intent.ACTION_SEND).setType(APK_MIME)
            .putExtra(Intent.EXTRA_STREAM, uri)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        send.clipData = ClipData.newRawUri(target.name, uri)
        return Intent.createChooser(send, null)
    }

    private fun download(release: JSONObject, target: File) {
        val sha = Api(Store(context)).download(release.getInt("id"), target, release.getLong("size")) {}
        if (sha != release.getString("sha256")) {
            throw InstallProblem("integrity", "The downloaded APK does not match its checksum.")
        }
    }

    /** For example "Demo-1.2.apk". The label comes from the APK, so it can contain anything. */
    private fun fileName(release: JSONObject): String {
        fun clean(s: String) = s.replace(Regex("[^\\p{L}\\p{N}._-]+"), "_").trim('_', '.').take(60)
        val name = clean(release.getString("label")).ifEmpty { clean(release.getString("package_name")) }
        return "$name-${clean(release.getString("version_name"))}.apk"
    }
}
