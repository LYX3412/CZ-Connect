package com.adnogpu.newclass.reminders

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.ZoneId
import java.util.Locale
import org.json.JSONArray
import org.json.JSONObject

/** Local-only course reminders: no course payload leaves the device. */
object CourseReminderScheduler {
    private const val PREFS = "course_reminders_v1"
    private const val KEY_PAYLOAD = "payload"
    private const val ACTION_REMIND = "com.adnogpu.newclass.ACTION_COURSE_REMIND"
    private const val EXTRA_ID = "course_id"
    private const val EXTRA_START = "occurrence_start"
    const val CHANNEL_ID = "course_reminders"

    private data class Reminder(
        val id: String,
        val name: String,
        val room: String,
        val teacher: String,
        val weekday: Int,
        val startMinute: Int,
        val endMinute: Int,
        val weeks: List<Int>,
    )

    private data class Config(
        val enabled: Boolean,
        val leadMinutes: Int,
        val startDate: LocalDate?,
        val reminders: List<Reminder>,
    )

    data class Occurrence(val notifyAt: Long, val startsAt: Long)

    fun status(context: Context): Map<String, Any> {
        val config = load(context)
        val notificationManager = context.getSystemService(NotificationManager::class.java)
        val alarmManager = context.getSystemService(AlarmManager::class.java)
        val notifications = notificationManager?.areNotificationsEnabled() == true
        val exact = Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
            alarmManager?.canScheduleExactAlarms() == true
        return mapOf(
            "notifications" to notifications,
            "exactAlarm" to exact,
            "scheduled" to if (config?.enabled == true && notifications) config.reminders.size else 0,
        )
    }

    fun sync(context: Context, payload: String): Boolean {
        val parsed = parse(payload) ?: return false
        val manager = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val old = load(context)
        old?.reminders?.forEach { cancel(context, it.id) }
        if (!manager.edit().putString(KEY_PAYLOAD, payload).commit()) return false
        if (parsed.enabled) scheduleAll(context, parsed, System.currentTimeMillis())
        return true
    }

    fun rescheduleAll(context: Context) {
        val config = load(context) ?: return
        if (config.enabled) scheduleAll(context, config, System.currentTimeMillis())
    }

    /** Called once for each fired alarm before it is discarded. */
    fun afterAlarm(context: Context, id: String, firedForStart: Long) {
        val config = load(context) ?: return
        if (!config.enabled) return
        val reminder = config.reminders.firstOrNull { it.id == id } ?: return
        scheduleOne(context, config, reminder, firedForStart)
    }

    fun notify(context: Context, id: String, now: Long, startsAt: Long) {
        if (!notificationsAllowed(context)) return
        val config = load(context) ?: return
        val reminder = config.reminders.firstOrNull { it.id == id } ?: return
        ensureChannel(context)
        val minutesLeft = ((startsAt - now) / 60000).coerceAtLeast(0)
        val parts = listOfNotNull(
            formatMinute(reminder.startMinute) + "–" + formatMinute(reminder.endMinute),
            reminder.room.takeIf { it.isNotBlank() },
            reminder.teacher.takeIf { it.isNotBlank() },
            if (minutesLeft > 0) "${minutesLeft}分钟后开始" else "即将开始",
        )
        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
        val content = launch?.let {
            PendingIntent.getActivity(
                context, id.hashCode(), it,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_popup_reminder)
            .setContentTitle(reminder.name)
            .setContentText(parts.joinToString(" · "))
            .setStyle(NotificationCompat.BigTextStyle().bigText(parts.joinToString(" · ")))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_EVENT)
            .setAutoCancel(true)
            .setContentIntent(content)
            .build()
        try {
            NotificationManagerCompat.from(context).notify(id.hashCode(), notification)
        } catch (_: SecurityException) {
            // Permission can be revoked while the app is in the background.
        }
    }

    private fun scheduleAll(context: Context, config: Config, now: Long) {
        if (!notificationsAllowed(context)) return
        for (reminder in config.reminders) scheduleOne(context, config, reminder, now)
    }

    private fun scheduleOne(
        context: Context,
        config: Config,
        reminder: Reminder,
        after: Long,
    ) {
        val alarmManager = context.getSystemService(AlarmManager::class.java) ?: return
        val occurrence = nextOccurrence(reminder, config, after) ?: run {
            cancel(context, reminder.id)
            return
        }
        val intent = Intent(context, CourseReminderReceiver::class.java)
            .setAction(ACTION_REMIND)
            .putExtra(EXTRA_ID, reminder.id)
            .putExtra(EXTRA_START, occurrence.startsAt)
        val pending = PendingIntent.getBroadcast(
            context, reminder.id.hashCode(), intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        try {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S || alarmManager.canScheduleExactAlarms()) {
                alarmManager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, occurrence.notifyAt, pending)
            } else {
                alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, occurrence.notifyAt, pending)
            }
        } catch (_: SecurityException) {
            alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, occurrence.notifyAt, pending)
        }
    }

    private fun nextOccurrence(reminder: Reminder, config: Config, after: Long): Occurrence? {
        val firstDay = config.startDate ?: return null
        val zone = ZoneId.systemDefault()
        for (week in reminder.weeks.distinct().sorted()) {
            if (week < 1) continue
            val date = firstDay.plusDays(((week - 1) * 7 + (reminder.weekday - 1)).toLong())
            val midnight = date.atStartOfDay(zone)
            val startsAt = midnight.plusMinutes(reminder.startMinute.toLong()).toInstant().toEpochMilli()
            val notifyAt = startsAt - config.leadMinutes * 60_000L
            val endsAt = midnight.plusMinutes(reminder.endMinute.toLong()).toInstant().toEpochMilli()
            // A course already started (or whose advance notice has passed) is
            // skipped rather than producing a stale notification.
            if (notifyAt > after && startsAt > after && endsAt > after) {
                return Occurrence(notifyAt, startsAt)
            }
        }
        return null
    }

    private fun parse(payload: String): Config? {
        return try {
            val root = JSONObject(payload)
            val courses = root.optJSONArray("courses") ?: JSONArray()
            val reminders = ArrayList<Reminder>()
            for (i in 0 until courses.length()) {
                val c = courses.getJSONObject(i)
                val weeksArray = c.optJSONArray("weeks") ?: JSONArray()
                val weeks = ArrayList<Int>()
                for (j in 0 until weeksArray.length()) weeks.add(weeksArray.getInt(j))
                reminders.add(
                    Reminder(
                        id = c.getString("id"),
                        name = c.optString("name", "上课提醒"),
                        room = c.optString("room", ""),
                        teacher = c.optString("teacher", ""),
                        weekday = c.getInt("weekday"),
                        startMinute = c.getInt("startMinute"),
                        endMinute = c.getInt("endMinute"),
                        weeks = weeks,
                    ),
                )
            }
            val start = root.optString("semesterStart", "").take(10)
            Config(
                enabled = root.optBoolean("enabled", false),
                leadMinutes = root.optInt("leadMinutes", 15).coerceIn(0, 180),
                startDate = if (start.isBlank()) null else LocalDate.parse(start),
                reminders = reminders,
            )
        } catch (_: Exception) {
            null
        }
    }

    private fun load(context: Context): Config? =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getString(KEY_PAYLOAD, null)?.let { parse(it) }

    private fun cancel(context: Context, id: String) {
        val intent = Intent(context, CourseReminderReceiver::class.java).setAction(ACTION_REMIND)
        val pending = PendingIntent.getBroadcast(
            context, id.hashCode(), intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        context.getSystemService(AlarmManager::class.java)?.cancel(pending)
        pending.cancel()
    }

    private fun notificationsAllowed(context: Context): Boolean =
        context.getSystemService(NotificationManager::class.java)?.areNotificationsEnabled() == true

    private fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        manager.createNotificationChannel(
            NotificationChannel(
                CHANNEL_ID, "上课提醒", NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                description = "按课表在上课前提醒；可在此单独关闭。"
            },
        )
    }

    private fun formatMinute(minute: Int): String =
        String.format(Locale.ROOT, "%02d:%02d", minute / 60, minute % 60)
}
