package com.example.biconcept

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat

object CallerIdNotifier {
    private const val CHANNEL_ID = "biconcept_caller_id"
    private const val NOTIFICATION_ID = 22012701

    fun show(context: Context, hit: CallerIdHit) {
        ensureChannel(context)
        val body = if (hit.project.isEmpty()) "Incoming call from your client" else hit.project
        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(hit.name)
            .setContentText(body)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_CALL)
            .setAutoCancel(true)
            .setTimeoutAfter(45_000)
            .build()
        try {
            NotificationManagerCompat.from(context).notify(NOTIFICATION_ID, notification)
        } catch (_: SecurityException) {
        }
    }

    fun cancel(context: Context) {
        NotificationManagerCompat.from(context).cancel(NOTIFICATION_ID)
    }

    private fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "Client caller ID",
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "Shows the client name only when a saved client is calling"
        }
        manager.createNotificationChannel(channel)
    }
}
