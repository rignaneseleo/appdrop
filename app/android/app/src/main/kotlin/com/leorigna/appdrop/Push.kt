package com.leorigna.appdrop

import android.app.Application
import android.content.Context
import com.google.firebase.FirebaseApp
import com.google.firebase.FirebaseOptions
import com.google.firebase.messaging.FirebaseMessaging
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage

class App : Application() {
    override fun onCreate() {
        super.onCreate()
        Notifications.createChannels(this)
        Push.start(this)
        if (Store(this).paired) SyncWorker.schedule(this)
    }
}

object Push {
    /** Firebase settings come from the paired server or the relay, so the same APK works with any server. */
    @Synchronized
    fun start(context: Context) {
        val store = Store(context)
        val f = store.firebase ?: return
        val running = FirebaseApp.getApps(context).firstOrNull()
        val changed = running != null && running.options.applicationId != f.getString("app_id")
        if (changed) running!!.delete()
        if (running == null || changed) {
            FirebaseApp.initializeApp(
                context,
                FirebaseOptions.Builder()
                    .setProjectId(f.getString("project_id"))
                    .setGcmSenderId(f.getString("sender_id"))
                    .setApplicationId(f.getString("app_id"))
                    .setApiKey(f.getString("api_key"))
                    .build(),
            )
        }
        FirebaseMessaging.getInstance().token.addOnSuccessListener { save(context, it) }
    }

    fun save(context: Context, token: String) {
        val store = Store(context)
        if (store.fcmToken == token) return
        store.fcmToken = token
        if (store.paired) SyncWorker.enqueue(context)
    }
}

class PushService : FirebaseMessagingService() {
    override fun onNewToken(token: String) = Push.save(this, token)

    override fun onMessageReceived(message: RemoteMessage) =
        if (Store(this).paired) SyncWorker.enqueue(this) else ConnectWorker.enqueue(this)
}
