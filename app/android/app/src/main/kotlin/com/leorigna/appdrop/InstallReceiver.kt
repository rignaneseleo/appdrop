package com.leorigna.appdrop

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import org.json.JSONObject

/** Receives the outcome of a PackageInstaller session. */
class InstallReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val release = JSONObject(intent.getStringExtra("release") ?: return)
        val id = release.getInt("id")
        val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
        val message = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE).orEmpty()

        if (status == PackageInstaller.STATUS_PENDING_USER_ACTION) {
            val confirm = intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java) ?: return
            Progress.set(id, null)
            if (!MainActivity.startFromForeground(confirm)) Notifications.confirm(context, release, confirm)
            return
        }

        val store = Store(context)
        Progress.set(id, null)
        if (status == PackageInstaller.STATUS_SUCCESS) {
            store.queueReport(id, "installed")
            Notifications.installed(context, release)
        } else {
            // The constant exists only from API 36.1 on.
            val unverified = intent.hasExtra("android.content.pm.extra.DEVELOPER_VERIFICATION_FAILURE_REASON")
            val code = if (unverified) "developer_verification" else errorCode(status, message)
            store.queueReport(id, "failed", code, message.ifBlank { "Install status $status" })
            if (code == "canceled") Notifications.cancel(context, release) else Notifications.failed(context, release)
        }
        SyncWorker.enqueue(context)
    }

    private fun errorCode(status: Int, message: String): String = when {
        "UPDATE_INCOMPATIBLE" in message || "signatures do not match" in message -> "signature_mismatch"
        "VERSION_DOWNGRADE" in message -> "version_downgrade"
        status == PackageInstaller.STATUS_FAILURE_ABORTED -> "canceled"
        status == PackageInstaller.STATUS_FAILURE_BLOCKED -> "blocked"
        status == PackageInstaller.STATUS_FAILURE_INCOMPATIBLE -> "incompatible"
        status == PackageInstaller.STATUS_FAILURE_STORAGE -> "storage"
        else -> "invalid"
    }
}
