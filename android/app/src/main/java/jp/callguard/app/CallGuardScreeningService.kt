package jp.callguard.app

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.os.Build
import android.telecom.Call
import android.telecom.CallScreeningService
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger

/**
 * Looks up only public, administrator-approved reports.
 * Incoming calls are always allowed; lookup results only produce a user-visible alert.
 */
class CallGuardScreeningService : CallScreeningService() {
    private val executor = Executors.newFixedThreadPool(2)
    private val notificationIds = AtomicInteger(1000)

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
    }

    override fun onScreenCall(callDetails: Call.Details) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return
        if (callDetails.callDirection != Call.Details.DIRECTION_INCOMING) return

        // Respond immediately; network lookup must never delay or reject a call.
        val response = CallResponse.Builder()
            .setDisallowCall(false)
            .setRejectCall(false)
            .setSkipCallLog(false)
            .setSkipNotification(false)
            .build()
        respondToCall(callDetails, response)

        // Do not transmit a caller number when the user has disabled the only alert channel.
        if (!notificationsAvailable()) return

        val number = callDetails.handle?.schemeSpecificPart ?: return
        executor.execute {
            val match = SupabasePublicLookup.find(number) ?: return@execute
            showMatchNotification(number, match)
        }
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(NotificationManager::class.java)
            manager.createNotificationChannel(NotificationChannel(
                CHANNEL_ID, "着信時の注意情報", NotificationManager.IMPORTANCE_DEFAULT
            ).apply {
                description = "承認済みの迷惑電話情報が見つかった場合に通知します。"
            })
        }
    }

    private fun notificationsAvailable(): Boolean {
        if (!NotificationManagerCompat.from(this).areNotificationsEnabled()) return false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = getSystemService(NotificationManager::class.java).getNotificationChannel(CHANNEL_ID)
            if (channel == null || channel.importance == NotificationManager.IMPORTANCE_NONE) return false
        }
        return Build.VERSION.SDK_INT < 33 ||
            checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) == android.content.pm.PackageManager.PERMISSION_GRANTED
    }

    private fun showMatchNotification(number: String, match: CallerMatch) {
        val manager = getSystemService(NotificationManager::class.java)
        if (!notificationsAvailable()) return

        val notificationId = notificationIds.incrementAndGet()
        val suffix = number.filter { it.isDigit() }.takeLast(4)
        val detail = listOf(match.company, match.category)
            .filter { it.isNotBlank() }
            .joinToString("・")
            .ifBlank { "承認済みの注意情報があります" }

        val detailIntent = Intent(this, IncomingCallInfoActivity::class.java).apply {
            putExtra(IncomingCallInfoActivity.EXTRA_SUFFIX, suffix)
            putExtra(IncomingCallInfoActivity.EXTRA_CATEGORY, match.category)
            putExtra(IncomingCallInfoActivity.EXTRA_COMPANY, match.company)
            putExtra(IncomingCallInfoActivity.EXTRA_DESCRIPTION, match.description)
        }
        val contentIntent = PendingIntent.getActivity(
            this,
            notificationId,
            detailIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val notification = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle("Call Guard：注意情報あり")
            .setContentText("末尾$suffix：$detail")
            .setStyle(NotificationCompat.BigTextStyle().bigText(
                "$detail\n${match.description.take(180)}\n通話は自動拒否していません。"
            ))
            .setContentIntent(contentIntent)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setPublicVersion(NotificationCompat.Builder(this, CHANNEL_ID)
                .setSmallIcon(android.R.drawable.ic_dialog_info)
                .setContentTitle("Call Guard：着信に関する注意情報")
                .setContentText("詳細はロック解除後に確認できます。")
                .build())
            .setAutoCancel(true)
            .build()
        manager.notify(notificationId, notification)
    }

    override fun onDestroy() {
        executor.shutdownNow()
        super.onDestroy()
    }

    companion object { private const val CHANNEL_ID = "call_guard_caller_alerts" }
}
