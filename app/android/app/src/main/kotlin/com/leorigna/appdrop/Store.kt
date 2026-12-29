package com.leorigna.appdrop

import android.content.Context
import androidx.core.content.edit
import org.json.JSONArray
import org.json.JSONObject

/** Everything the phone remembers. Auto-update consent lives here, so the server cannot grant it. */
class Store(context: Context) {
    private val prefs = context.getSharedPreferences("appdrop", Context.MODE_PRIVATE)

    val server: String? get() = prefs.getString("server", null)
    val token: String? get() = prefs.getString("token", null)
    val paired: Boolean get() = token != null

    var firebase: JSONObject?
        get() = prefs.getString("firebase", null)?.let(::JSONObject)
        set(value) = prefs.edit { putString("firebase", value?.toString()) }

    var fcmToken: String?
        get() = prefs.getString("fcm_token", null)
        set(value) = prefs.edit { putString("fcm_token", value) }

    /** The code this phone shows until a server answers: code, secret, until. */
    var connect: JSONObject?
        get() = prefs.getString("connect", null)?.let(::JSONObject)
        set(value) = prefs.edit(commit = true) { putString("connect", value?.toString()) }

    fun savePairing(server: String, token: String, firebase: JSONObject?) = prefs.edit(commit = true) {
        clear()
        putString("server", server)
        putString("token", token)
        putString("firebase", firebase?.toString())
    }

    fun clear() = prefs.edit(commit = true) { clear() }

    /** Auto-update is granted to one agent for one app. Another agent has to ask. */
    fun autoAgent(packageName: String): Int = prefs.getInt("auto:$packageName", 0)

    fun setAuto(packageName: String, agentId: Int?) = prefs.edit {
        if (agentId == null) remove("auto:$packageName") else putInt("auto:$packageName", agentId)
    }

    /** WorkManager caps its input at 10 KB, so an approved release is kept here until its worker is done. */
    fun saveJob(release: JSONObject) = prefs.edit(commit = true) {
        putString("job:${release.getInt("id")}", release.toString())
    }

    fun job(id: Int): JSONObject? = prefs.getString("job:$id", null)?.let(::JSONObject)

    fun removeJob(id: Int) = prefs.edit { remove("job:$id") }

    fun markNotified(releaseId: Int): Boolean {
        val last = prefs.getInt("last_notified", 0)
        if (releaseId <= last) return false
        prefs.edit { putInt("last_notified", releaseId) }
        return true
    }

    // Results wait here until the server has them, so a lost connection does not lose an outcome.
    fun queueReport(releaseId: Int, status: String, code: String? = null, error: String? = null) = synchronized(LOCK) {
        val list = reports()
        list.put(JSONObject().put("id", releaseId).put("status", status).put("error_code", code).put("error", error))
        prefs.edit(commit = true) { putString("reports", list.toString()) }
    }

    fun reports(): JSONArray = JSONArray(prefs.getString("reports", "[]"))

    fun dropFirstReport() = synchronized(LOCK) {
        val list = reports()
        list.remove(0)
        prefs.edit(commit = true) { putString("reports", list.toString()) }
    }

    private companion object {
        val LOCK = Any()
    }
}
