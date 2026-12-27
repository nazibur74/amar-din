package com.nazibur.amardin

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Build
import android.os.IBinder
import android.os.SystemClock
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/** Counts steps all day, with the app open or closed. */
class StepService : Service(), SensorEventListener {
    private lateinit var prefs: SharedPreferences
    private var firstEvent = true
    private var listening = false
    private var shownSteps = -1

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        prefs = store(this)
        try {
            val note = notification(today())
            if (Build.VERSION.SDK_INT >= 34) {
                startForeground(NOTE_ID, note, ServiceInfo.FOREGROUND_SERVICE_TYPE_HEALTH)
            } else {
                startForeground(NOTE_ID, note)
            }
        } catch (e: Exception) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (!listening) {
            val manager = getSystemService(SensorManager::class.java)
            val sensor = manager.getDefaultSensor(Sensor.TYPE_STEP_COUNTER)
            if (sensor == null) {
                stopSelf()
                return START_NOT_STICKY
            }
            listening = manager.registerListener(this, sensor, SensorManager.SENSOR_DELAY_NORMAL)
        }
        return START_STICKY
    }

    override fun onDestroy() {
        getSystemService(SensorManager::class.java).unregisterListener(this)
        super.onDestroy()
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}

    /** The sensor reports all steps since the phone was switched on. */
    override fun onSensorChanged(event: SensorEvent) {
        val total = event.values[0].toLong()
        val last = prefs.getLong("last", -1)
        val today = day(System.currentTimeMillis())
        val sameDay = prefs.getString("lastDay", "") == today
        val bootedToday =
            day(System.currentTimeMillis() - SystemClock.elapsedRealtime()) == today

        val added = when {
            last < 0 -> 0L // very first reading
            total < last -> if (bootedToday) total else 0L // phone was restarted
            // The service was off overnight, so we cannot tell which day
            // these steps belong to. Do not add them to today.
            firstEvent && !sameDay -> 0L
            else -> total - last
        }
        firstEvent = false

        val counts = JSONObject(prefs.getString("days", "{}")!!)
        val steps = counts.optInt(today, 0) + added.toInt()
        counts.put(today, steps)
        prefs.edit()
            .putLong("last", total)
            .putLong("lastAt", System.currentTimeMillis())
            .putString("lastDay", today)
            .putString("days", counts.toString())
            .apply()

        if (shownSteps < 0 || steps < shownSteps || steps - shownSteps >= 20) {
            shownSteps = steps
            getSystemService(NotificationManager::class.java).notify(NOTE_ID, notification(steps))
        }
    }

    private fun bangla(n: Int): String =
        n.toString().map { if (it in '0'..'9') '\u09E6' + (it - '0') else it }.joinToString("")

    private fun today(): Int =
        JSONObject(prefs.getString("days", "{}")!!).optInt(day(System.currentTimeMillis()), 0)

    private fun notification(steps: Int): Notification {
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            val channel = NotificationChannel(CHANNEL, Vault.say(this, "Step counter", "কদম গণনা"), NotificationManager.IMPORTANCE_LOW)
            channel.setShowBadge(false)
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
            Notification.Builder(this, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE
        )
        return builder
            .setSmallIcon(R.drawable.ic_notify)
            .setContentTitle(
                if (Reminders.isPrivate(this)) Vault.say(this, "Step counter is on", "কদম গণনা চালু আছে")
                else Vault.say(this, "$steps steps today", "আজ ${bangla(steps)} কদম")
            )
            .setContentIntent(open)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .build()
    }

    companion object {
        private const val NOTE_ID = 100
        private const val CHANNEL = "steps"

        private fun store(c: Context): SharedPreferences =
            c.getSharedPreferences("steps", Context.MODE_PRIVATE)

        private fun day(millis: Long): String =
            SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date(millis))

        fun lastAt(c: Context): Long = store(c).getLong("lastAt", 0)

        fun history(c: Context): String = store(c).getString("days", "{}")!!

        fun status(c: Context): String {
            val sensors = c.getSystemService(SensorManager::class.java)
            if (sensors.getDefaultSensor(Sensor.TYPE_STEP_COUNTER) == null) return "nosensor"
            val allowed = Build.VERSION.SDK_INT < 29 ||
                c.checkSelfPermission(Manifest.permission.ACTIVITY_RECOGNITION) ==
                PackageManager.PERMISSION_GRANTED
            return if (allowed) "ok" else "denied"
        }

        fun start(c: Context) {
            if (status(c) != "ok") return
            val intent = Intent(c, StepService::class.java)
            try {
                if (Build.VERSION.SDK_INT >= 26) c.startForegroundService(intent)
                else c.startService(intent)
            } catch (e: Exception) {
                // The phone refused a background start; opening the app retries.
            }
        }
    }
}
