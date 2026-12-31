package com.dreamforce.dream_force

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject

/** Uses an exact alarm when Android allows it, otherwise an approximate one. */
object ReminderAlarms {
    fun canExact(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < 31) return true
        return context.getSystemService(AlarmManager::class.java).canScheduleExactAlarms()
    }

    fun set(context: Context, atMillis: Long, intent: PendingIntent) {
        val alarm = context.getSystemService(AlarmManager::class.java)
        try {
            if (canExact(context)) {
                alarm.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, atMillis, intent)
                return
            }
        } catch (_: SecurityException) {
            // Access can be withdrawn between the check and the call.
        }
        alarm.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, atMillis, intent)
    }

    fun cancel(context: Context, intent: PendingIntent) {
        context.getSystemService(AlarmManager::class.java).cancel(intent)
    }
}

/**
 * Alarms for the ends of the remaining focus and rest blocks. They fire when the
 * app is closed. [post] is shared with the in-app timer, so whichever reaches a
 * boundary first shows it and the other does nothing.
 */
object SessionAlerts {
    private const val PREFS = "dream_force_session_alerts"
    private const val KEY_ITEMS = "items"
    private const val KEY_POSTED = "posted"
    private const val POSTED_LIMIT = 20
    const val ACTION_ALERT = "com.dreamforce.SESSION_ALERT"

    data class Boundary(val key: String, val title: String, val body: String, val atMillis: Long)

    fun schedule(context: Context, boundaries: List<Boundary>) {
        val app = context.applicationContext
        for (previous in stored(app)) ReminderAlarms.cancel(app, pending(app, previous))
        val now = System.currentTimeMillis()
        val items = JSONArray()
        for (boundary in boundaries) {
            if (boundary.atMillis <= now) continue
            ReminderAlarms.set(app, boundary.atMillis, pending(app, boundary))
            items.put(
                JSONObject()
                    .put("key", boundary.key)
                    .put("title", boundary.title)
                    .put("body", boundary.body)
                    .put("atMillis", boundary.atMillis),
            )
        }
        prefs(app).edit().putString(KEY_ITEMS, items.toString()).apply()
    }

    fun restore(context: Context) = schedule(context, stored(context.applicationContext))

    @Synchronized
    fun post(context: Context, key: String, title: String, body: String) {
        val prefs = prefs(context.applicationContext)
        val posted = (prefs.getString(KEY_POSTED, "") ?: "").split('\n').filter { it.isNotEmpty() }
        if (key in posted) return
        prefs.edit()
            .putString(KEY_POSTED, (posted + key).takeLast(POSTED_LIMIT).joinToString("\n"))
            .apply()
        if (NotificationSettings.load(context).phaseAlerts) {
            SessionNotifications.alert(context, title, body)
        }
    }

    private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    private fun stored(context: Context): List<Boundary> {
        val array = JSONArray(prefs(context).getString(KEY_ITEMS, null) ?: return emptyList())
        return (0 until array.length()).map { index ->
            val item = array.getJSONObject(index)
            Boundary(
                key = item.getString("key"),
                title = item.getString("title"),
                body = item.getString("body"),
                atMillis = item.getLong("atMillis"),
            )
        }
    }

    private fun pending(context: Context, boundary: Boundary): PendingIntent {
        val intent = Intent(context, PlanReminderReceiver::class.java).apply {
            action = ACTION_ALERT
            data = Uri.parse("dreamforce://session-alert/${Uri.encode(boundary.key)}")
            putExtra("key", boundary.key)
            putExtra("title", boundary.title)
            putExtra("body", boundary.body)
        }
        return PendingIntent.getBroadcast(
            context,
            boundary.key.hashCode() and 0x7fffffff,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }
}
