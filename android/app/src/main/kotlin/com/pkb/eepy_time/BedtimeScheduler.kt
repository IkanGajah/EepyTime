package com.pkb.eepy_time

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import java.util.Calendar

object BedtimeScheduler {
    const val ACTION_BEDTIME_ALARM = "com.pkb.eepy_time.ACTION_BEDTIME_ALARM"

    private const val PREFS_NAME = "eepy_time_bedtime_prefs"
    private const val KEY_ENABLED = "bedtime_enabled"
    private const val KEY_HOUR = "bedtime_hour"
    private const val KEY_MINUTE = "bedtime_minute"
    private const val KEY_DAYS_MASK = "bedtime_days_mask"
    private const val ALARM_REQUEST_CODE = 4001
    private const val ALL_DAYS_MASK = 0b1111111

    data class Schedule(val enabled: Boolean, val hour: Int, val minute: Int, val daysMask: Int)

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    fun getSchedule(context: Context): Schedule {
        val p = prefs(context)
        return Schedule(
            enabled = p.getBoolean(KEY_ENABLED, false),
            hour = p.getInt(KEY_HOUR, 22).coerceIn(0, 23),
            minute = p.getInt(KEY_MINUTE, 0).coerceIn(0, 59),
            daysMask = p.getInt(KEY_DAYS_MASK, ALL_DAYS_MASK) and ALL_DAYS_MASK
        )
    }

    // days: 1 = Senin ... 7 = Minggu
    fun save(context: Context, enabled: Boolean, hour: Int, minute: Int, days: List<Int>) {
        var mask = 0
        for (d in days) if (d in 1..7) mask = mask or (1 shl (d - 1))
        if (mask == 0) mask = ALL_DAYS_MASK

        prefs(context).edit()
            .putBoolean(KEY_ENABLED, enabled)
            .putInt(KEY_HOUR, hour.coerceIn(0, 23))
            .putInt(KEY_MINUTE, minute.coerceIn(0, 59))
            .putInt(KEY_DAYS_MASK, mask)
            .apply()

        scheduleNext(context)
    }

    fun scheduleNext(context: Context) {
        val appCtx = context.applicationContext
        val alarmManager = appCtx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val pi = buildPendingIntent(appCtx)
        val schedule = getSchedule(appCtx)

        if (!schedule.enabled) {
            alarmManager.cancel(pi)
            return
        }
        val triggerAtMs = nextTriggerMs(schedule, System.currentTimeMillis())
        if (triggerAtMs == null) {
            alarmManager.cancel(pi)
            return
        }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && !alarmManager.canScheduleExactAlarms()) {
                alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
            } else {
                alarmManager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
            }
        } catch (_: SecurityException) {
            alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
        }
    }

    fun nextTriggerMs(schedule: Schedule, nowMs: Long): Long? {
        if (schedule.daysMask == 0) return null
        for (offset in 0..7) {
            val cal = Calendar.getInstance().apply {
                timeInMillis = nowMs
                add(Calendar.DAY_OF_YEAR, offset)
                set(Calendar.HOUR_OF_DAY, schedule.hour)
                set(Calendar.MINUTE, schedule.minute)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }
            val dartDay = toDartWeekday(cal.get(Calendar.DAY_OF_WEEK))
            val dayEnabled = (schedule.daysMask shr (dartDay - 1)) and 1 == 1
            if (dayEnabled && cal.timeInMillis > nowMs) return cal.timeInMillis
        }
        return null
    }

    fun toMap(context: Context): Map<String, Any> {
        val s = getSchedule(context)
        val days = (1..7).filter { (s.daysMask shr (it - 1)) and 1 == 1 }
        val next = if (s.enabled) nextTriggerMs(s, System.currentTimeMillis()) ?: 0L else 0L
        return mapOf(
            "enabled" to s.enabled,
            "hour" to s.hour,
            "minute" to s.minute,
            "days" to days,
            "nextTriggerMs" to next
        )
    }

    private fun toDartWeekday(calendarDay: Int): Int =
        if (calendarDay == Calendar.SUNDAY) 7 else calendarDay - 1

    private fun buildPendingIntent(context: Context): PendingIntent {
        val intent = Intent(context, BedtimeAlarmReceiver::class.java).apply {
            action = ACTION_BEDTIME_ALARM
            setPackage(context.packageName)
        }
        return PendingIntent.getBroadcast(
            context, ALARM_REQUEST_CODE, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }
}

class BedtimeAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        if (intent?.action != BedtimeScheduler.ACTION_BEDTIME_ALARM) return
        BedtimeScheduler.scheduleNext(context) // pasang alarm berikutnya dulu
        if (!BedtimeScheduler.getSchedule(context).enabled) return
        NativeTimerManager.startScheduledSleep(context)
    }
}

class BedtimeRescheduleReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        when (intent?.action) {
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED -> BedtimeScheduler.scheduleNext(context)
        }
    }
}