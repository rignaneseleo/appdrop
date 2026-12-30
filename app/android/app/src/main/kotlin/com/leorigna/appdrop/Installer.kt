package com.leorigna.appdrop

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageInfo
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.content.pm.PackageManager.CERT_INPUT_SHA256
import android.content.pm.PackageManager.GET_PERMISSIONS
import android.content.pm.PackageManager.GET_SIGNING_CERTIFICATES
import android.content.pm.PackageManager.NameNotFoundException
import org.json.JSONObject
import org.xmlpull.v1.XmlPullParser
import java.io.File
import java.io.IOException
import java.security.MessageDigest
import java.util.concurrent.ConcurrentHashMap

private const val ANDROID_NS = "http://schemas.android.com/apk/res/android"
private const val MAX_ASSET_COOKIE = 16

/** A problem that a retry cannot fix. [code] is shown to the agent, see FAILURE_HINTS on the server. */
class InstallProblem(val code: String, message: String) : Exception(message)

class Installer(private val context: Context) {
    private val pm = context.packageManager
    private val store = Store(context)

    fun installed(packageName: String): PackageInfo? =
        try {
            pm.getPackageInfo(packageName, GET_PERMISSIONS or GET_SIGNING_CERTIFICATES)
        } catch (_: NameNotFoundException) {
            null
        }

    /** Permissions the user has not already accepted by having the current version installed. */
    fun newPermissions(release: JSONObject): List<String> {
        val current = installed(release.getString("package_name"))?.requestedPermissions?.toSet().orEmpty()
        return release.getJSONArray("permissions").strings().filter { it !in current }
    }

    /** Fail before downloading when Android would refuse the update anyway. */
    fun precheck(release: JSONObject) {
        val name = release.getString("package_name")
        if (BuildConfig.PLAY && name == context.packageName) {
            throw InstallProblem("own_update", "This AppDrop comes from Google Play and gets its updates there.")
        }
        val current = installed(name) ?: return
        // A key rotated with a signing lineage is also reported as a mismatch here.
        if (!pm.hasSigningCertificate(name, release.getString("cert_sha256").hexToByteArray(), CERT_INPUT_SHA256)) {
            throw InstallProblem("signature_mismatch", "The installed app was signed with a different key.")
        }
        if (release.getLong("version_code") < current.longVersionCode) {
            throw InstallProblem(
                "version_downgrade",
                "Version code ${release.getLong("version_code")} is lower than the installed ${current.longVersionCode}.",
            )
        }
    }

    fun mayAutoInstall(release: JSONObject): Boolean {
        val name = release.getString("package_name")
        return !BuildConfig.PLAY && store.autoAgent(name) == release.getJSONObject("agent").getInt("id") &&
            installed(name) != null &&
            newPermissions(release).isEmpty()
    }

    fun downloadAndCommit(release: JSONObject) {
        val id = release.getInt("id")
        val folder = File(context.cacheDir, "apks").apply { mkdirs() }
        val file = File(folder, "$id.apk")
        try {
            precheck(release)
            val sha = Api(store).download(id, file, release.getLong("size")) { Progress.set(id, it) }
            verify(release, file, sha)
            commit(release, file)
        } finally {
            file.delete()
        }
    }

    /** The user approved what the server described, so the file has to be exactly that. */
    private fun verify(release: JSONObject, file: File, sha: String) {
        fun require(ok: Boolean, what: String) {
            if (!ok) throw InstallProblem("integrity", "The downloaded APK does not match what was approved: $what.")
        }
        require(sha == release.getString("sha256"), "checksum")
        val info = pm.getPackageArchiveInfo(file.path, GET_PERMISSIONS or GET_SIGNING_CERTIFICATES)
            ?: throw InstallProblem("invalid", "Android could not read the APK. Check minSdk and the signature.")
        require(info.packageName == release.getString("package_name"), "package name")
        require(info.longVersionCode == release.getLong("version_code"), "version code")
        val shown = release.getJSONArray("permissions").strings().toSet()
        val unexpected = declaredPermissions(info, file) - shown
        require(unexpected.isEmpty(), "permissions (${unexpected.joinToString()})")
        val certs = info.signingInfo?.apkContentsSigners.orEmpty()
            .map { MessageDigest.getInstance("SHA-256").digest(it.toByteArray()).toHex() }
        require(release.getString("cert_sha256") in certs, "signature")
    }

    /**
     * The permissions in the APK's own manifest, which is what the server reads.
     * PackageInfo.requestedPermissions also has the ones Android adds by itself, such as
     * READ_EXTERNAL_STORAGE next to WRITE_EXTERNAL_STORAGE, and Android 14 does not mark them.
     */
    private fun declaredPermissions(info: PackageInfo, file: File): Set<String> {
        val app = ApplicationInfo(info.applicationInfo!!).apply {
            sourceDir = file.path
            publicSourceDir = file.path
        }
        val assets = pm.getResourcesForApplication(app).assets
        // The framework and overlays have a manifest too, so look for the one of this package.
        for (cookie in 0..MAX_ASSET_COOKIE) {
            val xml = try {
                assets.openXmlResourceParser(cookie, "AndroidManifest.xml")
            } catch (_: IOException) {
                continue
            }
            xml.use {
                val found = mutableSetOf<String>()
                var ours = false
                while (xml.next() != XmlPullParser.END_DOCUMENT) {
                    if (xml.eventType != XmlPullParser.START_TAG) continue
                    when (xml.name) {
                        "manifest" -> ours = xml.getAttributeValue(null, "package") == info.packageName
                        "uses-permission", "uses-permission-sdk-23", "uses-permission-sdk-m" ->
                            xml.getAttributeValue(ANDROID_NS, "name")?.let(found::add)
                    }
                }
                if (ours) return found
            }
        }
        throw InstallProblem("invalid", "Android could not read the APK's manifest.")
    }

    private fun commit(release: JSONObject, file: File) {
        val name = release.getString("package_name")
        val installer = pm.packageInstaller
        // A dialog the user swiped away leaves a dead session behind.
        installer.mySessions.filter { it.appPackageName == name }
            .forEach { runCatching { installer.abandonSession(it.sessionId) } }

        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL).apply {
            setAppPackageName(name)
            setSize(file.length())
            setInstallReason(PackageManager.INSTALL_REASON_USER)
            // Android still asks when this is a first install or another installer owns the app.
            setRequireUserAction(
                if (BuildConfig.PLAY) {
                    PackageInstaller.SessionParams.USER_ACTION_REQUIRED
                } else {
                    PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED
                },
            )
        }
        val sessionId = installer.createSession(params)
        installer.openSession(sessionId).use { session ->
            session.openWrite("base.apk", 0, file.length()).use { out ->
                file.inputStream().use { it.copyTo(out, 128 * 1024) }
                session.fsync(out)
            }
            val callback = Intent(context, InstallReceiver::class.java)
                .putExtra("release", release.toString())
            // Mutable because Android adds the status extras to it.
            val pending = PendingIntent.getBroadcast(
                context, sessionId, callback, PendingIntent.FLAG_MUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            Progress.set(release.getInt("id"), Progress.INSTALLING)
            session.commit(pending.intentSender)
        }
    }
}

/** Download percentage by release id, for the open UI only. 101 means that Android is installing. */
object Progress {
    const val INSTALLING = 101
    private val values = ConcurrentHashMap<Int, Int>()

    fun get(id: Int): Int? = values[id]

    fun set(id: Int, percent: Int?) {
        if (percent == null) values.remove(id) else values[id] = percent
        MainActivity.notifyChanged()
    }
}

fun org.json.JSONArray.strings(): List<String> = (0 until length()).map(::getString)
