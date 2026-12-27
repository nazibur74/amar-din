package com.nazibur.amardin

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Locale

/**
 * Holds the upcoming notifications made by reminders.dart. One alarm is set
 * for the next one; when it rings, the following is set.
 *
 * An event has "t" (an exact moment, for prayers) or "l" (a clock time such as
 * 2027-01-10T07:00, which follows the phone when its timezone changes).
 */
object Reminders {
    private const val CHANNEL = "reminders"
    private const val LATE_LIMIT = 30 * 60 * 1000L

    private fun store(c: Context): SharedPreferences =
        c.getSharedPreferences("reminders", Context.MODE_PRIVATE)

    fun isPrivate(c: Context): Boolean = store(c).getBoolean("private", false)

    fun setPrivate(c: Context, on: Boolean) {
        store(c).edit().putBoolean("private", on).apply()
    }

    private fun events(c: Context): List<Pair<Long, JSONObject>> {
        val list = JSONArray(store(c).getString("events", "[]"))
        val clock = SimpleDateFormat("yyyy-MM-dd'T'HH:mm", Locale.US)
        return (0 until list.length()).map {
            val e = list.getJSONObject(it)
            val t = if (e.has("l")) clock.parse(e.getString("l"))!!.time else e.getLong("t")
            t to e
        }.sortedBy { it.first }
    }

    @Synchronized
    fun replace(c: Context, json: String) {
        showDue(c)
        store(c).edit().putString("events", json).commit()
        scheduleNext(c)
    }

    /** Sends a test through the same path as every real reminder. */
    @Synchronized
    fun test(c: Context) {
        val list = JSONArray(store(c).getString("events", "[]"))
        list.put(
            JSONObject().put("t", System.currentTimeMillis() + 10_000).put("id", 99)
                .put("title", Vault.say(c, "Amar Din test reminder", "Amar Din পরীক্ষামূলক রিমাইন্ডার"))
                .put("body", Vault.say(c, "Reminders work on this phone.", "এই ফোনে রিমাইন্ডার কাজ করছে।"))
        )
        store(c).edit().putString("events", list.toString()).commit()
        scheduleNext(c)
    }

    @Synchronized
    fun showDue(c: Context) {
        // Alarms may ring a moment early, so look one second ahead.
        val until = System.currentTimeMillis() + 1000
        val from = maxOf(store(c).getLong("shown", 0), until - LATE_LIMIT)
        for ((t, e) in events(c)) {
            if (t > from && t <= until) {
                show(c, e.getInt("id"), e.getString("title"), e.getString("body"), isPrivate(c))
            }
        }
        store(c).edit().putLong("shown", until).commit()
    }

    private fun next(c: Context): Pair<Long, JSONObject>? {
        val now = System.currentTimeMillis()
        // If the clock was moved back, an old "shown" must not block reminders.
        val shown = store(c).getLong("shown", 0).let { if (it > now + 60_000) 0L else it }
        return events(c).firstOrNull { it.first > now && it.first > shown }
    }

    @Synchronized
    fun scheduleNext(c: Context) {
        val alarms = c.getSystemService(AlarmManager::class.java)
        val ring = PendingIntent.getBroadcast(
            c, 0, Intent(c, ReminderReceiver::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val next = next(c)
        if (next == null) {
            alarms.cancel(ring)
        } else if (exact(c)) {
            alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next.first, ring)
        } else {
            alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next.first, ring)
        }
    }

    fun exact(c: Context): Boolean = Build.VERSION.SDK_INT < 31 ||
        c.getSystemService(AlarmManager::class.java).canScheduleExactAlarms()

    /** For the diagnostics page: the next few reminders and how many wait. */
    fun upcoming(c: Context): Map<String, Any> {
        val now = System.currentTimeMillis()
        val left = events(c).filter { it.first > now }
        return mapOf(
            "count" to left.size,
            "next" to left.take(8).map {
                mapOf("t" to it.first, "title" to it.second.getString("title"))
            }
        )
    }

    fun show(c: Context, id: Int, title: String, body: String, hide: Boolean) {
        val manager = c.getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL, Vault.say(c, "Reminders", "রিমাইন্ডার"), NotificationManager.IMPORTANCE_HIGH)
        )
        val open = PendingIntent.getActivity(
            c, 1, Intent(c, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE
        )
        val text = if (hide) Vault.say(c, "Open the app to see it.", "দেখতে অ্যাপ খুলুন।") else body
        manager.notify(
            id,
            Notification.Builder(c, CHANNEL)
                .setSmallIcon(R.drawable.ic_notify)
                .setContentTitle(if (hide) Vault.say(c, "Amar Din reminder", "Amar Din রিমাইন্ডার") else title)
                .setContentText(text)
                .setStyle(Notification.BigTextStyle().bigText(text))
                .setContentIntent(open)
                .setAutoCancel(true)
                .build()
        )
    }
}

class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        Reminders.showDue(context)
        Reminders.scheduleNext(context)
    }
}

/** After a restart, an update or a clock change, set everything up again. */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        Reminders.showDue(context)
        Reminders.scheduleNext(context)
        Backup.schedule(context)
        StepService.start(context)
    }
}
