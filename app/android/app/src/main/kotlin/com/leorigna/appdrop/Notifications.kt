package com.leorigna.appdrop

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import org.json.JSONObject

/** One notification per app, so a newer build replaces the older request. */
object Notifications {
    private const val REQUESTS = "requests"
    private const val RESULTS = "results"

    fun createChannels(context: Context) {
        manager(context).createNotificationChannels(
            listOf(
                NotificationChannel(REQUESTS, "Install requests", NotificationManager.IMPORTANCE_HIGH),
                NotificationChannel(RESULTS, "Finished installs", NotificationManager.IMPORTANCE_LOW),
            ),
        )
    }

    fun request(context: Context, r: JSONObject) {
        val verb = if (Installer(context).installed(r.getString("package_name")) == null) "install" else "update"
        val agent = r.getJSONObject("agent").getString("name")
        val text = r.getString("note").ifBlank { "Version ${r.getString("version_name")}. Tap to review." }
        // Gets the icon from the server, so that it is there for this and the next notifications.
        runCatching { Icons(context).load(r) }
        post(context, r, REQUESTS, "$agent wants to $verb ${r.getString("label")}", text, openApp(context))
    }

    fun connect(context: Context, link: Uri) {
        val open = Intent(Intent.ACTION_VIEW, link, context, MainActivity::class.java)
        val tap = PendingIntent.getActivity(
            context, 0, open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val server = Uri.parse(link.getQueryParameter("server")).authority
        val n = Notification.Builder(context, REQUESTS)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle("Connect to $server?")
            .setContentText("Your agent's server is ready. Tap to connect.")
            .setContentIntent(tap)
            .setAutoCancel(true)
            .build()
        manager(context).notify("connect", 1, n)
    }

    fun cancelConnect(context: Context) = manager(context).cancel("connect", 1)

    fun confirm(context: Context, r: JSONObject, confirm: Intent) {
        val tap = PendingIntent.getActivity(
            context, r.getInt("id"), confirm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        post(context, r, REQUESTS, "${r.getString("label")} is ready", "Tap to confirm the install.", tap)
    }

    fun installed(context: Context, r: JSONObject) {
        val launch = context.packageManager.getLaunchIntentForPackage(r.getString("package_name"))
        val tap = launch?.let { PendingIntent.getActivity(context, r.getInt("id"), it, PendingIntent.FLAG_IMMUTABLE) }
        val text = if (launch == null) "Version ${r.getString("version_name")}" else "Tap to open it."
        val title = "${r.getString("label")} ${r.getString("version_name")} installed"
        post(context, r, RESULTS, title, text, tap ?: openApp(context))
    }

    fun failed(context: Context, r: JSONObject) =
        post(context, r, REQUESTS, "${r.getString("label")} was not installed", "Tap to see why.", openApp(context))

    fun cancel(context: Context, r: JSONObject) = manager(context).cancel(r.getString("package_name"), 1)

    private fun post(c: Context, r: JSONObject, channel: String, title: String, text: String, tap: PendingIntent) {
        val n = Notification.Builder(c, channel)
            .setSmallIcon(R.drawable.ic_notification)
            .setLargeIcon(Icons(c).local(r))
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(Notification.BigTextStyle().bigText(text))
            .setContentIntent(tap)
            .setAutoCancel(true)
            .build()
        manager(c).notify(r.getString("package_name"), 1, n)
    }

    private fun openApp(c: Context) =
        PendingIntent.getActivity(c, 0, Intent(c, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)

    private fun manager(c: Context) = c.getSystemService(NotificationManager::class.java)
}
