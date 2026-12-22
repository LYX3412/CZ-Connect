import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:newclass/core/models/course.dart';
import 'package:newclass/core/models/schedule_data.dart';
import 'package:newclass/core/schedule/schedule_exchange.dart';
import 'package:newclass/core/storage/settings_store.dart';
import 'package:newclass/features/schedule/schedule_layout.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

const _shiguangExample = '''
{
  "courses": [
    {
      "name": "高等数学", "teacher": "张老师", "position": "教一101",
      "day": 1, "startSection": 1, "endSection": 2, "weeks": [1, 2, 3],
      "isCustomTime": false, "customStartTime": null, "customEndTime": null,
      "color": -16711681, "remark": "带计算器", "credit": 4.0
    },
    {
      "name": "体育", "teacher": "李老师", "position": "田径场",
      "day": 3, "startSection": null, "endSection": null, "weeks": [2],
      "isCustomTime": true, "customStartTime": "9:05", "customEndTime": "10:30",
      "color": -65536, "remark": null, "credit": null
    }
  ],
  "timeSlots": [
    {"number": 1, "startTime": "08:00", "endTime": "09:00", "alias": "第一节"},
    {"number": 2, "startTime": "09:10", "endTime": "10:00"},
    {"number": 3, "startTime": "10:10", "endTime": "11:00"},
    {"number": 4, "startTime": "11:10", "endTime": "12:00"}
  ],
  "config": {
    "semesterStartDate": "2026-09-07", "semesterTotalWeeks": 18,
    "defaultClassDuration": 45, "defaultBreakDuration": 10, "firstDayOfWeek": 1
  },
  "comboSchedule": null
}
''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'imports a real Shiguang single-timetable export with custom clock times',
    () {
      final now = DateTime(2026, 12, 1, 12);
      final parsed = parseScheduleExchange(_shiguangExample, now: now);

      expect(parsed.source, '拾光课程表');
      expect(parsed.courseCount, 2);
      expect(parsed.semesterStart, DateTime(2026, 9, 7));
      expect(parsed.data.semester, '2026-2027-1');
      expect(parsed.data.fetchedAt, now);
      expect(parsed.data.weekCount, 18);

      final math = parsed.data.courses[0];
      expect(math.name, '高等数学');
      expect(math.teacher, '张老师');
      expect(math.room, '教一101');
      expect(math.day, 1);
      expect(math.sections, [1, 2]);
      expect(math.weeks, [1, 2, 3]);
      expect(math.timeRange, '08:00-10:00');
      expect(math.note, '带计算器\n学分：4.0');
      expect(math.colorValue, -16711681);
      expect(math.editId, 'imported:0');

      final sport = parsed.data.courses[1];
      expect(sport.name, '体育');
      expect(sport.weeks, [2]);
      expect(sport.timeRange, '09:05-10:30');
      expect(sport.timeLabel, '09:05-10:30');
      expect(sport.sections, isNotEmpty);
      expect(sport.periodLabel, '自定义时间');
      expect(sport.rawPeriod, '自定义时间');

      // The custom-time lesson receives its own chronological grid row.
      expect(parsed.data.slots.map((slot) => slot.timeRange).toList(), [
        '08:00-09:00',
        '09:05-10:30',
        '09:10-10:00',
        '10:10-11:00',
        '11:10-12:00',
      ]);
      expect(parsed.data.slots[1].sections, sport.sections);
      final placed = layoutScheduleDay(3, [sport], parsed.data.slots);
      expect(placed, hasLength(1));
      expect(placed.single.start, placed.single.end);
      expect(parsed.data.slots[placed.single.start].timeRange, '09:05-10:30');
    },
  );

  test('CZConnect export is lossless and keeps the semester start', () {
    final parsed = parseScheduleExchange(_shiguangExample);
    final exported = scheduleExchangeJson(parsed.data, parsed.semesterStart);
    final root = jsonDecode(exported) as Map<String, dynamic>;
    expect(root['format'], 'czconnect.schedule.v1');
    expect(root['semesterStartDate'], '2026-09-07');
    expect((root['schedule'] as Map)['courses'], hasLength(2));

    final restored = parseScheduleExchange(exported);
    expect(restored.source, 'CZConnect');
    expect(restored.semesterStart, DateTime(2026, 9, 7));
    expect(restored.courseCount, 2);
    expect(
      jsonEncode(restored.data.toJson()),
      jsonEncode(parsed.data.toJson()),
    );
  });

  test(
    'Shiguang import without explicit time slots falls back to regular rows',
    () {
      final json = jsonDecode(_shiguangExample) as Map<String, dynamic>;
      json.remove('timeSlots');
      json['courses'] = [(json['courses'] as List).first];
      final parsed = parseScheduleExchange(jsonEncode(json));
      expect(parsed.data.slots, isNotEmpty);
      expect(parsed.data.courses.single.sections, [1, 2]);
      expect(parsed.data.courses.single.timeRange, '08:00-09:35');
      expect(
        layoutScheduleDay(1, parsed.data.courses, parsed.data.slots),
        hasLength(1),
      );
    },
  );

  test('rejects malformed, empty and off-grid-invalid imports', () {
    for (final text in ['', 'not json', '[]', '{}', '{"courses":[]}']) {
      expect(
        () => parseScheduleExchange(text),
        throwsA(isA<FormatException>()),
        reason: text,
      );
    }
    Map<String, dynamic> fixture() =>
        jsonDecode(_shiguangExample) as Map<String, dynamic>;
    expect(
      () => parseScheduleExchange(
        jsonEncode(
          fixture()
            ..['courses'] = [
              {...(fixture()['courses'] as List).first, 'day': 8},
            ],
        ),
      ),
      throwsA(isA<FormatException>()),
    );
    expect(
      () => parseScheduleExchange(
        jsonEncode(
          fixture()
            ..['courses'] = [
              {
                ...(fixture()['courses'] as List)[1],
                'customStartTime': '10:30',
                'customEndTime': '09:05',
              },
            ],
        ),
      ),
      throwsA(isA<FormatException>()),
    );
  });

  test('local import replaces the timetable and clears old edits', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = SettingsStore(prefs, FakeCredentialStore());
    await store.load();
    await store.saveSetup(
      account: 'testuser',
      password: 'secret',
      roomNo: '2620',
    );
    final previous = ScheduleData(
      semester: '2026-2027-1',
      timeModeId: 'old',
      weekdays: ScheduleData.weekdayNames,
      slots: ScheduleSlot.fallback,
      courses: const [
        Course(
          name: '旧课程',
          day: 1,
          sections: [1, 2],
          weeks: [1],
          editId: 'old:1',
        ),
      ],
      notes: const [],
      fetchedAt: DateTime(2026, 9, 8),
    );
    await store.saveSchedule(previous);
    final withLocal = store.edits.add(
      const Course(name: '临时添加', day: 2, sections: [3, 4], weeks: [1]),
    );
    await store.saveEdits(withLocal);
    expect(store.edits.added, hasLength(1));
    expect(store.schedule?.courses.map((c) => c.name), ['旧课程', '临时添加']);
    expect(prefs.containsKey(store.scheduleEditsKey), isTrue);

    final parsed = parseScheduleExchange(
      _shiguangExample,
      now: DateTime(2026, 12, 1),
    );
    await store.importSchedule(
      parsed.data,
      semesterStart: parsed.semesterStart,
    );

    expect(store.schedule?.courses.map((c) => c.name), ['高等数学', '体育']);
    expect(store.schedule?.courses.first.sections, [1, 2]);
    expect(store.edits.isEmpty, isTrue);
    expect(store.changeHistory, isEmpty);
    expect(store.canUndoScheduleEdit, isFalse);
    expect(store.semesterStart, DateTime(2026, 9, 7));
    expect(prefs.containsKey(store.scheduleEditsKey), isFalse);
  });
}
