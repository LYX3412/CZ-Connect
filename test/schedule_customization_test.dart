import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:newclass/core/models/course.dart';
import 'package:newclass/core/models/schedule_data.dart';
import 'package:newclass/core/schedule/schedule_archive.dart';
import 'package:newclass/core/schedule/schedule_preferences.dart';
import 'package:newclass/core/storage/settings_store.dart';
import 'package:newclass/core/widgets/widget_data.dart';
import 'package:newclass/features/schedule/schedule_layout.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

const _slots = [
  ScheduleSlot(label: '1,2节', sections: [1, 2], timeRange: '08:00-09:40'),
  ScheduleSlot(label: '3,4节', sections: [3, 4], timeRange: '10:00-11:40'),
];
const _course = Course(
  name: '合成课程',
  day: 1,
  weeks: [1, 3],
  sections: [1, 2],
  timeRange: '08:00-09:40',
);
const _fall = '2025-2026-1';
const _spring = '2025-2026-2';
const _summer = SchedulePreferences(
  mode: BellMode.summer,
  profiles: {
    BellMode.summer: {'1,2': '08:30-10:10', '3,4': '10:30-12:10'},
    BellMode.winter: {'1,2': '08:00-09:30', '3,4': '09:40-11:10'},
  },
  weekends: false,
  opacity: .5,
  teacher: true,
  room: false,
  note: false,
);

ScheduleData _data(
  String semester,
  int minute, {
  List<Course> courses = const [_course],
}) => ScheduleData(
  semester: semester,
  timeModeId: 'mock',
  weekdays: ScheduleData.weekdayNames,
  slots: _slots,
  courses: courses,
  notes: const [],
  fetchedAt: DateTime(2025, 9, 1, 10, minute),
);

class _Publisher extends WidgetPublisher {
  _Publisher() : super(enabled: false);
  final snapshots = <Map<String, dynamic>>[];
  @override
  Future<void> publishSchedule({
    required ScheduleData? schedule,
    required DateTime? semesterStart,
    DateTime? now,
  }) async {
    snapshots.add(
      ScheduleWidgetData.build(
        schedule: schedule,
        semesterStart: semesterStart,
        now: DateTime(2025, 9, 2),
      ),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late SettingsStore store;
  late SharedPreferences prefs;
  late FakeCredentialStore credentials;
  late _Publisher widgets;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    credentials = FakeCredentialStore()..account = 'synthetic-a';
    widgets = _Publisher();
    store = SettingsStore(prefs, credentials, widgets: widgets);
    await store.load();
    await store.saveSchedule(_data(_fall, 1));
  });

  test('跨学期后台同步按账号保留开学日、编辑、作息和教务变动，历史读取不发布组件', () async {
    final worker = SettingsStore(prefs, credentials, widgets: widgets);
    await worker.load();
    await store.setSemesterStart(DateTime(2025, 9, 2));
    await store.saveSchedule(
      _data(_fall, 2, courses: [_course.copyWith(room: 'A')]),
    );
    await store.saveSchedulePreferences(_summer);
    final c = store.schedule!.courses.single;
    await store.saveEdits(
      store.edits.move(c, 3, c.copyWith(day: 4, weeks: [2])),
    );
    await worker.saveSchedule(_data(_spring, 3));
    await store.reloadCaches();
    expect(store.schedule!.semester, _spring);
    expect(store.changeHistory, isEmpty);
    expect(store.canUndoScheduleEdit, isFalse);
    final published = widgets.snapshots.length;
    final archive = store.scheduleArchives.single;
    expect(archive.semester, _fall);
    expect(archive.semesterStart, DateTime(2025, 9, 1));
    expect(archive.changes.single.changes.single.after!.room, 'A');
    expect(archive.schedule.coursesFor(week: 2).single.day, 4);
    expect(archive.schedule.coursesFor(week: 3), isEmpty);
    final raw = jsonDecode(prefs.getString(store.scheduleArchivesKey)!);
    final reloaded = ScheduleArchive.fromJson(raw[_fall]);
    expect(reloaded.schedule.courses.first.timeRange, '08:00-09:35');
    expect(reloaded.original.courses.single.timeRange, '08:00-09:40');
    expect(widgets.snapshots, hasLength(published));
    expect(widgets.snapshots.last['semester'], _spring);
    expect(store.scheduleArchivesKey, isNot(contains('synthetic-a')));
    await store.updateAccount('synthetic-b');
    expect(store.scheduleArchives, isEmpty);
    expect(store.schedulePreferences.mode, BellMode.school);
    await store.saveSchedule(_data(_fall, 4));
    expect(store.edits.isEmpty, isTrue);
    await store.updateAccount('synthetic-a');
    expect(store.scheduleArchives.map((a) => a.semester), [_spring, _fall]);
    await store.saveSchedule(_data(_fall, 5));
    expect(store.scheduleArchives.single.semester, _spring);
    expect(store.semesterStart, DateTime(2025, 9, 1));
    expect(store.schedule!.coursesFor(week: 2).single.day, 4);
    expect(store.changeHistory, hasLength(1));
  });

  test('组件使用作息合并后的跨节时间，手填时间保留，重载和切回教务均不产生变动', () async {
    await store.saveEdits(
      store.edits
          .add(
            _course.copyWith(
              name: '跨节',
              sections: [1, 2, 3, 4],
              timeRange: '08:00-11:40',
            ),
          )
          .add(_course.copyWith(name: '手填', timeRange: '07:20-07:50')),
    );
    await store.saveSchedulePreferences(_summer);
    final snapshot = widgets.snapshots.last['courses'] as List;
    expect(snapshot.first['startTime'], '08:00');
    expect(snapshot[1]['endTime'], '11:25');
    expect(snapshot.last['startTime'], '07:20');
    expect(store.originalSchedule!.slots.first.timeRange, '08:00-09:40');
    await prefs.setString(
      store.schedulePreferencesKey,
      jsonEncode({..._summer.toJson(), 'mode': 'winter'}),
    );
    await store.reloadCaches(publish: true);
    expect(store.schedule!.courses[1].timeRange, '08:00-11:25');
    expect(store.schedulePreferences.teacher, isTrue);
    expect(store.schedulePreferences.weekends, isFalse);
    expect(store.schedulePreferences.opacity, .5);
    await store.saveSchedulePreferences(const SchedulePreferences());
    expect(store.schedule!.courses.first.timeRange, '08:00-09:35');
    expect(store.changeHistory, isEmpty);
    expect(
      SchedulePreferences.ordered(['08:00-10:10', '10:00-12:00']),
      isFalse,
    );
    expect(SchedulePreferences.ordered(['25:00-25:10']), isFalse);
    expect(SchedulePreferences.ordered(['08:00-08:00']), isFalse);
  });

  test('冲突比较实际周次、节次和时间，忽略停课、相邻时间和原有重叠', () async {
    for (final c in [
      _course.copyWith(weeks: [2]),
      _course.copyWith(day: 2),
      _course.copyWith(flag: '停课'),
      _course.copyWith(sections: [3, 4], timeRange: '09:40-10:40'),
    ]) {
      expect(store.conflictsFor(store.edits.add(c)), isEmpty);
    }
    final extra = _course.copyWith(
      name: '选修课',
      weeks: [],
      sections: [3, 4],
      timeRange: '09:00-10:00',
    );
    final edits = store.edits.add(extra);
    expect(store.conflictsFor(edits).single, contains('1、3'));
    await store.saveEdits(edits);
    expect(
      store.conflictsFor(store.edits.add(_course.copyWith(day: 2))),
      isEmpty,
    );
    await store.undoScheduleEdit();
    expect(store.canUndoScheduleEdit, isFalse);
    expect(store.schedule!.courses, hasLength(1));
    final c = store.schedule!.courses.single;
    expect(
      store.conflictsFor(store.edits.move(c, 1, c.copyWith(weeks: [3]))),
      isNotEmpty,
    );
  });

  test('拖动保留节数，超出末节时拒绝，撤销还原本次且保留之前修改', () async {
    await store.saveEdits(
      store.edits.add(_course.copyWith(name: '阅读', day: 4)),
    );
    final c = store.schedule!.courses.first;
    final moved = dragScheduleCourse(
      c,
      week: 1,
      day: 2,
      row: 1,
      slots: _slots,
    )!;
    expect(moved.sections, [3, 4]);
    expect(moved.timeRange, '10:00-11:40');
    expect(
      dragScheduleCourse(
        c.copyWith(sections: [1, 2, 3, 4]),
        week: 1,
        day: 2,
        row: 1,
        slots: _slots,
      ),
      isNull,
    );
    await store.saveEdits(store.edits.move(c, 1, moved));
    expect(store.schedule!.coursesFor(week: 1, day: 2).single.movedFromWeek, 1);
    expect(store.schedule!.coursesFor(week: 3, day: 1).single.name, c.name);
    await store.undoScheduleEdit();
    expect(store.schedule!.coursesFor(week: 1, day: 1).single.name, c.name);
    expect(store.schedule!.courses.last.name, '阅读');
    await store.undoScheduleEdit();
    expect(store.edits.isEmpty, isTrue);
    expect(prefs.containsKey(store.scheduleEditsKey), isFalse);
  });

  test('周起始日、圆角、间距和卡片补充信息有默认值；支持外观偏好持久化并兼容旧数据', () async {
    const sunday = SchedulePreferences(
      weekStart: WeekStart.sunday,
      weekends: false,
      opacity: .7,
      radius: 20,
      gap: 5,
      showTime: true,
      showPeriod: true,
      showWeeks: true,
    );
    expect(const SchedulePreferences().weekStart, WeekStart.monday);
    expect(const SchedulePreferences().radius, 12);
    expect(const SchedulePreferences().gap, 3);
    expect(const SchedulePreferences().showTime, isFalse);
    expect(const SchedulePreferences().showPeriod, isFalse);
    expect(const SchedulePreferences().showWeeks, isFalse);
    expect(
      SchedulePreferences.fromJson(
        {...sunday.toJson()}
          ..remove('weekStart')
          ..remove('radius')
          ..remove('gap')
          ..remove('showTime')
          ..remove('showPeriod')
          ..remove('showWeeks'),
      ).weekStart,
      WeekStart.monday,
    );
    expect(
      SchedulePreferences.fromJson({...sunday.toJson()}..remove('radius'))
          .radius,
      12,
    );
    expect(
      SchedulePreferences.fromJson({...sunday.toJson()}..remove('gap')).gap,
      3,
    );
    expect(
      SchedulePreferences.fromJson({...sunday.toJson()}..remove('showTime'))
          .showTime,
      isFalse,
    );
    expect(
      SchedulePreferences.fromJson({...sunday.toJson()}..remove('showPeriod'))
          .showPeriod,
      isFalse,
    );
    expect(
      SchedulePreferences.fromJson({...sunday.toJson()}..remove('showWeeks'))
          .showWeeks,
      isFalse,
    );
    expect(
      SchedulePreferences.fromJson(<String, dynamic>{}).weekStart,
      WeekStart.monday,
    );
    await store.saveSchedulePreferences(sunday);
    expect(store.schedulePreferences.weekStart, WeekStart.sunday);
    expect(
      jsonDecode(prefs.getString(store.schedulePreferencesKey)!),
      allOf(
        containsPair('weekStart', 'sunday'),
        containsPair('radius', 20),
        containsPair('gap', 5),
        containsPair('showTime', true),
        containsPair('showPeriod', true),
        containsPair('showWeeks', true),
      ),
    );
    await store.reloadCaches();
    expect(store.schedulePreferences.weekStart, WeekStart.sunday);
    expect(store.schedulePreferences.radius, 20);
    expect(store.schedulePreferences.gap, 5);
    expect(store.schedulePreferences.showTime, isTrue);
    expect(store.schedulePreferences.showPeriod, isTrue);
    expect(store.schedulePreferences.showWeeks, isTrue);
    expect(store.schedulePreferences.weekends, isFalse);
    await store.saveSchedulePreferences(const SchedulePreferences());
    expect(store.schedulePreferences.weekStart, WeekStart.monday);
    expect(store.schedulePreferences.radius, 12);
    expect(store.schedulePreferences.gap, 3);
    expect(store.schedulePreferences.showTime, isFalse);
    expect(store.schedulePreferences.showPeriod, isFalse);
    expect(store.schedulePreferences.showWeeks, isFalse);
    expect(
      SchedulePreferences.fromJson({...sunday.toJson(), 'radius': 99}).radius,
      24,
    );
    expect(
      SchedulePreferences.fromJson({...sunday.toJson(), 'gap': 99}).gap,
      6,
    );
  });

  test('课程卡片周次标签合并连续周并保留零散周', () {
    const course = Course(
      name: '合成课程',
      day: 1,
      sections: [1, 2],
      weeks: [10, 1, 3, 2, 2],
    );
    expect(course.weekLabel, '第1-3、10周');
    expect(course.copyWith(weeks: [7]).weekLabel, '第7周');
    expect(course.copyWith(weeks: [2, 4, 6]).weekLabel, '第2、4、6周');
  });

  test('课表下拉添加默认开启，旧偏好自动迁移且用户仍可关闭', () {
    const defaults = SchedulePreferences();
    expect(defaults.pullToAdd, isTrue);
    expect(defaults.toJson()['revision'], 4);
    expect(defaults.toJson()['pullToAdd'], isTrue);
    expect(defaults.teacher, isTrue);
    expect(defaults.centerVertical, isTrue);

    // Revision 1 stored the old default `false`; it must not keep the new
    // option switched off after upgrading.
    final legacyFalse = SchedulePreferences.fromJson({
      'revision': 1,
      'pullToAdd': false,
    });
    expect(legacyFalse.pullToAdd, isTrue);
    final legacyMissing = SchedulePreferences.fromJson({'revision': 1});
    expect(legacyMissing.pullToAdd, isTrue);
    expect(SchedulePreferences.fromJson(const {}).pullToAdd, isTrue);

    // An explicit choice in the current revision survives a round trip.
    final optedOut = SchedulePreferences.fromJson({
      ...defaults.toJson(),
      'pullToAdd': false,
    });
    expect(optedOut.pullToAdd, isFalse);
    expect(SchedulePreferences.fromJson(optedOut.toJson()).pullToAdd, isFalse);

    // Revision 4 adopts the vertically centred Shiguang text column for
    // existing profiles, while a later explicit choice is not overwritten.
    final oldLayout = SchedulePreferences.fromJson({
      'revision': 3,
      'centerVertical': false,
    });
    expect(oldLayout.centerVertical, isTrue);
    final optedOutOfCentering = SchedulePreferences.fromJson({
      ...defaults.toJson(),
      'centerVertical': false,
    });
    expect(optedOutOfCentering.centerVertical, isFalse);
    expect(
      SchedulePreferences.fromJson(optedOutOfCentering.toJson()).centerVertical,
      isFalse,
    );
  });

  test('拾光风格外观与非本周课程开关可持久化且旧配置向后兼容', () {
    const custom = SchedulePreferences(
      showNotCurrentWeek: true,
      use24HourTimeline: true,
      hideSectionTime: true,
      hideGridLines: true,
      rowHeight: 74,
      axisWidth: 52,
      headerHeight: 42,
      pageTextColor: 0xff0061a4,
      blockTextColor: 0xff00796b,
      showStartTime: true,
      removeLocationAt: true,
      centerHorizontal: true,
      centerVertical: true,
      borderStyle: CourseBorderStyle.dashed,
      fontScale: 1.15,
      innerPadding: 9,
      lightCourseColors: [
        0xFF9BC7FF,
        0xFF9EE8D0,
        0xFFFFC89A,
        0xFFCFBEFF,
        0xFFFFBDD2,
      ],
      darkCourseColors: [
        0xFF25457A,
        0xFF1D5B50,
        0xFF664020,
        0xFF49336B,
        0xFF63334A,
      ],
    );
    final restored = SchedulePreferences.fromJson(
      Map<String, dynamic>.from(jsonDecode(jsonEncode(custom.toJson()))),
    );
    expect(restored.showNotCurrentWeek, isTrue);
    expect(restored.use24HourTimeline, isTrue);
    expect(restored.hideSectionTime, isTrue);
    expect(restored.hideGridLines, isTrue);
    expect(restored.rowHeight, 74);
    expect(restored.axisWidth, 52);
    expect(restored.headerHeight, 42);
    expect(restored.pageTextColor, 0xff0061a4);
    expect(restored.blockTextColor, 0xff00796b);
    expect(restored.showStartTime, isTrue);
    expect(restored.removeLocationAt, isTrue);
    expect(restored.centerHorizontal, isTrue);
    expect(restored.centerVertical, isTrue);
    expect(restored.borderStyle, CourseBorderStyle.dashed);
    expect(restored.fontScale, 1.15);
    expect(restored.innerPadding, 9);
    expect(restored.lightCourseColors, custom.lightCourseColors);
    expect(restored.darkCourseColors, custom.darkCourseColors);
    final invalidPool = SchedulePreferences.fromJson({
      ...custom.toJson(),
      'lightCourseColors': [1, 2, 3],
      'darkCourseColors': ['bad'],
    });
    expect(invalidPool.lightCourseColors, defaultLightCourseColors);
    expect(invalidPool.darkCourseColors, defaultDarkCourseColors);
    expect(
      custom
          .withBell(mode: BellMode.summer, profiles: const {})
          .lightCourseColors,
      custom.lightCourseColors,
    );

    final legacy = SchedulePreferences.fromJson({'revision': 2});
    expect(legacy.showNotCurrentWeek, isFalse);
    expect(legacy.rowHeight, 54);
    expect(legacy.borderStyle, CourseBorderStyle.none);
    expect(legacy.pageTextColor, isNull);

    final withAlias = const SchedulePreferences().withBell(
      mode: BellMode.summer,
      profiles: const {
        BellMode.summer: {'1': '08:00-08:40'},
      },
      bellAliases: const {
        BellMode.summer: {'1': '晨读'},
      },
    );
    final restoredAlias = SchedulePreferences.fromJson(withAlias.toJson());
    expect(restoredAlias.bellAliases[BellMode.summer]!['1'], '晨读');
    expect(restoredAlias.profiles[BellMode.summer]!['1'], '08:00-08:40');
  });
}
