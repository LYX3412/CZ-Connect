import 'dart:convert';

import '../models/course.dart';
import '../models/schedule_data.dart';

/// Versioned, lossless exchange format owned by CZConnect.
///
/// The reader also accepts Shiguang's single-timetable JSON export so a
/// timetable can be moved without photographing it or sharing a login.
class ScheduleImportResult {
  const ScheduleImportResult({
    required this.data,
    required this.semesterStart,
    required this.courseCount,
    required this.source,
  });

  final ScheduleData data;
  final DateTime? semesterStart;
  final int courseCount;
  final String source;
}

String scheduleExchangeJson(ScheduleData data, DateTime? semesterStart) =>
    const JsonEncoder.withIndent('  ').convert({
      'format': 'czconnect.schedule.v1',
      'semesterStartDate': semesterStart == null
          ? null
          : _isoDate(semesterStart),
      'schedule': data.toJson(),
    });

String _isoDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

String _text(Object? value) => value == null ? '' : '$value'.trim();

DateTime? _date(Object? value) {
  final text = _text(value);
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(text)) return null;
  final parsed = DateTime.tryParse(text);
  return parsed == null
      ? null
      : DateTime(parsed.year, parsed.month, parsed.day);
}

List<int> _ints(Object? value, String field) {
  if (value == null) return const [];
  if (value is! List) throw FormatException('$field 应为数字列表');
  final result = <int>[];
  for (final item in value) {
    final n = item is num ? item.toInt() : int.tryParse('$item');
    if (n == null) throw FormatException('$field 含有无效数字');
    result.add(n);
  }
  return result;
}

/// Parses either a CZConnect export or Shiguang's CourseTableExportModel.
///
/// Shiguang data is mapped as follows: name→name, teacher→teacher,
/// position→room, remark→note, start/endSection→sections, weeks→weeks.
/// Custom clock times and credit are retained in the fields available here.
ScheduleImportResult parseScheduleExchange(String source, {DateTime? now}) {
  final text = source.trim();
  if (text.isEmpty) throw const FormatException('文件为空');
  Object? decoded;
  try {
    decoded = jsonDecode(text);
  } on FormatException {
    throw const FormatException('这不是有效的课表 JSON 文件');
  }
  if (decoded is! Map) throw const FormatException('课表文件格式不受支持');
  final root = Map<String, dynamic>.from(decoded);
  if (root['schedule'] is Map) {
    final data = ScheduleData.fromJson(
      Map<String, dynamic>.from(root['schedule'] as Map),
    );
    _validateCourses(data.courses);
    return ScheduleImportResult(
      data: data,
      semesterStart: _date(root['semesterStartDate']),
      courseCount: data.courses.length,
      source: 'CZConnect',
    );
  }
  if (root['courses'] is! List) {
    throw const FormatException('课表中没有可识别的课程列表');
  }
  final rawCourses = root['courses'] as List;
  if (rawCourses.isEmpty) throw const FormatException('课表中没有课程');
  final config = root['config'] is Map
      ? Map<String, dynamic>.from(root['config'] as Map)
      : const <String, dynamic>{};
  final slots = _shiguangSlots(root['timeSlots']);
  final clock = DateTime.now();
  final current = now ?? clock;
  final start = _date(config['semesterStartDate']);
  final fallbackStart = SemesterCalendar.defaultStart(
    _semesterFor(start ?? current),
  );
  final totalWeeks = (config['semesterTotalWeeks'] as num?)?.toInt();
  final courses = <Course>[];
  for (var index = 0; index < rawCourses.length; index++) {
    final raw = rawCourses[index];
    if (raw is! Map) throw FormatException('第 ${index + 1} 门课程格式无效');
    final course = Map<String, dynamic>.from(raw);
    final name = _text(course['name']);
    if (name.isEmpty) throw FormatException('第 ${index + 1} 门课程缺少名称');
    final day = (course['day'] as num?)?.toInt();
    if (day == null || day < 1 || day > 7) {
      throw FormatException('“$name”的上课星期无效');
    }
    final custom = course['isCustomTime'] == true;
    final startSection = (course['startSection'] as num?)?.toInt();
    final endSection = (course['endSection'] as num?)?.toInt() ?? startSection;
    final sections = <int>[];
    if (!custom) {
      if (startSection == null ||
          startSection < 1 ||
          endSection == null ||
          endSection < startSection ||
          endSection > 30) {
        throw FormatException('“$name”的节次无效');
      }
      sections.addAll([
        for (var section = startSection; section <= endSection; section++)
          section,
      ]);
    }
    final weeks = _ints(course['weeks'], '“$name”的周次').toSet().toList()..sort();
    if (weeks.any((week) => week < 1 || week > 60)) {
      throw FormatException('“$name”的周次超出范围');
    }
    final customStart = _clockText(course['customStartTime']);
    final customEnd = _clockText(course['customEndTime']);
    final String range;
    if (custom) {
      if (customStart.isEmpty ||
          customEnd.isEmpty ||
          customStart.compareTo(customEnd) >= 0) {
        throw FormatException('“$name”的自定义上课时间无效');
      }
      range = '$customStart-$customEnd';
      // The grid is organised by rows. Give an off-grid Shiguang lesson its
      // own row so it remains visible and keeps its real clock time.
      final existing = slots
          .where((slot) => slot.timeRange == range)
          .firstOrNull;
      if (existing != null) {
        sections.add(existing.sections.first);
      } else {
        final used = slots.expand((slot) => slot.sections);
        final id = used.isEmpty ? 1 : used.reduce((a, b) => a > b ? a : b) + 1;
        slots.add(ScheduleSlot(label: '自定义', sections: [id], timeRange: range));
        sections.add(id);
      }
    } else {
      range = _rangeFor(slots, sections);
    }
    final remark = _text(course['remark']);
    final credit = course['credit'];
    final note = [
      remark,
      if (credit is num && credit > 0) '学分：$credit',
    ].where((part) => part.isNotEmpty).join('\n');
    final color = course['color'];
    courses.add(
      Course(
        name: name,
        teacher: _text(course['teacher']),
        room: _text(course['position']),
        day: day,
        sections: sections,
        weeks: weeks,
        rawPeriod: custom ? '自定义时间' : '',
        timeLabel: range,
        timeRange: range,
        note: note,
        colorValue: color is num ? color.toInt() : null,
        editId: 'imported:$index',
      ),
    );
  }
  final maxWeek = courses.fold(totalWeeks ?? 0, (m, c) {
    final last = c.weeks.isEmpty ? 0 : c.weeks.reduce((a, b) => a > b ? a : b);
    return last > m ? last : m;
  });

  return ScheduleImportResult(
    data: ScheduleData(
      semester: _semesterFor(start ?? current),
      timeModeId: 'shiguang-import',
      weekdays: List<String>.of(ScheduleData.weekdayNames),
      slots: _sortSlots(slots),
      courses: courses,
      notes: const [],
      fetchedAt: current,
      weekCount: maxWeek,
    ),
    semesterStart: start ?? fallbackStart,
    courseCount: courses.length,
    source: '拾光课程表',
  );
}

void _validateCourses(List<Course> courses) {
  if (courses.isEmpty) throw const FormatException('课表中没有课程');
  for (final course in courses) {
    if (course.day < 1 ||
        course.day > 7 ||
        course.weeks.any((week) => week < 1 || week > 60)) {
      throw const FormatException('课表包含无效的上课时间');
    }
  }
}

String _clockText(Object? value) {
  final text = _text(value);
  final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(text);
  if (match == null) return '';
  final hour = int.parse(match.group(1)!);
  final minute = int.parse(match.group(2)!);
  if (hour > 23 || minute > 59) return '';
  return '${hour.toString().padLeft(2, '0')}:${match.group(2)}';
}

String _semesterFor(DateTime date) => date.month >= 8
    ? '${date.year}-${date.year + 1}-1'
    : '${date.year - 1}-${date.year}-2';

String _rangeFor(List<ScheduleSlot> slots, List<int> sections) {
  if (sections.isEmpty) return '';
  final first = sections.first;
  final last = sections.last;
  String? start;
  String? end;
  for (final slot in slots) {
    if (slot.sections.contains(first)) {
      final parts = slot.timeRange.split('-');
      if (parts.length == 2) start = parts.first.trim();
    }
    if (slot.sections.contains(last)) {
      final parts = slot.timeRange.split('-');
      if (parts.length == 2) end = parts.last.trim();
    }
  }
  return start == null || end == null ? '' : '$start-$end';
}

List<ScheduleSlot> _sortSlots(List<ScheduleSlot> slots) {
  int rank(ScheduleSlot slot) {
    final start = slot.timeRange.split('-').first;
    final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(start);
    if (match == null) return 24 * 60;
    return int.parse(match.group(1)!) * 60 + int.parse(match.group(2)!);
  }

  final sorted = List<ScheduleSlot>.of(slots);
  sorted.sort((a, b) => rank(a).compareTo(rank(b)));
  return sorted;
}

List<ScheduleSlot> _shiguangSlots(Object? value) {
  if (value is! List || value.isEmpty) {
    return List<ScheduleSlot>.of(ScheduleSlot.shiguang);
  }
  final byNumber = <int, String>{};
  for (final raw in value) {
    if (raw is! Map) continue;
    final item = Map<String, dynamic>.from(raw);
    final number = (item['number'] as num?)?.toInt();
    final start = _clockText(item['startTime']);
    final end = _clockText(item['endTime']);
    if (number != null &&
        number > 0 &&
        number <= 30 &&
        start.isNotEmpty &&
        end.isNotEmpty &&
        start.compareTo(end) < 0) {
      byNumber[number] = '$start-$end';
    }
  }
  if (byNumber.isEmpty) return List<ScheduleSlot>.of(ScheduleSlot.shiguang);
  final numbers = byNumber.keys.toList()..sort();
  final slots = <ScheduleSlot>[];
  for (final number in numbers) {
    slots.add(
      ScheduleSlot(
        label: '$number',
        sections: [number],
        timeRange: byNumber[number]!,
      ),
    );
  }
  return slots;
}
