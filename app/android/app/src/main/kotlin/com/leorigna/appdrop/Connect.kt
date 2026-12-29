package com.leorigna.appdrop

import android.content.Context
import android.net.Uri
import android.os.Build
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.OutOfQuotaPolicy
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import com.google.android.gms.tasks.Tasks
import com.google.firebase.messaging.FirebaseMessaging
import org.json.JSONObject
import java.io.IOException
import java.util.concurrent.TimeUnit

/** First setup: the phone shows a short code, the server answers it through the relay, the user confirms. */
object Connect {
    /** The code on screen. Asks the relay for a new one when there is none or it is about to expire. */
    @Synchronized
    fun code(context: Context): String {
        val store = Store(context)
        store.connect?.takeIf { it.getLong("until") > System.currentTimeMillis() }?.let { return it.getString("code") }
        val relay = Api(BuildConfig.RELAY_URL, null)
        relay.relayConfig()?.let { store.firebase = it }
        val answer = relay.newCode("${Build.MANUFACTURER} ${Build.MODEL}", pushToken(context))
        val lifetime = TimeUnit.SECONDS.toMillis(answer.getLong("expires_in"))
        answer.put("until", System.currentTimeMillis() + lifetime * 9 / 10)
        store.connect = answer
        return answer.getString("code")
    }

    /** The pairing link of the server that answered, if any. */
    fun offer(context: Context): Uri? {
        val store = Store(context)
        val connect = store.connect ?: return null
        val offer = try {
            Api(BuildConfig.RELAY_URL, connect.getString("secret")).offer(connect.getString("code"))
        } catch (e: ApiException) {
            // The relay forgot the code, for example after a restart. The next code() gets a new one.
            if (e.code == 404) store.connect = null
            throw e
        } ?: return null
        return Uri.Builder().scheme("appdrop").authority("pair")
            .appendQueryParameter("server", offer.getString("server"))
            .appendQueryParameter("code", offer.getString("code"))
            .build()
    }

    /** Without it the setup still works while the app is open. */
    private fun pushToken(context: Context): String? = runCatching {
        Push.start(context)
        Tasks.await(FirebaseMessaging.getInstance().token, 8, TimeUnit.SECONDS)
    }.getOrNull()
}

/** A server answered while the app was not on screen. */
class ConnectWorker(context: Context, params: WorkerParameters) : Worker(context, params) {
    override fun doWork(): Result {
        if (Store(applicationContext).paired) return Result.success()
        return try {
            Connect.offer(applicationContext)?.let {
                if (!MainActivity.showLink(it)) Notifications.connect(applicationContext, it)
            }
            Result.success()
        } catch (_: ApiException) {
            Result.failure()
        } catch (_: IOException) {
            Result.retry()
        }
    }

    companion object {
        fun enqueue(context: Context) {
            val work = OneTimeWorkRequestBuilder<ConnectWorker>()
                .setExpedited(OutOfQuotaPolicy.RUN_AS_NON_EXPEDITED_WORK_REQUEST)
                .build()
            WorkManager.getInstance(context).enqueueUniqueWork("connect", ExistingWorkPolicy.REPLACE, work)
        }
    }
}
