import '../models/schedule_data.dart';

/// Builds the small, credential-free payload consumed by the Android alarm
/// bridge. Courses are expanded only inside the native receiver, one alarm at
/// a time, so a whole semester never occupies Android's alarm quota.
class CourseReminderPlan {
  const CourseReminderPlan._();

  static const leadChoices = [5, 10, 15, 30, 45, 60];

  static Map<String, Object?> build({
    required ScheduleData? schedule,
    required DateTime? semesterStart,
    required bool enabled,
    required int leadMinutes,
  }) {
    final courses = <Map<String, Object?>>[];
    if (enabled && schedule != null && semesterStart != null) {
      for (var i = 0; i < schedule.courses.length; i++) {
        final course = schedule.courses[i];
        final times = [
          for (final match in RegExp(
            r'(\d{1,2}):(\d{2})',
          ).allMatches(course.timeRange))
            (int.parse(match[1]!) * 60 + int.parse(match[2]!)),
        ];
        if (times.length < 2) continue;
        final start = times[0], end = times[1];
        if (start < 0 ||
            end > 24 * 60 ||
            start >= end ||
            course.day < 1 ||
            course.day > 7) {
          continue;
        }
        final weeks = course.weeks.toSet().toList()..sort();
        final expanded = weeks.isEmpty
            ? List<int>.generate(schedule.maxWeek, (index) => index + 1)
            : weeks;
        if (expanded.any((week) => week < 1)) continue;
        final name = course.name.trim();
        courses.add({
          'id': 'course-$i',
          'name': name.isEmpty ? '上课提醒' : name,
          'room': course.room.trim(),
          'teacher': course.teacher.trim(),
          'weekday': course.day,
          'startMinute': start,
          'endMinute': end,
          'weeks': expanded,
        });
      }
    }
    return {
      'enabled': enabled && courses.isNotEmpty,
      'leadMinutes': leadChoices.contains(leadMinutes) ? leadMinutes : 15,
      'semesterStart': semesterStart?.toIso8601String(),
      'courses': courses,
    };
  }
}
