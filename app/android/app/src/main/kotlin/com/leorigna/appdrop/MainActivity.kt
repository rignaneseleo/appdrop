package com.leorigna.appdrop

import android.Manifest
import android.app.NotificationManager
import android.content.ActivityNotFoundException
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager.PERMISSION_GRANTED
import android.graphics.Bitmap
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.lang.ref.WeakReference
import java.util.concurrent.Executor
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private lateinit var channel: MethodChannel
    private val io = Executors.newSingleThreadExecutor()

    // Apart from io, because sharing can include a long download.
    private val sharing = Executors.newSingleThreadExecutor()
    private val icons = Executors.newSingleThreadExecutor()
    private val store by lazy { Store(applicationContext) }
    private val installer by lazy { Installer(applicationContext) }
    private var resumed = false

    /** Android removes an app after its dialog has closed, so coming back to this screen is too early to look. */
    private val removed = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) = notifyChanged()
    }
    @Volatile private var pairLink: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        pairLink = intent?.dataString
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "appdrop")
        channel.setMethodCallHandler(::handle)
        current = WeakReference(this)
        registerReceiver(removed, IntentFilter(Intent.ACTION_PACKAGE_REMOVED).apply { addDataScheme("package") })
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        intent.dataString?.let {
            pairLink = it
            channel.invokeMethod("changed", null)
        }
    }

    override fun onResume() {
        super.onResume()
        resumed = true
        channel.invokeMethod("changed", null)
    }

    override fun onPause() {
        resumed = false
        super.onPause()
    }

    override fun onDestroy() {
        unregisterReceiver(removed)
        io.shutdown()
        sharing.shutdown()
        icons.shutdown()
        super.onDestroy()
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "state" -> result.success(state())
            "takePairLink" -> result.success(pairLink.also { pairLink = null })
            "pair" -> background(result) { pair(call.argument("server")!!, call.argument("code")!!) }
            "tryDemo" -> background(result) { pair("${BuildConfig.RELAY_URL}/demo", "demo") }
            "connectCode" -> background(result) { Connect.code(applicationContext) }
            "checkOffer" -> background(result) {
                Connect.offer(applicationContext)?.also { pairLink = it.toString() } != null
            }
            "declineOffer" -> background(result) { store.connect = null }
            "unpair" -> background(result) {
                // The phone forgets the server even when the server cannot be reached.
                runCatching { Api(store).unpair() }
                store.clear()
            }
            "sync" -> background(result) { describe(Sync.run(applicationContext)).toString() }
            "history" -> background(result) { describe(history()).toString() }
            "icon" -> background(result, icons) {
                Icons(applicationContext).load(JSONObject(call.argument<String>("release")!!))?.let { icon ->
                    ByteArrayOutputStream().also { icon.compress(Bitmap.CompressFormat.PNG, 100, it) }.toByteArray()
                }
            }
            "share" -> background(result, sharing) {
                val release = JSONObject(call.argument<String>("release")!!)
                val intent = Sharing(applicationContext).prepare(release)
                runOnUiThread { if (resumed) startActivity(intent) }
            }
            "install" -> {
                val release = JSONObject(call.argument<String>("release")!!)
                val agent = release.getJSONObject("agent").getInt("id")
                store.setAuto(release.getString("package_name"), agent.takeIf { call.argument<Boolean>("auto")!! })
                Progress.set(release.getInt("id"), 0)
                InstallWorker.enqueue(applicationContext, release)
                result.success(null)
            }
            "reject" -> background(result) {
                val release = JSONObject(call.argument<String>("release")!!)
                store.queueReport(release.getInt("id"), "rejected")
                Notifications.cancel(applicationContext, release)
            }
            "setAuto" -> {
                store.setAuto(call.argument("package")!!, call.argument("agent"))
                result.success(null)
            }
            "revokeAgent" -> background(result) { Api(store).revokeAgent(call.argument("id")!!) }
            "open" -> {
                packageManager.getLaunchIntentForPackage(call.argument("package")!!)?.let(::startActivity)
                result.success(null)
            }
            "browse" -> try {
                startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(call.argument("url"))))
                result.success(null)
            } catch (e: ActivityNotFoundException) {
                result.error("no_browser", "No app on this phone can open the link.", null)
            }
            "uninstall" -> {
                startActivity(Intent(Intent.ACTION_DELETE, Uri.parse("package:" + call.argument("package"))))
                result.success(null)
            }
            "allowInstalls" -> {
                startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")))
                result.success(null)
            }
            "allowNotifications" -> {
                askForNotifications()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun state() = mapOf(
        "play" to BuildConfig.PLAY,
        "paired" to store.paired,
        "server" to store.server,
        "push" to (store.firebase != null),
        "canInstall" to packageManager.canRequestPackageInstalls(),
        "canNotify" to getSystemService(NotificationManager::class.java).areNotificationsEnabled(),
    )

    private fun pair(server: String, code: String) {
        val answer = Api(server, null).pair(code, "${Build.MANUFACTURER} ${Build.MODEL}", Build.VERSION.SDK_INT)
        store.savePairing(server, answer.getString("token"), answer.optJSONObject("firebase"))
        Notifications.cancelConnect(applicationContext)
        Push.start(applicationContext)
        SyncWorker.schedule(applicationContext)
    }

    /** Servers before 0.3 have no history of their own, but the sync has the latest results. */
    private fun history(): JSONObject =
        try {
            Api(store).history()
        } catch (e: ApiException) {
            if (e.code != 404) throw e
            Sync.run(applicationContext)
        }

    /** Adds what only the phone knows: installed version, new permissions, consent and progress. */
    private fun describe(state: JSONObject): JSONObject {
        val releases = state.getJSONArray("releases")
        val sharing = Sharing(applicationContext)
        val newestInstalled = mutableSetOf<String>()
        for (i in 0 until releases.length()) {
            val r = releases.getJSONObject(i)
            val name = r.getString("package_name")
            val current = installer.installed(name)
            r.put("installed_version", current?.versionName)
            r.put("is_installed", current != null)
            r.put("can_open", packageManager.getLaunchIntentForPackage(name) != null)
            r.put("new_permissions", org.json.JSONArray(installer.newPermissions(r)))
            r.put("auto", store.autoAgent(name) == r.getJSONObject("agent").getInt("id"))
            // The Play version only sees apps with a launcher icon.
            if (BuildConfig.PLAY && current == null && r.optString("error_code") == "signature_mismatch") {
                r.put("error_code", "unseen_app")
            }
            r.put("progress", Progress.get(r.getInt("id")))
            // The list has the newest first. An older install is no longer on the phone.
            val newest = r.getString("status") == "installed" && newestInstalled.add(name)
            r.put("can_share", sharing.onServer(r) || (newest && sharing.onPhone(r) != null))
        }
        return state
    }

    private fun askForNotifications() {
        val permission = Manifest.permission.POST_NOTIFICATIONS
        val canAsk = Build.VERSION.SDK_INT >= 33 && checkSelfPermission(permission) != PERMISSION_GRANTED &&
            (!asked || shouldShowRequestPermissionRationale(permission))
        if (canAsk) {
            asked = true
            requestPermissions(arrayOf(permission), 1)
        } else {
            startActivity(
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName),
            )
        }
    }

    private fun background(result: MethodChannel.Result, on: Executor = io, work: () -> Any?) {
        on.execute {
            val answer = runCatching(work)
            runOnUiThread {
                answer.fold({ result.success(if (it is Unit) null else it) }) { e ->
                    when (e) {
                        is ApiException -> result.error("http_${e.code}", e.message, null)
                        is IOException -> result.error("offline", "Cannot reach the server. ${e.message.orEmpty()}", null)
                        else -> result.error("error", e.message ?: e.javaClass.simpleName, null)
                    }
                }
            }
        }
    }

    companion object {
        private var current = WeakReference<MainActivity>(null)
        private var asked = false
        private val main = Handler(Looper.getMainLooper())

        fun notifyChanged() {
            main.post { current.get()?.takeIf { it.resumed }?.channel?.invokeMethod("changed", null) }
        }

        /** False when the app is not on screen. */
        fun showLink(link: Uri): Boolean {
            val activity = current.get()?.takeIf { it.resumed } ?: return false
            activity.pairLink = link.toString()
            notifyChanged()
            return true
        }

        /** Background activity starts are blocked, so this only works while the app is on screen. */
        fun startFromForeground(intent: Intent): Boolean {
            val activity = current.get()?.takeIf { it.resumed } ?: return false
            activity.startActivity(intent)
            return true
        }
    }
}
