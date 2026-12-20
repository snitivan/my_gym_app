package com.snitivan.my_gym_app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat

/// Foreground-сервис на время отдыха между подходами: держит процесс живым
/// (видимое служебное уведомление) и постит ОБЫЧное уведомление «Отдых окончен»
/// точно в срок через Handler — без AlarmManager/будильников, которые vivo
/// глушит. Служебное уведомление обязательно для foreground-сервиса Android.
class RestTimerService : Service() {
    companion object {
        const val EXTRA_END = "endMillis"
        const val ONGOING_ID = 1003
        const val END_ID = 1001
        const val CHANNEL_SERVICE = "rest_service"
        const val CHANNEL_END = "rest_timer"
    }

    private val handler = Handler(Looper.getMainLooper())
    private var endMillis = 0L
    private var wakeLock: PowerManager.WakeLock? = null

    private val tick = object : Runnable {
        override fun run() {
            val remaining = endMillis - System.currentTimeMillis()
            if (remaining <= 0) {
                postEnd()
            } else {
                NotificationManagerCompat.from(this@RestTimerService)
                    .notify(ONGOING_ID, ongoing(remaining))
                handler.postDelayed(this, 1000)
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        endMillis = intent?.getLongExtra(EXTRA_END, 0L) ?: 0L
        val remaining = endMillis - System.currentTimeMillis()
        if (intent == null || remaining <= 0) {
            stopSelf()
            return START_NOT_STICKY
        }
        createChannels()
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        wakeLock?.let { if (it.isHeld) it.release() }
        wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "mygym:rest")
            .apply {
                setReferenceCounted(false)
                acquire(remaining + 10_000)
            }
        startForeground(ONGOING_ID, ongoing(remaining))
        handler.removeCallbacks(tick)
        handler.postDelayed(tick, 1000)
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        handler.removeCallbacks(tick)
        wakeLock?.let { if (it.isHeld) it.release() }
        wakeLock = null
        super.onDestroy()
    }

    private fun createChannels() {
        if (Build.VERSION.SDK_INT < 26) return
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.createNotificationChannel(
            NotificationChannel(
                CHANNEL_SERVICE,
                "Таймер отдыха (служебное)",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Постоянное уведомление, пока идёт отдых"
                setShowBadge(false)
            }
        )
        nm.createNotificationChannel(
            NotificationChannel(
                CHANNEL_END,
                "Таймер отдыха",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Уведомление об окончании отдыха между подходами"
            }
        )
    }

    private fun contentIntent(): PendingIntent = PendingIntent.getActivity(
        this,
        0,
        Intent(this, MainActivity::class.java),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
    )

    private fun ongoing(remainingMs: Long): Notification {
        val total = (remainingMs / 1000).toInt()
        val text = "Окончание через ${total / 60}:%02d".format(total % 60)
        return NotificationCompat.Builder(this, CHANNEL_SERVICE)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("Отдых идёт")
            .setContentText(text)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setContentIntent(contentIntent())
            .build()
    }

    private fun postEnd() {
        val notification = NotificationCompat.Builder(this, CHANNEL_END)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("Отдых окончен")
            .setContentText("Пора выполнять следующий подход")
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setAutoCancel(true)
            .setContentIntent(contentIntent())
            .build()
        try {
            NotificationManagerCompat.from(this).notify(END_ID, notification)
        } catch (_: SecurityException) {
            // нет разрешения на уведомления — постить нечего
        }
        if (Build.VERSION.SDK_INT >= 24) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        stopSelf()
    }
}
