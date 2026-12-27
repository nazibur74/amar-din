package com.nazibur.amardin

import android.annotation.TargetApi
import android.content.Context
import android.content.pm.PackageManager
import android.health.connect.AggregateRecordsRequest
import android.health.connect.AggregateRecordsResponse
import android.health.connect.HealthConnectException
import android.health.connect.HealthConnectManager
import android.health.connect.TimeInstantRangeFilter
import android.health.connect.datatypes.StepsRecord
import android.os.Build
import android.os.OutcomeReceiver

import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/** Reads daily steps from Health Connect, which is part of Android 14 and up. */
object HealthConnect {
    const val PERMISSION = "android.permission.health.READ_STEPS"

    fun status(c: Context): String = when {
        Build.VERSION.SDK_INT < 34 -> "unsupported"
        c.checkSelfPermission(PERMISSION) == PackageManager.PERMISSION_GRANTED -> "ok"
        else -> "denied"
    }

    /** Day to steps for the last 7 days. Health Connect removes overlaps. */
    fun steps(c: Context): Map<String, Int> =
        if (Build.VERSION.SDK_INT >= 34 && status(c) == "ok") read(c) else emptyMap()

    @TargetApi(34)
    private fun read(c: Context): Map<String, Int> {
        val manager = c.getSystemService(HealthConnectManager::class.java) ?: return emptyMap()
        val zone = ZoneId.systemDefault()
        val out = ConcurrentHashMap<String, Int>()
        val left = CountDownLatch(7)
        for (back in 0L..6L) {
            val day = LocalDate.now().minusDays(back)
            val end = minOf(day.plusDays(1).atStartOfDay(zone).toInstant(), Instant.now())
            val range = TimeInstantRangeFilter.Builder()
                .setStartTime(day.atStartOfDay(zone).toInstant())
                .setEndTime(end)
                .build()
            val request = AggregateRecordsRequest.Builder<Long>(range)
                .addAggregationType(StepsRecord.STEPS_COUNT_TOTAL)
                .build()
            manager.aggregate(
                request, { it.run() },
                object : OutcomeReceiver<AggregateRecordsResponse<Long>, HealthConnectException> {
                    override fun onResult(result: AggregateRecordsResponse<Long>) {
                        result.get(StepsRecord.STEPS_COUNT_TOTAL)?.let { out[day.toString()] = it.toInt() }
                        left.countDown()
                    }

                    override fun onError(error: HealthConnectException) = left.countDown()
                }
            )
        }
        left.await(10, TimeUnit.SECONDS)
        return HashMap(out)
    }
}
