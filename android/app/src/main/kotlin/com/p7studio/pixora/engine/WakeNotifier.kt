package com.p7studio.pixora.engine

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat
import com.p7studio.pixora.MainActivity
import com.p7studio.pixora.R

/**
 * The "your partner is calling" notification.
 *
 * It lives in its own object because two very different places need it: the
 * foreground service (which answers a request while it runs) and the
 * keep-alive alarm (which answers one after the whole app process was
 * killed). A notification does not need a foreground service, so the partner's
 * phone buzzes even when Android refused to start the engine.
 */
object WakeNotifier {

    const val CHANNEL_ID = "pixora_wake"
    const val NOTIFICATION_ID = 4042

    fun post(context: Context, message: String) {
        val appContext = context.applicationContext
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                appContext.getString(R.string.wake_notification_channel_name),
                NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                description = appContext.getString(R.string.wake_notification_channel_desc)
                enableVibration(true)
                setShowBadge(true)
            }
            runCatching {
                appContext.getSystemService(NotificationManager::class.java)
                    ?.createNotificationChannel(channel)
            }
        }

        val openIntent = Intent(appContext, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pendingIntent = PendingIntent.getActivity(
            appContext,
            1,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val text = message.ifBlank { appContext.getString(R.string.wake_notification_text) }
        val notification = NotificationCompat.Builder(appContext, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(appContext.getString(R.string.wake_notification_title))
            .setContentText(text)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_MESSAGE)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setAutoCancel(true)
            .setContentIntent(pendingIntent)
            .build()
        runCatching {
            appContext.getSystemService(NotificationManager::class.java)?.notify(NOTIFICATION_ID, notification)
        }
    }
}
