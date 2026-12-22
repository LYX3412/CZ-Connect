import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:newclass/core/models/course.dart';
import 'package:newclass/core/models/schedule_data.dart';
import 'package:newclass/core/schedule/schedule_preferences.dart';
import 'package:newclass/core/storage/settings_store.dart';
import 'package:newclass/core/widgets/widget_data.dart';
import 'package:newclass/data/schedule_service.dart';
import 'package:newclass/features/schedule/schedule_preferences.dart';
import 'package:newclass/features/schedule/schedule_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

ScheduleData _term(int n) => ScheduleData(
  semester: '2025-2026-$n',
  timeModeId: '',
  weekdays: ScheduleData.weekdayNames,
  slots: ScheduleSlot.fallback,
  courses: const [
    Course(
      name: '课程甲',
      teacher: '测试教师',
      room: '合成教室',
      note: '课前阅读',
      day: 1,
      sections: [1, 2],
      weeks: [1, 2],
    ),
    Course(name: '课程乙', day: 2, sections: [3, 4], weeks: [1]),
    Course(name: '课程丙', day: 6, sections: [3, 4], weeks: [2]),
  ],
  notes: const [],
  fetchedAt: DateTime(2025, 9, n),
);

void main() {
  late SettingsStore store;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = SettingsStore(
      await SharedPreferences.getInstance(),
      FakeCredentialStore()..account = 'mock-account',
    );
    await store.load();
    await store.saveSchedule(_term(1));
    await store.setSemesterStart(DateTime(2025, 9, 1));
  });
  Future<void> pump(
    WidgetTester tester, {
    bool preferences = false,
    bool dark = false,
    int day = 1,
  }) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: store),
          Provider.value(
            value: ScheduleService(
              store: store,
              widgets: WidgetPublisher(enabled: false),
            ),
          ),
        ],
        child: MaterialApp(
          theme: dark ? ThemeData.dark() : null,
          home: preferences
              ? const SchedulePreferencesPage()
              : Scaffold(
                  body: ScheduleScreen(now: () => DateTime(2025, 9, day)),
                ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('历史只读切周不修改当前学期，切号后历史页立即失效', (tester) async {
    await store.saveSchedule(_term(2));
    final current = store.schedule;
    await pump(tester, preferences: true);
    await tester.tap(find.text('2025-2026-1'));
    await tester.pumpAndSettle();
    expect(find.textContaining('只读'), findsOneWidget);
    await tester.tap(find.byTooltip('下一周'));
    await tester.pumpAndSettle();
    expect(find.textContaining('课程丙'), findsOneWidget);
    expect(find.text('学期回顾'), findsOneWidget);
    expect(store.schedule, same(current));
    await store.updateAccount('other-mock');
    await tester.pumpAndSettle();
    expect(find.textContaining('课程丙'), findsNothing);
    expect(find.textContaining('存档已变更'), findsOneWidget);
  });

  testWidgets('作息编辑器按统一时长联动、调整总课数并保存夏季方案', (tester) async {
    await pump(tester, preferences: true);
    final manager = find.text('作息方案管理');
    await tester.ensureVisible(manager);
    await tester.tap(manager);
    await tester.pumpAndSettle();
    final summerCard = find.ancestor(
      of: find.text('夏季'),
      matching: find.byType(Card),
    );
    await tester.scrollUntilVisible(
      find.text('夏季'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(
      find.descendant(of: summerCard, matching: find.text('调整时间')),
    );
    await tester.pumpAndSettle();
    expect(find.text('编辑专属作息'), findsOneWidget);
    expect(find.textContaining('夏季作息 · 修改后自动顺延后续节次'), findsOneWidget);
    expect(find.text('今日总课数'), findsOneWidget);
    expect(find.text('13 节'), findsOneWidget);
    final duration = find.byKey(const ValueKey('bell-uniform-duration'));
    final rest = find.byKey(const ValueKey('bell-uniform-break'));
    expect(tester.widget<TextField>(duration).controller!.text, '45');

    // One edit updates this lesson and both following periods automatically.
    await tester.enterText(rest, '10');
    await tester.pump();
    expect(find.text('08:00 - 08:45'), findsOneWidget);
    expect(find.text('08:55 - 09:40'), findsOneWidget);
    await tester.enterText(duration, '30');
    await tester.pump();
    expect(find.text('08:00 - 08:30'), findsOneWidget);
    expect(find.text('08:40 - 09:10'), findsOneWidget);
    expect(find.text('09:20 - 09:50'), findsOneWidget);

    // The class count can be reduced and added again with the same rhythm.
    await tester.tap(find.byKey(const ValueKey('bell-count-minus')));
    await tester.pump();
    expect(find.text('12 节'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('bell-summer-13'), skipOffstage: false),
      findsNothing,
    );
    await tester.tap(find.byKey(const ValueKey('bell-period-add')));
    await tester.pump();
    expect(find.text('13 节'), findsOneWidget);
    final lastRow = find.byKey(const ValueKey('bell-summer-13'));
    await tester.scrollUntilVisible(
      lastRow,
      240,
      scrollable: find.byType(Scrollable).first,
    );
    expect(lastRow, findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('bell-save')));
    await tester.pumpAndSettle();
    expect(store.schedulePreferences.mode, BellMode.summer);
    expect(
      store.schedulePreferences.profiles[BellMode.summer]!['1'],
      '08:00-08:30',
    );
    expect(
      store.schedulePreferences.profiles[BellMode.summer]!['2'],
      '08:40-09:10',
    );
    expect(
      store.schedulePreferences.profiles[BellMode.summer]!['3'],
      '09:20-09:50',
    );
    expect(store.schedule!.courses.first.timeRange, '');
  });

  testWidgets('单节滚轮编辑自动顺延后续时间并保存作息别名', (tester) async {
    await pump(tester, preferences: true);
    final manager = find.text('作息方案管理');
    await tester.ensureVisible(manager);
    await tester.tap(manager);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('夏季'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    final summerCard = find.ancestor(
      of: find.text('夏季'),
      matching: find.byType(Card),
    );
    await tester.tap(
      find.descendant(of: summerCard, matching: find.text('调整时间')),
    );
    await tester.pumpAndSettle();
    final first = find.byKey(const ValueKey('bell-summer-1'));
    await tester.scrollUntilVisible(
      first,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(first);
    await tester.pumpAndSettle();
    expect(find.text('编辑时间段'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('bell-edit-preview'))).data,
      '08:00 - 08:45',
    );
    await tester.enterText(find.byKey(const ValueKey('bell-alias')), '第一节');
    await tester.drag(
      find.byKey(const ValueKey('bell-wheel-start-hour')),
      const Offset(0, -44),
    );
    await tester.pumpAndSettle();
    await tester.drag(
      find.byKey(const ValueKey('bell-wheel-end-hour')),
      const Offset(0, -44),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('bell-edit-preview'))).data,
      '09:00 - 09:45',
    );
    await tester.tap(find.byKey(const ValueKey('bell-time-save')));
    await tester.pumpAndSettle();
    expect(find.text('第一节'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('bell-save')));
    await tester.pumpAndSettle();
    expect(store.schedulePreferences.mode, BellMode.summer);
    expect(
      store.schedulePreferences.profiles[BellMode.summer]!['1'],
      '09:00-09:45',
    );
    expect(
      store.schedulePreferences.profiles[BellMode.summer]!['2'],
      startsWith('09:'),
    );
    expect(store.schedulePreferences.bellAliases[BellMode.summer]!['1'], '第一节');
    expect(store.schedule!.courses.first.timeRange, '');
  });

  testWidgets('课表一页完整显示七天，左右连续滑动切换上一周和下一周', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pump(tester, day: 5);
    final dates = find.byKey(const ValueKey('week-dates'));
    final bounds = tester.getRect(dates);
    for (final weekday in ['周一', '周二', '周三', '周四', '周五', '周六', '周日']) {
      expect(bounds.contains(tester.getCenter(find.text(weekday))), isTrue);
    }
    expect(find.text('9月1日 – 9月7日'), findsOneWidget);
    final friday = find.descendant(of: dates, matching: find.text('5'));
    final circle = find
        .ancestor(of: friday, matching: find.byType(Container))
        .first;
    expect(
      (tester.widget<Container>(circle).decoration! as BoxDecoration).color,
      Theme.of(tester.element(friday)).colorScheme.primary,
    );
    final pager = find.byKey(const ValueKey('week-pager'));
    final weekOne = tester.getCenter(pager);
    await tester.drag(pager, const Offset(-280, 0));
    await tester.pumpAndSettle();
    expect(find.text('第 2 周'), findsOneWidget);
    expect(find.text('9月8日 – 9月14日'), findsOneWidget);
    expect(find.text('课程甲').hitTestable(), findsOneWidget);
    expect(find.text('课程乙').hitTestable(), findsNothing);
    expect(find.text('课程丙').hitTestable(), findsOneWidget);
    await tester.dragFrom(weekOne, const Offset(280, 0));
    await tester.pumpAndSettle();
    expect(find.text('第 1 周'), findsOneWidget);
    expect(find.text('9月1日 – 9月7日'), findsOneWidget);
    expect(find.text('课程甲').hitTestable(), findsOneWidget);
    expect(find.text('课程乙').hitTestable(), findsOneWidget);
    expect(find.text('课程丙').hitTestable(), findsNothing);
  });

  testWidgets('显示非本周课程开关只补充后续周次，关闭时恢复本周视图', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pump(tester);
    expect(find.text('课程甲').hitTestable(), findsOneWidget);
    expect(find.text('课程乙').hitTestable(), findsOneWidget);
    expect(find.text('课程丙').hitTestable(), findsNothing);

    await store.saveSchedulePreferences(
      const SchedulePreferences(showNotCurrentWeek: true),
    );
    await pump(tester);
    expect(find.text('课程甲').hitTestable(), findsOneWidget);
    expect(find.text('课程丙').hitTestable(), findsOneWidget);

    final pager = find.byKey(const ValueKey('week-pager'));
    await tester.drag(pager, const Offset(-280, 0));
    await tester.pumpAndSettle();
    expect(find.text('课程甲').hitTestable(), findsOneWidget);
    expect(find.text('课程丙').hitTestable(), findsOneWidget);
    // Week 1's course is already finished and is not replayed in week 2.
    expect(find.text('课程乙').hitTestable(), findsNothing);

    await store.saveSchedulePreferences(
      const SchedulePreferences(showNotCurrentWeek: false),
    );
    await pump(tester);
    expect(find.text('课程甲').hitTestable(), findsOneWidget);
    expect(find.text('课程丙').hitTestable(), findsOneWidget);
    expect(find.text('课程乙').hitTestable(), findsNothing);
  });

  testWidgets('课表设置提供外观实时预览和完整的拾光外观控件', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pump(tester, preferences: true);
    expect(
      find.byKey(const ValueKey('schedule-appearance-preview')),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(
      find.text('显示非本周课程'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('显示非本周课程'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('隐藏网格线'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('隐藏网格线'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('拾光颜色池可点按圆形换色并随课表外观保存', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pump(tester, preferences: true);
    final firstLight = find.byKey(const ValueKey('course-pool-light-0'));
    await tester.scrollUntilVisible(
      firstLight,
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(firstLight);
    await tester.pumpAndSettle();
    expect(find.text('浅色模式颜色池 · 颜色 1'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('course-pool-light-0xFFB9E4FF')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(store.schedulePreferences.lightCourseColors.first, 0xFFB9E4FF);
    expect(tester.takeException(), isNull);
  });

  testWidgets('周起始日可保存为周日，周课表按周日到周六重排且保留今天高亮', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pump(tester, preferences: true);
    await tester.ensureVisible(find.text('周日'));
    await tester.tap(find.text('周日'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(store.schedulePreferences.weekStart, WeekStart.sunday);

    await pump(tester, day: 1);
    final dates = find.byKey(const ValueKey('week-dates'));
    final labels = ['周日', '周一', '周二', '周三', '周四', '周五', '周六'];
    for (var i = 1; i < labels.length; i++) {
      expect(
        tester.getCenter(find.text(labels[i - 1])).dx,
        lessThan(tester.getCenter(find.text(labels[i])).dx),
      );
    }
    // 2025-09-01 is Monday; the leading Sunday therefore belongs to August.
    final sunday = find.descendant(of: dates, matching: find.text('31'));
    final monday = find.descendant(of: dates, matching: find.text('1'));
    expect(sunday, findsOneWidget);
    expect(monday, findsOneWidget);
    final circle = find
        .ancestor(of: monday, matching: find.byType(Container))
        .first;
    expect(
      (tester.widget<Container>(circle).decoration! as BoxDecoration).color,
      Theme.of(tester.element(monday)).colorScheme.primary,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('选择周日开头但隐藏周末时仍只显示周一至周五', (tester) async {
    await store.saveSchedulePreferences(
      const SchedulePreferences(weekends: false, weekStart: WeekStart.sunday),
    );
    await pump(tester);
    for (final label in ['周日', '周六']) {
      expect(find.text(label), findsNothing);
    }
    final dates = find.byKey(const ValueKey('week-dates'));
    expect(
      tester.getTopLeft(find.text('周一')).dx,
      lessThan(tester.getTopLeft(find.text('周四')).dx),
    );
    expect(find.descendant(of: dates, matching: find.text('周六')), findsNothing);
  });

  testWidgets('深色窄卡平衡四字课名、保留房号和完整地点语义', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final data = _term(1);
    await store.saveSchedule(
      ScheduleData.fromJson({
        ...data.toJson(),
        'courses': [
          data.courses[0]
              .copyWith(name: '线性代数', room: '教学楼 A302', colorValue: 0xFF135872)
              .toJson(),
          data.courses[1].copyWith(name: '计算机网络实验课程', room: '实验楼 403').toJson(),
        ],
      }),
    );
    await store.saveSchedulePreferences(
      const SchedulePreferences(opacity: .65),
    );
    await pump(tester, dark: true);
    final name = find.text('线性代数');
    final title = tester.widget<Text>(name);
    // Shiguang-style adaptive type may wrap or shrink a title to fit the
    // narrow block, but never spills beyond its own width or three lines.
    expect(tester.getSize(name).width, lessThan(title.style!.fontSize! * 4.3));
    expect(
      tester.getSize(name).height,
      lessThanOrEqualTo(title.style!.fontSize! * 3.9),
    );
    expect(title.maxLines, inInclusiveRange(1, 4));
    expect(title.style!.color, const Color(0xFFBDEEFF));
    expect(tester.widget<Text>(find.text('@A302')).semanticsLabel, '教学楼 A302');
    expect(find.textContaining('403'), findsOneWidget);
    expect(
      tester.widget<Text>(find.text('计算机网络实验课程')).maxLines,
      greaterThanOrEqualTo(3),
    );
    final material = tester.widget<Material>(
      find.ancestor(of: name, matching: find.byType(Material)).first,
    );
    expect(material.color, const Color(0xFF143C4C).withValues(alpha: .65));
    expect(store.schedule!.courses.first.room, '教学楼 A302');
  });

  testWidgets('休息区不新增、不调课，晚休后的落点命中最后一个时段', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 840));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await store.saveSchedulePreferences(
      const SchedulePreferences(teacher: true),
    );
    await pump(tester);
    final x = tester.getCenter(find.text('周三')).dx;
    final lunch = Offset(x, tester.getCenter(find.text('午休')).dy);
    final dinner = Offset(x, tester.getCenter(find.text('晚休')).dy);
    await tester.longPressAt(lunch);
    await tester.pumpAndSettle();
    expect(find.text('添加课程或活动'), findsNothing);
    Future<void> moveTo(Offset target) async {
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('课程甲')),
      );
      await tester.pump(const Duration(milliseconds: 650));
      await gesture.moveTo(target);
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
    }

    await moveTo(dinner);
    expect(find.text('确认单次调课？'), findsNothing);
    expect(store.edits.isEmpty, isTrue);
    await moveTo(dinner + const Offset(0, 17));
    await tester.tap(find.text('确认调课'));
    await tester.pumpAndSettle();
    expect(store.schedule!.coursesFor(week: 1, day: 3).single.sections, [
      10,
      11,
    ]);
    await tester.longPressAt(lunch + const Offset(0, 17));
    await tester.pumpAndSettle();
    expect(find.text('添加课程或活动'), findsOneWidget);
    expect(find.text('第 6 节'), findsNWidgets(2));
  });

  testWidgets('长按调课至已有课程，取消不写，确认后可撤销', (tester) async {
    await pump(tester);
    Future<void> drag() async {
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('课程甲')),
      );
      await tester.pump(const Duration(milliseconds: 650));
      await gesture.moveTo(tester.getCenter(find.text('课程乙')));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.text('课程时间冲突'), findsOneWidget);
    }

    await drag();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(store.edits.isEmpty, isTrue);
    await drag();
    await tester.tap(find.text('仍然保存'));
    await tester.pumpAndSettle();
    expect(store.schedule!.coursesFor(week: 1, day: 2), hasLength(2));
    expect(store.schedule!.coursesFor(week: 2, day: 1), hasLength(1));
    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(store.edits.isEmpty, isTrue);
    expect(find.text('课程甲'), findsOneWidget);
  });

  testWidgets('周末和字段偏好仅影响显示，日期浏览能临时定位到隐藏的周末', (tester) async {
    await store.saveSchedulePreferences(
      const SchedulePreferences(
        weekends: false,
        room: false,
        teacher: true,
        note: false,
      ),
    );
    await pump(tester);
    expect(find.text('周六'), findsNothing);
    expect(find.text('合成教室'), findsNothing);
    expect(find.text('课前阅读'), findsNothing);
    expect(find.text('测试教师'), findsOneWidget);
    await tester.tap(find.byTooltip('按日期浏览'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('13').hitTestable());
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('第 2 周'), findsOneWidget);
    expect(find.text('课程丙'), findsOneWidget);
    expect(store.schedulePreferences.weekends, isFalse);
    expect(store.schedule!.courses.first.room, '合成教室');
  });
  testWidgets('窄屏拖至边缘会自动滚动到屏外日期', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pump(tester);
    final from = tester.getCenter(find.text('课程甲'));
    final gesture = await tester.startGesture(from);
    await tester.pump(const Duration(milliseconds: 650));
    final pane = find.byKey(const ValueKey('week-days'));
    final edge = tester.getRect(pane).right - 6;
    final days = tester.widget<SingleChildScrollView>(pane).controller!;
    expect(days.offset, 0);
    expect(days.position.maxScrollExtent, greaterThan(0));
    await gesture.moveTo(Offset(edge, from.dy));
    for (var i = 0; i < 120 && days.position.extentAfter > 0; i++) {
      await tester.pump(const Duration(milliseconds: 24));
    }
    expect(days.position.extentAfter, 0);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.textContaining('调至 9月7日 周日'), findsOneWidget);
    await tester.tap(find.text('确认调课'));
    await tester.pumpAndSettle();
    expect(store.schedule!.coursesFor(week: 1, day: 7).single.name, '课程甲');
    expect(tester.takeException(), isNull);
  });
  testWidgets('窄屏大字能显示周课表、撤销、教师和自定义作息', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await store.saveSchedulePreferences(
      const SchedulePreferences(teacher: true),
    );
    await store.saveEdits(
      store.edits.hide(store.schedule!.courses.last.editId),
    );
    await pump(tester);
    expect(find.text('测试教师'), findsOneWidget);
    expect(find.byTooltip('撤销上次修改'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await pump(tester, preferences: true);
    final manager = find.text('作息方案管理');
    await tester.ensureVisible(manager);
    await tester.tap(manager);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('冬季'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    final winterCard = find.ancestor(
      of: find.text('冬季'),
      matching: find.byType(Card),
    );
    final winterAdjust = find.descendant(
      of: winterCard,
      matching: find.text('调整时间'),
    );
    await tester.ensureVisible(winterAdjust);
    await tester.pumpAndSettle();
    await tester.tap(winterAdjust);
    await tester.pumpAndSettle();
    expect(find.text('编辑专属作息'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('bell-winter-13')),
      260,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byKey(const ValueKey('bell-winter-13')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
