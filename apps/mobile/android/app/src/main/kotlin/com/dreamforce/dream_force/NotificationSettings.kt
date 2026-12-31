package com.dreamforce.dream_force

import android.content.Context
import androidx.core.app.NotificationCompat

/** The account's notification choices, kept on the phone for closed-app alarms. */
data class NotificationSettings(
    val phaseAlerts: Boolean,
    val sound: Boolean,
    val vibration: Boolean,
) {
    /** Android fixes a channel's sound and vibration when it is created, so each combination has its own. */
    val channelSuffix: String
        get() = (if (sound) "" else "_nosound") + (if (vibration) "" else "_novibration")

    /** Used before Android 8, which has no channels. */
    val defaults: Int
        get() = (if (sound) NotificationCompat.DEFAULT_SOUND else 0) or
            (if (vibration) NotificationCompat.DEFAULT_VIBRATE else 0)

    fun save(context: Context) {
        prefs(context).edit()
            .putBoolean("phaseAlerts", phaseAlerts)
            .putBoolean("sound", sound)
            .putBoolean("vibration", vibration)
            .apply()
    }

    companion object {
        val ALL_SUFFIXES = listOf("", "_nosound", "_novibration", "_nosound_novibration")

        fun load(context: Context): NotificationSettings {
            val prefs = prefs(context)
            return NotificationSettings(
                phaseAlerts = prefs.getBoolean("phaseAlerts", true),
                sound = prefs.getBoolean("sound", true),
                vibration = prefs.getBoolean("vibration", true),
            )
        }

        private fun prefs(context: Context) = context.applicationContext
            .getSharedPreferences("dream_force_notification_settings", Context.MODE_PRIVATE)
    }
}
