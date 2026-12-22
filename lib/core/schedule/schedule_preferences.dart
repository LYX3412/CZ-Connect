import '../models/course.dart';
import '../models/schedule_data.dart';
import 'schedule_lessons.dart';

enum BellMode {
  school('跟随教务'),
  winter('冬季'),
  summer('夏季'),
  custom('自定义');

  const BellMode(this.label);
  final String label;
}

/// Which weekday opens a Sunday–Saturday or Monday–Sunday timetable. Course
/// data always keeps weekday numbers (Monday = 1); this changes display only.
enum WeekStart {
  monday('周一'),
  sunday('周日');

  const WeekStart(this.label);
  final String label;
}

enum CourseBorderStyle {
  none('无'),
  solid('实线'),
  dashed('虚线');

  const CourseBorderStyle(this.label);
  final String label;
}

/// Five editable automatic-colour slots adapted from 拾光课程表. Courses without
/// an individually chosen colour pick a slot by name, so editing a pool updates
/// every timetable surface using that appearance profile.
const defaultLightCourseColors = <int>[
  0xFFFFD7B5,
  0xFFFFECA8,
  0xFFE0F89C,
  0xFFBDF6AF,
  0xFFA7F0C5,
];
const defaultDarkCourseColors = <int>[
  0xFF6B3F22,
  0xFF66511F,
  0xFF4E5E21,
  0xFF36592A,
  0xFF1E5C49,
];

/// Key by section numbers, never row position. A different timetable may
/// contain extra evening classes or use a different grouping of sections.
class SchedulePreferences {
  const SchedulePreferences({
    this.mode = BellMode.school,
    this.profiles = const {},
    this.bellAliases = const {},
    this.weekends = true,
    this.room = true,
    this.teacher = true,
    this.note = true,
    this.opacity = 1,
    this.weekStart = WeekStart.monday,
    this.radius = 12,
    this.gap = 3,
    this.showTime = false,
    this.showPeriod = false,
    this.showWeeks = false,
    this.pullToAdd = true,
    this.remindersEnabled = false,
    this.reminderMinutes = 15,
    this.showNotCurrentWeek = false,
    this.use24HourTimeline = false,
    this.hideSectionTime = false,
    this.hideGridLines = false,
    this.rowHeight = 54,
    this.axisWidth = 40,
    this.headerHeight = 50,
    this.pageTextColor,
    this.blockTextColor,
    this.showStartTime = false,
    this.removeLocationAt = false,
    this.centerHorizontal = false,
    this.centerVertical = true,
    this.borderStyle = CourseBorderStyle.none,
    this.fontScale = 1,
    this.innerPadding = 6,
    this.lightCourseColors = defaultLightCourseColors,
    this.darkCourseColors = defaultDarkCourseColors,
  });

  final BellMode mode;
  final Map<BellMode, Map<String, String>> profiles;

  /// Optional short names shown beside a period, keyed like [profiles].
  final Map<BellMode, Map<String, String>> bellAliases;
  final bool weekends, room, teacher, note;
  final double opacity;
  final WeekStart weekStart;

  /// Corner radius of timetable cards and their drag feedback.
  final double radius;

  /// Space around each timetable card, in logical pixels.
  final double gap;

  /// Whether a weekly card also prints its class-time range.
  final bool showTime;

  /// Whether a weekly card also prints its section range.
  final bool showPeriod;

  /// Whether a weekly card also prints the active week range.
  final bool showWeeks;

  /// Whether pulling down on the timetable opens the add course/activity
  /// editor. Weather and electricity refresh from the Today view instead.
  final bool pullToAdd;

  /// Opt-in local course notifications. Times follow the effective timetable,
  /// including custom bell schedules and one-off moved courses.
  final bool remindersEnabled;
  final int reminderMinutes;

  /// Show future-week courses in earlier/free weeks, as 拾光课程表 does.
  /// Past weeks are never shown again; the current week's real courses are
  /// unchanged.
  final bool showNotCurrentWeek;

  /// Appearance controls adapted from 拾光课程表's 个性化配置.
  final bool use24HourTimeline;
  final bool hideSectionTime;
  final bool hideGridLines;
  final double rowHeight;
  final double axisWidth;
  final double headerHeight;
  final int? pageTextColor;
  final int? blockTextColor;
  final bool showStartTime;
  final bool removeLocationAt;
  final bool centerHorizontal;
  final bool centerVertical;
  final CourseBorderStyle borderStyle;
  final double fontScale;
  final double innerPadding;
  final List<int> lightCourseColors;
  final List<int> darkCourseColors;

  /// Returns a copy with another active bell scheme and/or edited profiles.
  /// All other display, reminder and pull-to-add preferences stay untouched.
  SchedulePreferences withBell({
    required BellMode mode,
    Map<BellMode, Map<String, String>>? profiles,
    Map<BellMode, Map<String, String>>? bellAliases,
  }) => SchedulePreferences(
    mode: mode,
    profiles: profiles ?? this.profiles,
    bellAliases: bellAliases ?? this.bellAliases,
    weekends: weekends,
    room: room,
    teacher: teacher,
    note: note,
    opacity: opacity,
    weekStart: weekStart,
    radius: radius,
    gap: gap,
    showTime: showTime,
    showPeriod: showPeriod,
    showWeeks: showWeeks,
    pullToAdd: pullToAdd,
    remindersEnabled: remindersEnabled,
    reminderMinutes: reminderMinutes,
    showNotCurrentWeek: showNotCurrentWeek,
    use24HourTimeline: use24HourTimeline,
    hideSectionTime: hideSectionTime,
    hideGridLines: hideGridLines,
    rowHeight: rowHeight,
    axisWidth: axisWidth,
    headerHeight: headerHeight,
    pageTextColor: pageTextColor,
    blockTextColor: blockTextColor,
    showStartTime: showStartTime,
    removeLocationAt: removeLocationAt,
    centerHorizontal: centerHorizontal,
    centerVertical: centerVertical,
    borderStyle: borderStyle,
    fontScale: fontScale,
    innerPadding: innerPadding,
    lightCourseColors: lightCourseColors,
    darkCourseColors: darkCourseColors,
  );

  // Editable examples only. Never activate a template without confirmation.
  static String example(BellMode mode, ScheduleSlot slot) {
    final summer = mode == BellMode.summer;
    if (!summer && mode != BellMode.winter) return slot.timeRange;
    return switch (slot.sections.join(',')) {
      '1,2' => '08:00-09:40',
      '3,4' => '10:00-11:40',
      '5,6' => summer ? '14:30-16:10' : '14:00-15:40',
      '7,8' => summer ? '16:30-18:10' : '16:00-17:40',
      '9,10' => summer ? '19:00-20:40' : '18:30-20:10',
      _ => slot.timeRange,
    };
  }

  Map<String, dynamic> toJson() => {
    // Revision 4 adopts 拾光课程表's vertically centred text column for
    // legacy preferences. Missing keys in older revisions use safe defaults.
    'revision': 4,
    'mode': mode.name,
    'profiles': {for (final e in profiles.entries) e.key.name: e.value},
    if (bellAliases.isNotEmpty)
      'bellAliases': {for (final e in bellAliases.entries) e.key.name: e.value},
    'weekends': weekends,
    'room': room,
    'teacher': teacher,
    'note': note,
    'opacity': opacity,
    'weekStart': weekStart.name,
    'radius': radius,
    'gap': gap,
    'showTime': showTime,
    'showPeriod': showPeriod,
    'showWeeks': showWeeks,
    'pullToAdd': pullToAdd,
    'remindersEnabled': remindersEnabled,
    'reminderMinutes': reminderMinutes,
    'showNotCurrentWeek': showNotCurrentWeek,
    'use24HourTimeline': use24HourTimeline,
    'hideSectionTime': hideSectionTime,
    'hideGridLines': hideGridLines,
    'rowHeight': rowHeight,
    'axisWidth': axisWidth,
    'headerHeight': headerHeight,
    if (pageTextColor != null) 'pageTextColor': pageTextColor,
    if (blockTextColor != null) 'blockTextColor': blockTextColor,
    'showStartTime': showStartTime,
    'removeLocationAt': removeLocationAt,
    'centerHorizontal': centerHorizontal,
    'centerVertical': centerVertical,
    'borderStyle': borderStyle.name,
    'fontScale': fontScale,
    'innerPadding': innerPadding,
    'lightCourseColors': lightCourseColors,
    'darkCourseColors': darkCourseColors,
  };

  factory SchedulePreferences.fromJson(Map<String, dynamic> json) {
    final profiles = <BellMode, Map<String, String>>{};
    final bellAliases = <BellMode, Map<String, String>>{};
    final legacyLayout = ((json['revision'] as num?)?.toInt() ?? 0) < 4;
    final raw = json['profiles'] as Map? ?? const {};
    for (final mode in BellMode.values) {
      if (raw[mode.name] case final Map values) {
        final times = Map<String, String>.from(values);
        if (times.values.any((s) => lessonTime(s) == null)) {
          throw const FormatException('作息时间无效');
        }
        profiles[mode] = times;
      }
    }
    final rawAliases = json['bellAliases'] as Map? ?? const {};
    for (final mode in BellMode.values) {
      if (rawAliases[mode.name] case final Map values) {
        bellAliases[mode] = {
          for (final entry in values.entries)
            if (entry.key is String &&
                entry.value is String &&
                (entry.value as String).trim().isNotEmpty)
              entry.key as String: (entry.value as String).trim(),
        };
      }
    }
    return SchedulePreferences(
      mode: BellMode.values.byName(json['mode'] as String? ?? 'school'),
      profiles: profiles,
      bellAliases: bellAliases,
      weekends: json['weekends'] as bool? ?? true,
      room: json['room'] as bool? ?? true,
      teacher: json['teacher'] as bool? ?? true,
      note: json['note'] as bool? ?? true,
      opacity: (json['opacity'] as num? ?? 1).toDouble().clamp(.2, 1.0),
      weekStart:
          WeekStart.values.asNameMap()[json['weekStart']] ?? WeekStart.monday,
      radius: (json['radius'] as num? ?? 12).toDouble().clamp(4, 24),
      gap: (json['gap'] as num? ?? 3).toDouble().clamp(0, 6),
      showTime: json['showTime'] as bool? ?? false,
      showPeriod: json['showPeriod'] as bool? ?? false,
      showWeeks: json['showWeeks'] as bool? ?? false,
      pullToAdd: ((json['revision'] as num?)?.toInt() ?? 0) >= 2
          ? json['pullToAdd'] as bool? ?? true
          : true,
      remindersEnabled: json['remindersEnabled'] as bool? ?? false,
      reminderMinutes: (json['reminderMinutes'] as num?)?.toInt() ?? 15,
      showNotCurrentWeek: json['showNotCurrentWeek'] as bool? ?? false,
      use24HourTimeline: json['use24HourTimeline'] as bool? ?? false,
      hideSectionTime: json['hideSectionTime'] as bool? ?? false,
      hideGridLines: json['hideGridLines'] as bool? ?? false,
      rowHeight: (json['rowHeight'] as num? ?? 54).toDouble().clamp(40, 100),
      axisWidth: (json['axisWidth'] as num? ?? 40).toDouble().clamp(28, 72),
      headerHeight: (json['headerHeight'] as num? ?? 50).toDouble().clamp(
        32,
        72,
      ),
      pageTextColor: (json['pageTextColor'] as num?)?.toInt(),
      blockTextColor: (json['blockTextColor'] as num?)?.toInt(),
      showStartTime: json['showStartTime'] as bool? ?? false,
      removeLocationAt: json['removeLocationAt'] as bool? ?? false,
      centerHorizontal: json['centerHorizontal'] as bool? ?? false,
      centerVertical: legacyLayout
          ? true
          : json['centerVertical'] as bool? ?? true,
      borderStyle:
          CourseBorderStyle.values.asNameMap()[json['borderStyle']] ??
          CourseBorderStyle.none,
      fontScale: (json['fontScale'] as num? ?? 1).toDouble().clamp(.75, 1.4),
      innerPadding: (json['innerPadding'] as num? ?? 6).toDouble().clamp(0, 14),
      lightCourseColors: _courseColorsFromJson(
        json['lightCourseColors'],
        defaultLightCourseColors,
      ),
      darkCourseColors: _courseColorsFromJson(
        json['darkCourseColors'],
        defaultDarkCourseColors,
      ),
    );
  }

  static List<int> _courseColorsFromJson(Object? raw, List<int> fallback) {
    if (raw is! List || raw.length != fallback.length) return fallback;
    final colors = <int>[];
    for (final value in raw) {
      if (value is! num) return fallback;
      final color = value.toInt();
      if (color < 0 || color > 0xFFFFFFFF) return fallback;
      colors.add(color);
    }
    return List.unmodifiable(colors);
  }

  /// 拾光式作息：始终以单节课为绘制单位，不沿用教务或旧版保存的两节聚合。
  static List<ScheduleSlot> baseSlots(ScheduleData? raw) =>
      ScheduleSlot.shiguang;

  static bool ordered(Iterable<String> times) {
    var end = 0;
    for (final value in times) {
      final time = lessonTime(value);
      if (time == null || time.start < end) return false;
      end = time.end;
    }
    return true;
  }

  List<ScheduleSlot> slotsFor(ScheduleData? raw) {
    final base = baseSlots(raw);
    final times = profiles[mode];
    if (times == null) return base;
    final slots = <ScheduleSlot>[];
    for (final s in base) {
      final time = times[s.sections.join(',')];
      if (time == null) continue;
      slots.add(
        ScheduleSlot(label: s.label, sections: s.sections, timeRange: time),
      );
    }
    if (slots.isEmpty) return base;
    return ordered(slots.map((s) => s.timeRange)) ? slots : base;
  }

  /// Individual clock overrides take priority over the bell schedule. Derive
  /// times from the original snapshot each time, never from a previous profile.
  Course effectiveCourse(Course c, ScheduleData? raw) {
    final canonical = ScheduleSlot.rangeFor(baseSlots(raw), c.sections);
    final legacy = ScheduleSlot.rangeFor(raw?.slots ?? const [], c.sections);
    // A time typed by the user is an individual override. Only times inherited
    // from the old school bell or the previous canonical table follow the bell.
    if (c.timeRange.isNotEmpty &&
        c.timeRange != canonical &&
        c.timeRange != legacy) {
      return c;
    }
    if (c.timeRange.isEmpty) return c;
    final time = ScheduleSlot.rangeFor(slotsFor(raw), c.sections);
    return time.isEmpty ? c : c.copyWith(timeRange: time);
  }

  ScheduleData apply(ScheduleData merged) {
    return ScheduleData(
      semester: merged.semester,
      timeModeId: merged.timeModeId,
      weekdays: merged.weekdays,
      slots: slotsFor(merged),
      courses: [for (final c in merged.courses) effectiveCourse(c, merged)],
      notes: merged.notes,
      fetchedAt: merged.fetchedAt,
      currentWeekHint: merged.currentWeekHint,
      weekCount: merged.weekCount,
    );
  }
}
