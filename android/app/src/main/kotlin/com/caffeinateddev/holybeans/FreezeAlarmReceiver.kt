package com.caffeinateddev.holybeans

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import androidx.core.app.NotificationCompat
import org.json.JSONObject
import java.time.LocalDateTime
import java.time.ZoneId

/** The single pending alarm wakes the app even if Flutter is no longer running. */
class FreezeAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val alarms = FreezeAlarms(context)
        if (intent.action == MUTE_FREEZE) {
            intent.dataString?.let(alarms::mute)
        } else {
            alarms.deliver()
        }
    }
}

private const val MUTE_FREEZE = "holybeans.MUTE_FREEZE"
private const val OPEN_FREEZE = "holybeans.OPEN_FREEZE:"

// A distinct action gives each bag a unique PendingIntent without passing
// the payload to Flutter as an initial deep-link route.
internal fun Intent.freezeTarget(): String? =
    action?.takeIf { it.startsWith(OPEN_FREEZE) }?.removePrefix(OPEN_FREEZE)

private const val CHANNEL = "freeze_reminders"
private const val FLAGS = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT

/** All access is on the application main thread. Retain the actual next slot
 * across resumes, reboots and edits to labels, including a late Android alarm.
 * A missing next slot records a completed one-off or a muted reminder. */
internal class FreezeAlarms(private val context: Context) {
    private val prefs = context.getSharedPreferences(CHANNEL, Context.MODE_PRIVATE)
    private val notifications = context.getSystemService(NotificationManager::class.java)
    private val entries = JSONObject(prefs.getString("entries", "{}") ?: "{}")
    val hours get() = prefs.getInt("hours", 24)

    fun setHours(value: Int) {
        require(value in FreezeSchedule.intervals)
        if (value == hours) return
        val now = LocalDateTime.now()
        for (key in entries.keys()) {
            val item = entries.getJSONObject(key)
            if (!item.optBoolean("muted")) advance(item, now, value)
        }
        save(value)
    }

    fun reconcile(wanted: List<Map<String, String>>): List<String> {
        val now = LocalDateTime.now()
        val keys = wanted.map { it.getValue("payload") }.toSet()
        for (key in entries.keys().asSequence().toList()) {
            if (key !in keys) {
                entries.remove(key)
                notifications.cancel(key, 0)
            }
        }
        val muted = mutableListOf<String>()
        for (notice in wanted) {
            val key = notice.getValue("payload")
            val item = entries.optJSONObject(key) ?: JSONObject().also {
                it.put("first", notice.getValue("first"))
                advance(it, now, hours)
                entries.put(key, it)
            }
            if (item.optBoolean("muted")) muted.add(key)
            for (field in listOf("title", "body", "stop")) item.put(field, notice.getValue(field))
        }
        save()
        return muted
    }

    fun mute(key: String) {
        val item = entries.optJSONObject(key) ?: return
        item.put("muted", true)
        item.remove("next")
        notifications.cancel(key, 0)
        save()
    }

    fun pending() = entries.keys().asSequence().filter { entries.getJSONObject(it).has("next") }.toList()

    private fun advance(item: JSONObject, now: LocalDateTime, interval: Int) {
        val next = FreezeSchedule.next(LocalDateTime.parse(item.getString("first")), interval, now)
        if (next == null) item.remove("next") else item.put("next", next.toString())
    }

    fun deliver() {
        val now = LocalDateTime.now()
        val daytime = FreezeSchedule.daytime(now)
        for (key in pending()) {
            val item = entries.getJSONObject(key)
            if (LocalDateTime.parse(item.getString("next")) > now) continue
            if (daytime > now) {
                item.put("next", daytime.toString())
            } else {
                show(key, item)
                advance(item, now, hours)
            }
        }
        save()
    }

    private fun save(interval: Int = hours) {
        prefs.edit().putString("entries", entries.toString()).putInt("hours", interval).apply()
        val alarms = context.getSystemService(AlarmManager::class.java)
        val alarm = PendingIntent.getBroadcast(
            context, 0, Intent(context, FreezeAlarmReceiver::class.java), FLAGS,
        )
        val next = pending().minOfOrNull { LocalDateTime.parse(entries.getJSONObject(it).getString("next")) }
        if (next == null) {
            alarms.cancel(alarm)
        } else {
            alarms.setAndAllowWhileIdle(
                AlarmManager.RTC_WAKEUP, next.atZone(ZoneId.systemDefault()).toInstant().toEpochMilli(), alarm,
            )
        }
    }

    private fun show(key: String, item: JSONObject) {
        if (!notifications.areNotificationsEnabled()) return
        if (Build.VERSION.SDK_INT >= 26) {
            notifications.createNotificationChannel(
                NotificationChannel(CHANNEL, item.getString("title"), NotificationManager.IMPORTANCE_DEFAULT),
            )
        }
        val uri = Uri.parse(key)
        val open = PendingIntent.getActivity(
            context, 0, Intent(context, MainActivity::class.java).setAction(OPEN_FREEZE + key), FLAGS,
        )
        val mute = PendingIntent.getBroadcast(
            context, 0, Intent(context, FreezeAlarmReceiver::class.java).setAction(MUTE_FREEZE).setData(uri), FLAGS,
        )
        val body = item.getString("body")
        val notification = NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_holybeans)
            .setContentTitle(item.getString("title"))
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setContentIntent(open)
            .setAutoCancel(true)
            .addAction(0, item.getString("stop"), mute)
            .build()
        try {
            notifications.notify(key, 0, notification)
        } catch (_: SecurityException) {
            // Notification permission may have been revoked since scheduling.
        }
    }
}
