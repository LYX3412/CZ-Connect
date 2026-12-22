import 'course.dart';

class ScheduleSlot {
  const ScheduleSlot({
    required this.label,
    required this.sections,
    required this.timeRange,
  });

  final String label;
  final List<int> sections;
  final String timeRange;

  static const fallback = [
    ScheduleSlot(label: '1,2节', sections: [1, 2], timeRange: ''),
    ScheduleSlot(label: '3,4节', sections: [3, 4], timeRange: ''),
    ScheduleSlot(label: '5,6节', sections: [5, 6], timeRange: ''),
    ScheduleSlot(label: '7,8节', sections: [7, 8], timeRange: ''),
    ScheduleSlot(label: '9,10节', sections: [9, 10], timeRange: ''),
  ];

  /// 拾光课程表的默认作息：每个时段是独立的一节课。
  /// 课程仍可跨行显示，但左侧时间轴不再合并成“1–2”。
  static const shiguang = [
    ScheduleSlot(label: '1', sections: [1], timeRange: '08:00-08:45'),
    ScheduleSlot(label: '2', sections: [2], timeRange: '08:50-09:35'),
    ScheduleSlot(label: '3', sections: [3], timeRange: '09:50-10:35'),
    ScheduleSlot(label: '4', sections: [4], timeRange: '10:40-11:25'),
    ScheduleSlot(label: '5', sections: [5], timeRange: '11:30-12:15'),
    ScheduleSlot(label: '6', sections: [6], timeRange: '14:00-14:45'),
    ScheduleSlot(label: '7', sections: [7], timeRange: '14:50-15:35'),
    ScheduleSlot(label: '8', sections: [8], timeRange: '15:45-16:30'),
    ScheduleSlot(label: '9', sections: [9], timeRange: '16:35-17:20'),
    ScheduleSlot(label: '10', sections: [10], timeRange: '18:30-19:15'),
    ScheduleSlot(label: '11', sections: [11], timeRange: '19:20-20:05'),
    ScheduleSlot(label: '12', sections: [12], timeRange: '20:10-20:55'),
    ScheduleSlot(label: '13', sections: [13], timeRange: '21:10-21:55'),
  ];

  /// 网格始终按单节作息绘制；旧版本保存的两节一组快照自动迁移显示。
  static List<ScheduleSlot> forDisplay(List<ScheduleSlot> slots) {
    if (slots.isEmpty) return shiguang;
    if (slots.every((slot) => slot.sections.length == 1)) return slots;
    return shiguang;
  }

  static String rangeFor(List<ScheduleSlot> slots, List<int> sections) {
    if (sections.isEmpty) return '';
    final first = slots
        .where((s) => s.sections.contains(sections.first))
        .firstOrNull;
    final last = slots
        .where((s) => s.sections.contains(sections.last))
        .firstOrNull;
    final start = first?.timeRange.split('-');
    final end = last?.timeRange.split('-');
    if (start == null || end == null || start.length != 2 || end.length != 2) {
      return '';
    }
    return '${start.first.trim()}-${end.last.trim()}';
  }

  Map<String, dynamic> toJson() => {
    'label': label,
    'sections': sections,
    'timeRange': timeRange,
  };

  factory ScheduleSlot.fromJson(Map<String, dynamic> json) => ScheduleSlot(
    label: '${json['label'] ?? ''}',
    sections: (json['sections'] as List? ?? const [])
        .map((item) => item is num ? item.toInt() : int.tryParse('$item'))
        .whereType<int>()
        .toList(growable: false),
    timeRange: '${json['timeRange'] ?? ''}',
  );
}

class ScheduleData {
  const ScheduleData({
    required this.semester,
    required this.timeModeId,
    required this.weekdays,
    required this.slots,
    required this.courses,
    required this.notes,
    required this.fetchedAt,
    this.currentWeekHint,
    this.weekCount = 0,
  });

  static const weekdayNames = ['星期一', '星期二', '星期三', '星期四', '星期五', '星期六', '星期日'];

  final String semester;
  final String timeModeId;
  final List<String> weekdays;
  final List<ScheduleSlot> slots;
  final List<Course> courses;
  final List<String> notes;
  final DateTime fetchedAt;
  final int? currentWeekHint;

  /// Keep the semester navigable when hiding or moving its final lesson.
  final int weekCount;

  int get maxWeek {
    var max = weekCount;
    for (final course in courses) {
      for (final week in course.weeks) {
        if (week > max) max = week;
      }
    }
    return max == 0 ? 20 : max;
  }

  List<Course> coursesFor({required int week, int? day}) => courses
      .where(
        (course) =>
            (course.weeks.isEmpty || course.weeks.contains(week)) &&
            (day == null || course.day == day),
      )
      .toList(growable: false);

  Map<String, dynamic> toJson() => {
    'semester': semester,
    'timeModeId': timeModeId,
    'weekdays': weekdays,
    'slots': slots.map((slot) => slot.toJson()).toList(),
    'courses': courses.map((course) => course.toJson()).toList(),
    'notes': notes,
    'fetchedAt': fetchedAt.toIso8601String(),
    if (currentWeekHint != null) 'currentWeekHint': currentWeekHint,
    if (weekCount > 0) 'weekCount': weekCount,
  };

  factory ScheduleData.fromJson(Map<String, dynamic> json) => ScheduleData(
    semester: '${json['semester'] ?? ''}',
    timeModeId: '${json['timeModeId'] ?? ''}',
    weekdays: (json['weekdays'] as List? ?? const [])
        .map((item) => '$item')
        .toList(growable: false),
    slots: (json['slots'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => ScheduleSlot.fromJson(Map<String, dynamic>.from(item)))
        .toList(growable: false),
    courses: (json['courses'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => Course.fromJson(Map<String, dynamic>.from(item)))
        .toList(growable: false),
    notes: (json['notes'] as List? ?? const [])
        .map((item) => '$item')
        .toList(growable: false),
    fetchedAt:
        DateTime.tryParse('${json['fetchedAt'] ?? ''}') ?? DateTime.now(),
    currentWeekHint: (json['currentWeekHint'] as num?)?.toInt(),
    weekCount: (json['weekCount'] as num?)?.toInt() ?? 0,
  );
}

class SemesterCalendar {
  const SemesterCalendar._();

  /// Fall term starts around the first Monday on/after Sep 5, spring term
  /// around the first Monday on/after Feb 20. It can be overridden in settings.
  static DateTime defaultStart(String semester) {
    final match = RegExp(r'^(\d{4})-(\d{4})-([12])$').firstMatch(semester);
    if (match == null) return mondayOf(DateTime.now());
    final year = int.parse(match.group(1)!);
    final term = match.group(3)!;
    final base = term == '1' ? DateTime(year, 9, 5) : DateTime(year + 1, 2, 20);
    return mondayOnOrAfter(base);
  }

  static DateTime mondayOf(DateTime date) {
    final day = DateTime(date.year, date.month, date.day);
    return day.subtract(Duration(days: day.weekday - DateTime.monday));
  }

  static DateTime mondayOnOrAfter(DateTime date) {
    final day = DateTime(date.year, date.month, date.day);
    final delta = (DateTime.monday - day.weekday) % 7;
    return day.add(Duration(days: delta));
  }

  static DateTime startOfWeek(DateTime semesterStart, int week) {
    return mondayOf(semesterStart).add(Duration(days: (week - 1) * 7));
  }

  static int weekForDate(DateTime date, DateTime semesterStart) {
    final start = mondayOf(semesterStart);
    final day = DateTime(date.year, date.month, date.day);
    final diff = day.difference(start).inDays;
    if (diff < 0) return 1;
    return diff ~/ 7 + 1;
  }
}
