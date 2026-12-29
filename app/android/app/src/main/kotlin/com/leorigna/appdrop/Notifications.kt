package com.leorigna.appdrop

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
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
        post(context, r, REQUESTS, "$agent wants to $verb ${r.getString("label")}", text, openApp(context))
    }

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
