import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:newclass/core/schedule/schedule_exchange.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'bundled Shiguang generic Qingguo adapter uses the compatible bridge',
    () async {
      final source = await rootBundle.loadString(
        'assets/adapters/qingguo_01.js',
      );
      expect(source, contains('青果教务系统通用适配脚本'));
      expect(source, contains('shiguangBridgePromise.saveImportedCourses'));
      expect(source, contains('shiguangBridge.notifyTaskCompletion'));
    },
  );

  test('generic Qingguo courses-only callback imports with fallback times', () {
    // Shape returned by Shiguang's qingguo_jiaowu/qingguo_01.js. That adapter
    // sends only this list, without savePresetTimeSlots/saveCourseConfig.
    final raw = jsonEncode([
      {
        'name': '高等数学',
        'teacher': '张老师',
        'position': '1号楼101',
        'day': 1,
        'startSection': 1,
        'endSection': 2,
        'weeks': [1, 2, 3, 4],
      },
    ]);
    final parsed = parseScheduleExchange(
      jsonEncode({'courses': jsonDecode(raw)}),
      now: DateTime(2026, 9, 1),
    );
    expect(parsed.source, '拾光课程表');
    expect(parsed.courseCount, 1);
    expect(parsed.data.courses.single.name, '高等数学');
    expect(parsed.data.courses.single.sections, [1, 2]);
    expect(parsed.data.slots, isNotEmpty);
  });
}
