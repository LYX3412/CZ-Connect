package com.adnogpu.newclass.reminders

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class CourseReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == "com.adnogpu.newclass.ACTION_COURSE_REMIND") {
            val id = intent.getStringExtra("course_id") ?: return
            val startsAt = intent.getLongExtra("occurrence_start", System.currentTimeMillis())
            CourseReminderScheduler.notify(context, id, System.currentTimeMillis(), startsAt)
            CourseReminderScheduler.afterAlarm(context, id, startsAt)
        } else {
            // Rebooting or changing the clock/time zone invalidates the wall
            // clock used for pending alarms; compute the next class again.
            CourseReminderScheduler.rescheduleAll(context)
        }
    }
}
