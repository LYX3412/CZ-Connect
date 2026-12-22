import 'package:flutter_test/flutter_test.dart';
import 'package:newclass/core/models/course.dart';
import 'package:newclass/core/models/schedule_data.dart';
import 'package:newclass/core/notifications/course_reminder_plan.dart';
import 'package:newclass/core/schedule/schedule_preferences.dart';

void main() {
  final schedule = ScheduleData(
    semester: '2026-2027-1',
    timeModeId: 'mock',
    weekdays: ScheduleData.weekdayNames,
    slots: const [],
    courses: const [
      Course(
        name: ' 高等数学 ',
        day: 1,
        sections: [1, 2],
        weeks: [4, 2, 2],
        room: ' 北203 ',
        teacher: '张老师',
        timeRange: '08:15-09:55',
      ),
      Course(
        name: '',
        day: 3,
        sections: [3, 4],
        weeks: [],
        timeRange: '14:00—15:40',
      ),
      Course(name: '时间缺失', day: 5, sections: [1, 2], weeks: [1], timeRange: ''),
      Course(
        name: '日期无效',
        day: 8,
        sections: [1, 2],
        weeks: [1],
        timeRange: '08:00-09:40',
      ),
    ],
    notes: const [],
    fetchedAt: DateTime(2026, 9, 1),
    weekCount: 3,
  );
  final start = DateTime(2026, 9, 7);

  test('disabled reminders send no course data to the native bridge', () {
    final payload = CourseReminderPlan.build(
      schedule: schedule,
      semesterStart: start,
      enabled: false,
      leadMinutes: 30,
    );
    expect(payload['enabled'], false);
    expect(payload['courses'], isEmpty);
    expect(payload['leadMinutes'], 30);
  });

  test(
    'enabled plan uses effective times, sorts weeks and expands all weeks',
    () {
      final payload = CourseReminderPlan.build(
        schedule: schedule,
        semesterStart: start,
        enabled: true,
        leadMinutes: 15,
      );
      expect(payload['enabled'], true);
      final courses = payload['courses'] as List<Map<String, Object?>>;
      expect(courses, hasLength(2));
      expect(courses.first, {
        'id': 'course-0',
        'name': '高等数学',
        'room': '北203',
        'teacher': '张老师',
        'weekday': 1,
        'startMinute': 8 * 60 + 15,
        'endMinute': 9 * 60 + 55,
        'weeks': [2, 4],
      });
      expect(courses.last['id'], 'course-1');
      expect(courses.last['name'], '上课提醒');
      expect(courses.last['startMinute'], 14 * 60);
      expect(courses.last['endMinute'], 15 * 60 + 40);
    expect(courses.last['weeks'], [1, 2, 3, 4]);
    },
  );

  test('invalid timing is skipped and lead time has a safe fallback', () {
    final payload = CourseReminderPlan.build(
      schedule: schedule,
      semesterStart: null,
      enabled: true,
      leadMinutes: 999,
    );
    expect(payload['enabled'], false);
    expect(payload['courses'], isEmpty);
    expect(payload['leadMinutes'], 15);
  });

  test('reminder preferences are opt-in and round-trip through json', () {
    const defaults = SchedulePreferences();
    expect(defaults.remindersEnabled, false);
    expect(defaults.reminderMinutes, 15);
    const enabled = SchedulePreferences(
      remindersEnabled: true,
      reminderMinutes: 45,
    );
    final decoded = SchedulePreferences.fromJson(enabled.toJson());
    expect(decoded.remindersEnabled, true);
    expect(decoded.reminderMinutes, 45);
  });
}
