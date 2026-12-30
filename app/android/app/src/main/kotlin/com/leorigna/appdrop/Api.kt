package com.leorigna.appdrop

import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest

class ApiException(val code: Int, message: String) : IOException(message)

class Api(private val server: String, private val token: String?) {
    constructor(store: Store) : this(store.server!!, store.token)

    fun pair(code: String, name: String, sdk: Int): JSONObject =
        call("POST", "/api/pair", JSONObject().put("code", code).put("name", name).put("sdk", sdk))

    // The relay, see Connect.kt.
    fun relayConfig(): JSONObject? = call("GET", "/relay/config").optJSONObject("firebase")

    fun newCode(name: String, fcmToken: String?): JSONObject =
        call("POST", "/relay/codes", JSONObject().put("name", name).put("fcm_token", fcmToken))

    fun offer(code: String): JSONObject? = call("GET", "/relay/codes/$code").optJSONObject("offer")

    fun sync(fcmToken: String?): JSONObject =
        call("POST", "/api/device/sync", JSONObject().put("fcm_token", fcmToken))

    fun history(): JSONObject = call("GET", "/api/device/history")

    fun report(r: JSONObject) {
        val body = JSONObject().put("status", r.getString("status"))
            .put("error_code", r.opt("error_code")).put("error", r.opt("error"))
        call("POST", "/api/device/releases/${r.getInt("id")}/status", body)
    }

    fun revokeAgent(id: Int) {
        call("DELETE", "/api/device/agents/$id")
    }

    fun unpair() {
        call("POST", "/api/device/unpair")
    }

    /** Downloads to [target] and returns the SHA-256 of what was written. */
    fun download(releaseId: Int, target: File, size: Long, onProgress: (Int) -> Unit): String {
        val c = open("GET", "/api/device/releases/$releaseId/apk")
        try {
            check(c)
            val digest = MessageDigest.getInstance("SHA-256")
            var done = 0L
            var percent = -1
            c.inputStream.use { input ->
                target.outputStream().use { out ->
                    val buffer = ByteArray(128 * 1024)
                    while (true) {
                        val n = input.read(buffer)
                        if (n < 0) break
                        out.write(buffer, 0, n)
                        digest.update(buffer, 0, n)
                        done += n
                        if (done > size) throw InstallProblem("integrity", "The download is larger than announced.")
                        val p = (done * 100 / size).toInt()
                        if (p != percent) onProgress(p.also { percent = it })
                    }
                }
            }
            return digest.digest().toHex()
        } finally {
            c.disconnect()
        }
    }

    fun downloadIcon(releaseId: Int, target: File) {
        val c = open("GET", "/api/device/releases/$releaseId/icon")
        try {
            check(c)
            if (c.contentLengthLong > Icons.MAX_BYTES) throw IOException("The icon is too large.")
            c.inputStream.use { input -> target.outputStream().use { input.copyTo(it) } }
        } finally {
            c.disconnect()
        }
    }

    private fun open(method: String, path: String): HttpURLConnection =
        (URL(server + path).openConnection() as HttpURLConnection).apply {
            requestMethod = method
            connectTimeout = 15_000
            readTimeout = 30_000
            instanceFollowRedirects = false
            token?.let { setRequestProperty("Authorization", "Bearer $it") }
        }

    private fun call(method: String, path: String, body: JSONObject? = null): JSONObject {
        val c = open(method, path)
        try {
            if (body != null) {
                c.doOutput = true
                c.setRequestProperty("Content-Type", "application/json")
                c.outputStream.use { it.write(body.toString().toByteArray()) }
            }
            check(c)
            val text = c.inputStream.bufferedReader().readText()
            return if (text.isBlank()) JSONObject() else JSONObject(text)
        } finally {
            c.disconnect()
        }
    }

    private fun check(c: HttpURLConnection) {
        val code = c.responseCode
        if (code in 200..299) return
        val text = c.errorStream?.bufferedReader()?.readText().orEmpty()
        val detail = runCatching { JSONObject(text).getString("detail") }.getOrDefault("The server answered $code")
        throw ApiException(code, detail)
    }
}

fun ByteArray.toHex(): String = joinToString("") { "%02x".format(it) }
