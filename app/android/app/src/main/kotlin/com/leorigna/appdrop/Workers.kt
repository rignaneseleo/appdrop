package com.leorigna.appdrop

import android.content.Context
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.OutOfQuotaPolicy
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import androidx.work.workDataOf
import org.json.JSONObject
import java.io.IOException
import java.util.concurrent.TimeUnit

private val online = Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build()

object Sync {
    /** Delivers queued results, then asks for, or starts, whatever is waiting. */
    @Synchronized
    fun run(context: Context): JSONObject {
        val store = Store(context)
        val api = Api(store)
        flushReports(store, api)
        val state = api.sync(store.fcmToken)
        state.optJSONObject("firebase").let {
            if (it?.toString() != store.firebase?.toString()) {
                store.firebase = it
                Push.start(context)
            }
        }
        val installer = Installer(context)
        val releases = state.getJSONArray("releases")
        for (i in 0 until releases.length()) {
            val release = releases.getJSONObject(i)
            if (release.getString("status") != "pending") continue
            try {
                installer.precheck(release)
            } catch (e: InstallProblem) {
                store.queueReport(release.getInt("id"), "failed", e.code, e.message)
                release.put("status", "failed").put("error_code", e.code).put("error", e.message)
                Notifications.failed(context, release)
                continue
            }
            if (installer.mayAutoInstall(release)) {
                InstallWorker.enqueue(context, release)
            } else if (store.markNotified(release.getInt("id"))) {
                Notifications.request(context, release)
            }
        }
        flushReports(store, api)
        return state
    }

    private fun flushReports(store: Store, api: Api) {
        while (store.reports().length() > 0) {
            try {
                api.report(store.reports().getJSONObject(0))
            } catch (e: ApiException) {
                // 404 and 409: the server already moved on. Anything else is worth another try.
                if (e.code != 404 && e.code != 409) throw e
            }
            store.dropFirstReport()
        }
    }
}

class SyncWorker(context: Context, params: WorkerParameters) : Worker(context, params) {
    override fun doWork(): Result {
        if (!Store(applicationContext).paired) return Result.success()
        return try {
            Sync.run(applicationContext)
            MainActivity.notifyChanged()
            Result.success()
        } catch (e: ApiException) {
            if (e.code == 401) Result.failure() else Result.retry()
        } catch (_: IOException) {
            Result.retry()
        }
    }

    companion object {
        fun enqueue(context: Context) {
            val work = OneTimeWorkRequestBuilder<SyncWorker>()
                .setConstraints(online)
                .setExpedited(OutOfQuotaPolicy.RUN_AS_NON_EXPEDITED_WORK_REQUEST)
                .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 15, TimeUnit.SECONDS)
                .build()
            WorkManager.getInstance(context).enqueueUniqueWork("sync", ExistingWorkPolicy.APPEND_OR_REPLACE, work)
        }

        /** Safety net for servers without Firebase and for lost pushes. */
        fun schedule(context: Context) {
            val work = PeriodicWorkRequestBuilder<SyncWorker>(15, TimeUnit.MINUTES).setConstraints(online).build()
            WorkManager.getInstance(context)
                .enqueueUniquePeriodicWork("poll", ExistingPeriodicWorkPolicy.KEEP, work)
        }
    }
}

class InstallWorker(context: Context, params: WorkerParameters) : Worker(context, params) {
    override fun doWork(): Result {
        val id = inputData.getInt("id", 0)
        val store = Store(applicationContext)
        val release = store.job(id) ?: return Result.success() // unpaired in the meantime
        return try {
            Progress.set(id, 0)
            runCatching { Api(store).report(JSONObject().put("id", id).put("status", "installing")) }
            Installer(applicationContext).downloadAndCommit(release)
            store.removeJob(id)
            Result.success()
        } catch (e: InstallProblem) {
            fail(release, e.code, e.message)
        } catch (e: ApiException) {
            if (e.code in 500..599 && runAttemptCount < 4) Result.retry() else fail(release, "download", e.message)
        } catch (e: IOException) {
            if (runAttemptCount < 4) Result.retry() else fail(release, "download", e.message)
        } catch (e: Exception) { // PackageInstaller throws unchecked exceptions, for example on a full disk
            fail(release, "invalid", e.message ?: e.javaClass.simpleName)
        }
    }

    private fun fail(release: JSONObject, code: String, message: String?): Result {
        Progress.set(release.getInt("id"), null)
        val store = Store(applicationContext)
        store.removeJob(release.getInt("id"))
        store.queueReport(release.getInt("id"), "failed", code, message)
        Notifications.failed(applicationContext, release)
        SyncWorker.enqueue(applicationContext)
        return Result.failure()
    }

    companion object {
        fun enqueue(context: Context, release: JSONObject) {
            Store(context).saveJob(release)
            val work = OneTimeWorkRequestBuilder<InstallWorker>()
                .setInputData(workDataOf("id" to release.getInt("id")))
                .setConstraints(online)
                .setExpedited(OutOfQuotaPolicy.RUN_AS_NON_EXPEDITED_WORK_REQUEST)
                .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 15, TimeUnit.SECONDS)
                .build()
            WorkManager.getInstance(context)
                .enqueueUniqueWork("install:${release.getInt("id")}", ExistingWorkPolicy.KEEP, work)
        }
    }
}
