part of 'schedule_screen.dart';

/// One horizontally swipeable page per teaching week. Swiping past a boundary
/// settles at week 1 or the last configured week instead of leaving the term.
class _WeekGrid extends StatefulWidget {
  const _WeekGrid({
    required this.start,
    required this.week,
    required this.selectedDate,
    required this.slots,
    required this.courses,
    required this.onOpen,
    required this.onWeekChanged,
    required this.now,
  });
  final int week;
  final DateTime? selectedDate;
  final DateTime start;
  final List<ScheduleSlot> slots;
  final List<Course> courses;
  final ValueChanged<Course> onOpen;
  final ValueChanged<int> onWeekChanged;
  final DateTime now;

  @override
  State<_WeekGrid> createState() => _WeekGridState();
}

class _WeekGridState extends State<_WeekGrid> {
  late final PageController _controller;
  late int _shownWeek;

  @override
  void initState() {
    super.initState();
    _shownWeek = widget.week;
    _controller = PageController(initialPage: widget.week - 1);
  }

  @override
  void didUpdateWidget(covariant _WeekGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.week == _shownWeek || !_controller.hasClients) return;
    _shownWeek = widget.week;
    final target = widget.week - 1;
    if ((_controller.page ?? (_controller.initialPage.toDouble())) == target) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients) return;
      if (_controller.page?.round() == target) return;
      _controller.animateToPage(
        target,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<SettingsStore>();
    final count = store.maxWeek;
    final page = (widget.week - 1).clamp(0, math.max(0, count - 1));
    return PageView.builder(
      key: const ValueKey('week-pager'),
      controller: _controller,
      itemCount: count,
      onPageChanged: (index) {
        final week = index + 1;
        _shownWeek = week;
        widget.onWeekChanged(week);
      },
      itemBuilder: (context, index) {
        final week = index + 1;
        final start = widget.start.add(
          Duration(days: (week - widget.week) * 7),
        );
        return _WeekPage(
          key: ValueKey('week-page-$week'),
          start: start,
          week: week,
          selectedDate: index == page ? widget.selectedDate : null,
          slots: widget.slots,
          courses: store.schedule?.coursesFor(week: week) ?? widget.courses,
          onOpen: widget.onOpen,
          now: widget.now,
        );
      },
    );
  }
}

class _WeekPage extends StatefulWidget {
  const _WeekPage({
    super.key,
    required this.start,
    required this.week,
    required this.selectedDate,
    required this.slots,
    required this.courses,
    required this.onOpen,
    required this.now,
  });
  final int week;
  final DateTime? selectedDate;
  final DateTime start;
  final List<ScheduleSlot> slots;
  final List<Course> courses;
  final ValueChanged<Course> onOpen;
  final DateTime now;

  @override
  State<_WeekPage> createState() => _WeekPageState();
}

class _WeekPageState extends State<_WeekPage> {
  final _daysScroll = ScrollController(keepScrollOffset: false);
  final _header = ScrollController(keepScrollOffset: false);
  (DateTime, double, int, int, int)? _positioned;
  final _grid = GlobalKey();
  final _periods = ScrollController(keepScrollOffset: false);
  Timer? _autoScroll;
  Offset? _holdOrigin;

  void _endDrag() {
    _holdOrigin = null;
    _autoScroll?.cancel();
    if (mounted) setState(() => _hover = null);
  }

  void _track(Offset pointer, (int, int)? Function(Offset) cell) {
    // The drag target also receives a move at the initial hold position.
    // Wait for intentional movement before highlighting or scrolling edges.
    if (_holdOrigin case final origin?) {
      if ((pointer - origin).distance <= 12) return;
      _holdOrigin = null;
    }
    _autoScroll?.cancel();
    void highlight() {
      final next = cell(pointer);
      if (_hover != next) setState(() => _hover = next);
    }

    highlight();
    final box = _grid.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final at = box.globalToLocal(pointer);
    double speed(ScrollController controller, double coordinate) {
      final local = coordinate - controller.offset;
      if (local < 30) return -7;
      if (local > controller.position.viewportDimension - 30) return 7;
      return 0;
    }

    final dx = speed(_daysScroll, at.dx), dy = speed(_periods, at.dy);
    if (dx == 0 && dy == 0) return;
    _autoScroll = Timer.periodic(const Duration(milliseconds: 24), (timer) {
      var moved = false;
      for (final (controller, delta) in [(_daysScroll, dx), (_periods, dy)]) {
        if (!controller.hasClients || delta == 0) continue;
        final next = (controller.offset + delta).clamp(
          0.0,
          controller.position.maxScrollExtent,
        );
        if (next == controller.offset) continue;
        controller.jumpTo(next);
        moved = true;
      }
      if (!moved) timer.cancel();
      highlight();
    });
  }

  (int, int)? _hover;

  Future<void> _drop(
    Course course,
    int day,
    int row, {
    required int column,
  }) async {
    final store = context.read<SettingsStore>();
    if (!widget.courses.contains(course)) return;
    if (course.makeupFrom != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('补课请在课表设置的“调休与补课”中修改')));
      return;
    }
    if (store.edits.dayAdjusted(
      store.editingSemesterStart,
      store.maxWeek,
      widget.week,
      day,
    )) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('目标日期已有调休安排，请先撤销调休或选择其他日期')));
      return;
    }
    final series = store.edits.series(store.originalSchedule)[course.editId];
    if (series == null) return;
    final slots = ScheduleSlot.forDisplay(widget.slots);
    var target = dragScheduleCourse(
      course,
      week: widget.week,
      day: day,
      row: row,
      slots: slots,
    );
    if (target == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('目标时段不足，无法容纳这门课')));
      return;
    }
    if (target.startSection == course.startSection) {
      if (day == course.day) return;
      if (target.timeRange == ScheduleSlot.rangeFor(slots, target.sections)) {
        target = target.copyWith(
          timeRange: ScheduleSlot.rangeFor(slots, target.sections),
        );
      }
    }
    final next = store.edits.move(
      series,
      course.movedFromWeek ?? widget.week,
      target,
    );
    // The date comes from the displayed column: in a Monday-first week the
    // Sunday column is the following Sunday, while Sunday-first opens on it.
    final date = widget.start.add(Duration(days: column));
    final time = store.schedulePreferences
        .effectiveCourse(target, store.originalSchedule)
        .timeRange;
    final saved = await saveScheduleEdits(
      context,
      next,
      move:
          '''${course.name}
调至 ${DateFormat('M月d日').format(date)} 周${_days[day - 1]} ${target.periodLabel} $time
仅修改本次课程，其他周次不变。''',
    );
    if (saved && mounted) {
      final expected = store.edits;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('已调课'),
          action: SnackBarAction(
            label: '撤销',
            onPressed: () async {
              if (expected != store.edits) return;
              try {
                await store.undoScheduleEdit();
              } catch (_) {
                if (mounted) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(const SnackBar(content: Text('撤销失败，请重新打开课表')));
                }
              }
            },
          ),
        ),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _daysScroll.addListener(_follow);
  }

  void _follow() {
    if (_header.hasClients && _header.offset != _daysScroll.offset) {
      _header.jumpTo(_daysScroll.offset);
    }
  }

  @override
  void dispose() {
    _autoScroll?.cancel();
    _periods.dispose();
    _daysScroll.dispose();
    _header.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final slots = ScheduleSlot.forDisplay(widget.slots);
    final snapshot = context.watch<SettingsStore>();
    final preferences = snapshot.schedulePreferences;
    final selected = widget.selectedDate;
    final count = preferences.weekends || (selected?.weekday ?? 0) > 5 ? 7 : 5;
    // Hide-weekends keeps the familiar Monday–Friday view even when Sunday is
    // chosen as the first day of a full week.
    final weekdays = count == 7 && preferences.weekStart == WeekStart.sunday
        ? const [7, 1, 2, 3, 4, 5, 6]
        : [for (var weekday = 1; weekday <= count; weekday++) weekday];
    final inThisWeek = DateUtils.isSameDay(
      SemesterCalendar.mondayOf(widget.now),
      widget.start,
    );
    final today = inThisWeek ? weekdays.indexOf(widget.now.weekday) : -1;
    // 「显示非本周课程」 keeps the active week solid and adds upcoming courses
    // from other weeks. Completed weeks are not replayed, matching Shiguang's
    // future-oriented preview. With the switch off the grid is unchanged.
    final allCourses = snapshot.schedule?.courses ?? widget.courses;
    final visibleCourses = preferences.showNotCurrentWeek
        ? allCourses.where(
            (course) =>
                widget.courses.contains(course) ||
                course.weeks.any((week) => week > widget.week),
          )
        : widget.courses;
    final byDay = [
      for (final day in weekdays)
        layoutScheduleDay(
          day,
          visibleCourses.where((course) => course.day == day).toList(),
          slots,
        ),
    ];
    List<String> details(Course course) => [
      if (preferences.teacher && course.teacher.isNotEmpty) course.teacher,
      if (preferences.room && course.room.isNotEmpty) course.room,
      if (preferences.note && course.note.isNotEmpty) course.note,
      if (preferences.showTime && course.timeRange.isNotEmpty) course.timeRange,
      if (preferences.showStartTime && course.timeRange.isNotEmpty)
        course.timeRange.split('-').first.trim(),
      if (preferences.showPeriod && course.periodLabel.isNotEmpty)
        course.periodLabel,
      if (preferences.showWeeks && course.weekLabel.isNotEmpty)
        course.weekLabel,
    ];
    final scale = math.max(
      1.0,
      MediaQuery.textScalerOf(context).scale(12) / 12,
    );
    final axis = preferences.axisWidth * scale.clamp(1.0, 1.7);
    final dark = colors.brightness == Brightness.dark;
    final highlight = colors.primary.withValues(alpha: dark ? .13 : .075);
    final Color? pageInk = preferences.pageTextColor == null
        ? null
        : Color(preferences.pageTextColor!);
    final line = preferences.hideGridLines
        ? Colors.transparent
        : dark
        ? colors.outlineVariant.withValues(alpha: .55)
        : const Color(0xFFE8EEF6);
    return Container(
      margin: const EdgeInsets.fromLTRB(11, 4, 11, 10),
      padding: const EdgeInsets.only(top: 5, right: 3, bottom: 7),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        color: colors.surfaceContainerLowest,
        boxShadow: const [
          BoxShadow(
            color: Color(0x0D203864),
            blurRadius: 18,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxHeight < 150 * scale;
          final headerHeight = math.min(
            (compact
                    ? math.min(preferences.headerHeight, 34.0)
                    : preferences.headerHeight) *
                scale,
            constraints.maxHeight * .5,
          );
          final viewport = constraints.maxWidth - axis;
          final rows = ScheduleRows(
            slots,
            viewport: constraints.maxHeight - headerHeight,
            scale: scale,
            courses: byDay.expand((day) => day),
            detailCount: (course) => details(course).length,
            rowHeight: preferences.rowHeight,
          );
          // Always fit every displayed day into the page. Horizontal drags
          // therefore belong to the week pager, even on a narrow phone with
          // weekends enabled. Concurrent classes share the same column.
          final dayWidth = viewport / count;
          final widths = List<double>.filled(count, dayWidth);
          final starts = <double>[0];
          for (final width in widths) {
            starts.add(starts.last + width);
          }
          final focus = selected != null
              ? weekdays.indexOf(selected.weekday)
              : today < count
              ? today
              : -1;
          final key = (
            widget.start,
            viewport,
            focus,
            Object.hashAll(widths),
            preferences.weekStart.index,
          );
          if (_positioned != key) {
            _positioned = key;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted || !_daysScroll.hasClients || _positioned != key) {
                return;
              }
              // Start on a day boundary and keep today visible even if earlier
              // days expanded to accommodate simultaneous courses.
              var leading = 0;
              while (leading < focus &&
                  starts[focus + 1] - starts[leading] > viewport + .01) {
                leading++;
              }
              final target = starts[leading];
              _daysScroll.jumpTo(
                target.clamp(0.0, _daysScroll.position.maxScrollExtent),
              );
              _follow();
            });
          }
          Widget header(int i) {
            final active = i == focus || i == today;
            final weekday = weekdays[i];
            final day = widget.start.add(
              Duration(days: _weekdayOffset(weekday)),
            );
            final weekdayLabel = '周${_days[weekday - 1]}';
            final dayLabel = '${day.day}';
            final label = '$weekdayLabel $dayLabel日';
            return Semantics(
              label: label,
              button: true,
              selected: active,
              child: ExcludeSemantics(
                child: Container(
                  width: widths[i],
                  height: headerHeight,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: i == focus
                        ? colors.primary.withValues(alpha: dark ? .18 : .09)
                        : null,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(19),
                    ),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: compact
                        ? Text(
                            '$weekdayLabel $dayLabel',
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.15,
                              fontWeight: active
                                  ? FontWeight.w700
                                  : FontWeight.w600,
                              color: active
                                  ? colors.primary
                                  : colors.onSurfaceVariant,
                            ),
                          )
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                weekdayLabel,
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  height: 1.15,
                                  letterSpacing: .4,
                                  fontWeight: active
                                      ? FontWeight.w700
                                      : FontWeight.w600,
                                  color:
                                      pageInk ??
                                      (active
                                          ? colors.primary
                                          : colors.onSurfaceVariant),
                                ),
                              ),
                              const SizedBox(height: 5),
                              Container(
                                alignment: Alignment.center,
                                width: 30 * scale,
                                height: 30 * scale,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: i == today
                                      ? colors.primary
                                      : i == focus
                                      ? colors.primary.withValues(alpha: .1)
                                      : null,
                                  border: active && i != today
                                      ? Border.all(
                                          color: colors.primary.withValues(
                                            alpha: .75,
                                          ),
                                        )
                                      : null,
                                ),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    dayLabel,
                                    style: TextStyle(
                                      color:
                                          pageInk ??
                                          (i == today
                                              ? colors.onPrimary
                                              : colors.onSurface),
                                      fontSize: 16,
                                      height: 1,
                                      fontWeight: FontWeight.w800,
                                      fontFeatures: const [
                                        ui.FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
              ),
            );
          }

          Widget timeCell(int i, ScheduleSlot slot) {
            // 拾光课程表的作息方案：一行就是一节课，左侧只显示节次和起止时间。
            final period = slot.sections.isNotEmpty
                ? '${slot.sections.first}'
                : slot.label;
            final times = slot.timeRange
                .split('-')
                .map((time) => time.trim())
                .where((time) => time.isNotEmpty)
                .toList();
            return Container(
              height: rows.bottoms[i] - rows.tops[i],
              width: axis,
              padding: const EdgeInsets.symmetric(horizontal: 3),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: line, width: .8)),
              ),
              alignment: Alignment.center,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      period,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                        height: 1.15,
                        color: pageInk ?? colors.onSurface,
                        fontFeatures: const [ui.FontFeature.tabularFigures()],
                      ),
                    ),
                    if (times.isNotEmpty && !preferences.hideSectionTime) ...[
                      const SizedBox(height: 4),
                      Text(
                        times.first,
                        style: TextStyle(
                          fontSize: 10,
                          height: 1.25,
                          fontWeight: FontWeight.w500,
                          color: pageInk ?? colors.onSurfaceVariant,
                          fontFeatures: const [ui.FontFeature.tabularFigures()],
                        ),
                      ),
                      if (times.length > 1) ...[
                        const SizedBox(height: 1),
                        Text(
                          times.last,
                          style: TextStyle(
                            fontSize: 10,
                            height: 1.25,
                            fontWeight: FontWeight.w500,
                            color: pageInk ?? colors.onSurfaceVariant,
                            fontFeatures: const [
                              ui.FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            );
          }

          (int, int)? cell(Offset global) {
            final box = _grid.currentContext?.findRenderObject() as RenderBox?;
            if (box == null) return null;
            final local = box.globalToLocal(global);
            final day = starts.indexWhere((x) => x > local.dx);
            final index = rows.rowAt(local.dy);
            return day > 0 && index != null ? (day, index) : null;
          }

          final cells = Stack(
            children: [
              for (var i = 0; i < count; i++)
                Positioned(
                  left: starts[i],
                  top: 0,
                  bottom: 0,
                  width: widths[i],
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onLongPressStart: (details) {
                      final index = rows.rowAt(details.localPosition.dy);
                      if (index == null) return;
                      final start =
                          context.read<SettingsStore>().semesterStart ??
                          widget.start;
                      openScheduleEditor(
                        context,
                        week: SemesterCalendar.weekForDate(widget.start, start),
                        day: weekdays[i],
                        slot: slots[index],
                      );
                    },
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: i == focus ? highlight : null,
                        border: i == 0
                            ? null
                            : Border(left: BorderSide(color: line, width: .7)),
                      ),
                    ),
                  ),
                ),
              for (var i = 0; i < slots.length; i++)
                Positioned(
                  top: rows.tops[i],
                  left: 0,
                  right: 0,
                  child: IgnorePointer(
                    child: SizedBox(height: .8, child: ColoredBox(color: line)),
                  ),
                ),
              for (var i = 0; i < count; i++)
                for (final item in byDay[i])
                  Positioned(
                    left:
                        starts[i] +
                        scheduleCourseLeft(
                          day: 1,
                          dayWidth: widths[i],
                          column: item.column,
                          columns: item.columns,
                          margin: preferences.gap,
                        ),
                    top: rows.tops[item.start] + preferences.gap,
                    width: widths[i] / item.columns - preferences.gap * 2,
                    height:
                        rows.bottoms[item.end] -
                        rows.tops[item.start] -
                        preferences.gap * 2,
                    child: _CourseBlock(
                      course: item.course,
                      details: details(item.course),
                      onHold: (origin) => _holdOrigin = origin,
                      onTap: () => widget.onOpen(item.course),
                    ),
                  ),
              if (_hover case (final day, final index)
                  when day <= count && index < slots.length)
                Positioned(
                  left: starts[day - 1],
                  top: rows.tops[index],
                  width: widths[day - 1],
                  height: rows.bottoms[index] - rows.tops[index],
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.primary.withValues(alpha: .14),
                        border: Border.all(color: colors.primary, width: 2),
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ),
            ],
          );

          final days = Scrollbar(
            controller: _daysScroll,
            child: SingleChildScrollView(
              key: const ValueKey('week-days'),
              controller: _daysScroll,
              scrollDirection: Axis.horizontal,
              // The week pager owns horizontal gestures on every day.
              physics: const NeverScrollableScrollPhysics(),
              child: SizedBox(
                width: starts.last,
                height: rows.height,
                key: _grid,
                child: DragTarget<Course>(
                  onWillAcceptWithDetails: (d) =>
                      widget.courses.contains(d.data),
                  onMove: (d) => _track(d.offset, cell),
                  onLeave: (_) => _endDrag(),
                  onAcceptWithDetails: (d) {
                    final held = _holdOrigin != null;
                    _endDrag();
                    if (held) {
                      _courseMenu(context, d.data, widget.week);
                      return;
                    }
                    if (cell(d.offset) case (final day, final index)) {
                      assert(day >= 1 && day <= count);
                      _drop(d.data, weekdays[day - 1], index, column: day - 1);
                    }
                  },
                  builder: (context, candidates, rejected) => cells,
                ),
              ),
            ),
          );

          return Column(
            children: [
              SizedBox(
                height: headerHeight,
                child: Row(
                  children: [
                    SizedBox(
                      width: axis,
                      child: Center(
                        child: Text(
                          '${widget.start.add(Duration(days: _weekdayOffset(weekdays.first))).month}月',
                          style: TextStyle(
                            fontSize: 11,
                            color: pageInk ?? colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        key: const ValueKey('week-dates'),
                        controller: _header,
                        scrollDirection: Axis.horizontal,
                        physics: const NeverScrollableScrollPhysics(),
                        child: Row(
                          children: [for (var i = 0; i < count; i++) header(i)],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  controller: _periods,
                  physics: const AlwaysScrollableScrollPhysics(),
                  child: Stack(
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: axis,
                            child: Column(
                              children: [
                                for (final (i, slot) in slots.indexed) ...[
                                  if (rows.breaks.containsKey(i))
                                    SizedBox(height: rows.breakHeight),
                                  timeCell(i, slot),
                                ],
                              ],
                            ),
                          ),
                          Expanded(child: days),
                        ],
                      ),
                      for (final entry in rows.breaks.entries)
                        Positioned(
                          top: rows.tops[entry.key] - rows.breakHeight,
                          left: 5,
                          right: 2,
                          height: rows.breakHeight,
                          child: IgnorePointer(
                            child: Container(
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: dark
                                    ? colors.surfaceContainer
                                    : const Color(0xFFF6F8FC),
                                borderRadius: BorderRadius.circular(7),
                              ),
                              child: Text(
                                entry.value,
                                style: TextStyle(
                                  fontSize: 11,
                                  letterSpacing: 4,
                                  color: pageInk ?? colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _CourseBlock extends StatelessWidget {
  const _CourseBlock({
    required this.course,
    required this.onTap,
    required this.onHold,
    required this.details,
  });
  final ValueChanged<Offset> onHold;
  final List<String> details;
  final Course course;
  final VoidCallback onTap;

  static final _roomNumber = RegExp(r'([a-zA-Z]*\d+[a-zA-Z0-9-]*)室?$');

  // Keep the room readable like 拾光's `@教室` line, while the full room name
  // stays available to accessibility, editing and exports.
  String _roomLabel(String room, {bool removeAt = false}) {
    final compact = room.replaceAll(RegExp(r'\s+'), '');
    final match = _roomNumber.firstMatch(compact);
    final prefix = removeAt ? '' : '@';
    if (match == null) return '$prefix$room';
    final building = compact.substring(0, match.start);
    if (building == '教学楼' || building == '教室') {
      return '$prefix${match[1]}';
    }
    final short = '${building.replaceFirst(RegExp(r'楼$'), '')}${match[1]}';
    return '$prefix$short';
  }

  @override
  Widget build(BuildContext context) {
    final tone = _courseColors(context, course);
    final prefs = context.watch<SettingsStore>().schedulePreferences;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(prefs.radius),
      side: prefs.borderStyle == CourseBorderStyle.solid
          ? BorderSide(color: tone.ink.withValues(alpha: .52), width: 1.15)
          : BorderSide.none,
    );
    final surface = Material(
      color: tone.paper.withValues(alpha: prefs.opacity),
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: LayoutBuilder(
          builder: (context, bounds) {
            final scaler = MediaQuery.textScalerOf(context);
            final name = '${course.flag == 'P' ? '调 · ' : ''}${course.name}';
            final insetX = math.min(prefs.innerPadding, bounds.maxWidth * .24);
            final insetY = math.min(prefs.innerPadding, bounds.maxHeight * .14);
            final ink = prefs.blockTextColor == null
                ? tone.ink
                : Color(prefs.blockTextColor!);
            // Overlapping courses can share a very narrow column on compact
            // phones. Never let padding turn the text width negative.
            final available = math.max(0.0, bounds.maxWidth - insetX * 2);
            final roomLabel = _roomLabel(
              course.room,
              removeAt: prefs.removeLocationAt,
            );
            final metadata = [
              for (final detail in details)
                if (prefs.room &&
                    course.room.isNotEmpty &&
                    detail == course.room)
                  roomLabel
                else
                  detail,
            ];
            final direction = Directionality.of(context);
            final baseStyle = DefaultTextStyle.of(context).style;
            // 拾光课程表 uses one left-aligned text column: bold title first,
            // followed by the teacher and 「@教室」 at a smaller size. There is
            // no decorative bar because it steals height from short blocks.
            //
            // Measure the *complete* title and every metadata line at the
            // actual block width, then choose one shared scale for the whole
            // column. This keeps long room names (e.g. PLC实训室1（7S306）)
            // readable over several lines instead of cutting them off, while
            // one-period blocks still scale down enough to fit their height.
            final verticalSpace = math.max(0.0, bounds.maxHeight - insetY * 2);
            final titleBase = 13.8 * prefs.fontScale;
            final detailBase = 10.2 * prefs.fontScale;
            late double contentUnit;
            late TextStyle fittedTitleStyle;
            late List<TextStyle> fittedDetailStyles;
            late double titleHeightUsed;
            late List<double> detailHeightsUsed;
            late double titleGap;
            late double detailGap;
            var fitted = false;

            void measureAt(double unit, {int? titleLineLimit}) {
              fittedTitleStyle = TextStyle(
                color: ink,
                fontSize: titleBase * unit,
                height: 1.16,
                letterSpacing: .05,
                fontWeight: FontWeight.w700,
              );
              fittedDetailStyles = [
                for (final _ in metadata)
                  TextStyle(
                    color: ink,
                    fontSize: detailBase * unit,
                    height: 1.14,
                    fontWeight: FontWeight.w500,
                    fontFeatures: const [ui.FontFeature.tabularFigures()],
                  ),
              ];
              final titlePainter = TextPainter(
                text: TextSpan(
                  text: name,
                  style: baseStyle.merge(fittedTitleStyle),
                ),
                textDirection: direction,
                textScaler: scaler,
                maxLines: titleLineLimit,
              )..layout(maxWidth: available);
              titleHeightUsed = titlePainter.height;
              titleGap = metadata.isEmpty ? 0 : 2.2 * unit;
              detailGap = 1.2 * unit;
              detailHeightsUsed = [];
              for (var i = 0; i < metadata.length; i++) {
                final painter = TextPainter(
                  text: TextSpan(
                    text: metadata[i],
                    style: baseStyle.merge(fittedDetailStyles[i]),
                  ),
                  textDirection: direction,
                  textScaler: scaler,
                )..layout(maxWidth: available);
                detailHeightsUsed.add(painter.height);
              }
              final total =
                  titleHeightUsed +
                  titleGap +
                  detailHeightsUsed.fold<double>(0, (a, b) => a + b) +
                  math.max(0, metadata.length - 1) * detailGap;
              fitted = total <= verticalSpace + .05;
            }

            contentUnit = 1;
            for (var unit = 1.0; unit >= .36; unit -= .025) {
              measureAt(unit);
              if (fitted) {
                contentUnit = unit;
                break;
              }
            }
            if (!fitted) {
              // Pathological case: a very narrow overlap or a single-period
              // block with every optional detail enabled. Preserve the title
              // first and ellipsize the overflowing metadata as a last resort.
              contentUnit = .36;
              final lines = math.max(
                1,
                ((verticalSpace - titleGap) / (titleBase * contentUnit * 1.16))
                    .floor(),
              );
              measureAt(contentUnit, titleLineLimit: lines);
              var remaining = math.max(
                0.0,
                verticalSpace - titleHeightUsed - titleGap,
              );
              for (var i = 0; i < detailHeightsUsed.length; i++) {
                if (detailHeightsUsed[i] + (i == 0 ? 0 : detailGap) >
                    remaining) {
                  detailHeightsUsed[i] = math.max(
                    0.0,
                    remaining - (i == 0 ? 0 : detailGap),
                  );
                  remaining = 0;
                } else {
                  remaining -= detailHeightsUsed[i] + (i == 0 ? 0 : detailGap);
                }
              }
            }

            // Avoid ragged titles such as 「程序设 / 计」 or
            // 「高等数 / 学 /（上）」. When the largest fitting size leaves a
            // single-character orphan, step the title size down until it
            // either keeps all lines comfortably filled or naturally takes
            // fewer lines. Metadata keeps the already fitted size.
            final fittedTitleSize = fittedTitleStyle.fontSize!;
            var balancedTitleSize = fittedTitleSize;
            for (
              var size = fittedTitleSize;
              size >= math.max(9.5, fittedTitleSize * .68);
              size -= .1
            ) {
              final probe = fittedTitleStyle.copyWith(fontSize: size);
              final painter = TextPainter(
                text: TextSpan(text: name, style: baseStyle.merge(probe)),
                textDirection: direction,
                textScaler: scaler,
              )..layout(maxWidth: available);
              final metrics = painter.computeLineMetrics();
              if (metrics.length <= 1 ||
                  metrics.every((line) => line.width >= available * .38) ||
                  painter.height <= fittedTitleSize * 1.16) {
                balancedTitleSize = size;
                break;
              }
            }
            fittedTitleStyle = fittedTitleStyle.copyWith(
              fontSize: balancedTitleSize,
            );
            final settledTitlePainter = TextPainter(
              text: TextSpan(
                text: name,
                style: baseStyle.merge(fittedTitleStyle),
              ),
              textDirection: direction,
              textScaler: scaler,
            )..layout(maxWidth: available);
            titleHeightUsed = math.min(
              titleHeightUsed,
              settledTitlePainter.height,
            );

            final detailWidgets = <Widget>[];
            for (var i = 0; i < metadata.length; i++) {
              if (detailHeightsUsed[i] <= .1) continue;
              if (i > 0 && detailWidgets.isNotEmpty) {
                detailWidgets.add(SizedBox(height: detailGap));
              }
              // A clipped fallback (if any) gets a single line rather than a
              // fractional box height which would throw a layout assertion.
              final height = detailHeightsUsed[i];
              final style = fittedDetailStyles[i];
              final painter = TextPainter(
                text: TextSpan(
                  text: metadata[i],
                  style: baseStyle.merge(style),
                ),
                textDirection: direction,
                textScaler: scaler,
              )..layout(maxWidth: available);
              final naturalHeight = painter.height;
              final naturalLines = math.max(
                1,
                (naturalHeight / (style.fontSize! * style.height!)).round(),
              );
              detailWidgets.add(
                SizedBox(
                  height: math.min(height, naturalHeight),
                  child: OverflowBox(
                    alignment: Alignment.topLeft,
                    maxHeight: naturalHeight,
                    child: Text(
                      metadata[i],
                      maxLines: naturalLines,
                      softWrap: true,
                      textAlign: prefs.centerHorizontal
                          ? TextAlign.center
                          : TextAlign.start,
                      style: style,
                      semanticsLabel: metadata[i] == roomLabel
                          ? course.room
                          : null,
                    ),
                  ),
                ),
              );
            }
            final titlePainter = TextPainter(
              text: TextSpan(
                text: name,
                style: baseStyle.merge(fittedTitleStyle),
              ),
              textDirection: direction,
              textScaler: scaler,
            )..layout(maxWidth: available);
            final titleLines = math.max(
              1,
              (titlePainter.height /
                      (fittedTitleStyle.fontSize! * fittedTitleStyle.height!))
                  .round(),
            );
            final content = SizedBox(
              height: verticalSpace,
              child: Align(
                alignment: prefs.centerVertical
                    ? Alignment.centerLeft
                    : Alignment.topLeft,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: prefs.centerHorizontal
                      ? CrossAxisAlignment.center
                      : CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: titleLines,
                      softWrap: true,
                      textAlign: prefs.centerHorizontal
                          ? TextAlign.center
                          : TextAlign.start,
                      style: fittedTitleStyle,
                    ),
                    if (detailWidgets.isNotEmpty) SizedBox(height: titleGap),
                    ...detailWidgets,
                  ],
                ),
              ),
            );
            final paddedContent = Padding(
              padding: EdgeInsets.fromLTRB(insetX, insetY, insetX, insetY),
              child: content,
            );
            return Align(alignment: Alignment.topLeft, child: paddedContent);
          },
        ),
      ),
    );
    final block = prefs.borderStyle == CourseBorderStyle.dashed
        ? CustomPaint(
            foregroundPainter: _DashedRRectPainter(
              color: tone.ink.withValues(alpha: .52),
              radius: prefs.radius,
            ),
            child: surface,
          )
        : surface;
    return LongPressDraggable<Course>(
      data: course,
      maxSimultaneousDrags: 1,
      hapticFeedbackOnStart: false,
      onDragStarted: AppHaptics.tap,
      dragAnchorStrategy: (draggable, context, position) {
        onHold(position);
        return Offset.zero;
      },
      feedback: Transform.translate(
        offset: const Offset(-54, -60),
        child: Material(
          color: tone.paper,
          elevation: 5,
          borderRadius: BorderRadius.circular(prefs.radius),
          child: SizedBox(
            width: 108,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Text(
                course.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: tone.ink, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ),
      ),
      childWhenDragging: Opacity(opacity: .35, child: block),
      child: block,
    );
  }
}

/// Lightweight dashed outline for the «虚线» course-block border option.
/// Path metrics keep the corners smooth and the dash length consistent at
/// every radius and block size.
class _DashedRRectPainter extends CustomPainter {
  const _DashedRRectPainter({required this.color, required this.radius});
  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
      );
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.15
      ..strokeCap = StrokeCap.round;
    for (final metric in path.computeMetrics()) {
      for (var distance = 0.0; distance < metric.length; distance += 6) {
        canvas.drawPath(
          metric.extractPath(distance, math.min(distance + 3.2, metric.length)),
          stroke,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRRectPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}
