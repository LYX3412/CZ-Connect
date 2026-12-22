import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../data/electricity_service.dart';
import '../../core/models/course.dart';
import '../../core/models/schedule_data.dart';
import '../../core/schedule/schedule_preferences.dart'
    show CourseBorderStyle, WeekStart;
import '../../core/schedule/today_agenda.dart';
import '../../core/storage/settings_store.dart';
import '../../core/ui/app_ui.dart';
import '../../core/ui/clocktower_art.dart';
import '../briefing/briefing.dart';
import '../calendar/campus_calendar.dart';
import '../campus/campus_map.dart';
import '../search/global_search.dart';
import '../tasks/tasks.dart';
import '../weather/campus_weather.dart';
import '../weather/weather_service.dart';
import 'campus_cat.dart';
import 'cat_profile.dart';
import 'home_layout.dart';
import 'schedule_preferences.dart' show pickScheduleDate;
import 'schedule_layout.dart'
    show dragScheduleCourse, ScheduleRows, scheduleCourseAccent;
import 'schedule_tools.dart';
import 'shiguang_adapter_page.dart';

part 'week_grid.dart';
part 'day_agenda.dart';
part 'course_sheets.dart';

double scheduleCourseLeft({
  required int day,
  required double dayWidth,
  required int column,
  required int columns,
  double margin = 2,
}) => (day - 1) * dayWidth + column * (dayWidth / columns) + margin;

class ScheduleScreen extends StatefulWidget {
  const ScheduleScreen({
    super.key,
    this.showToday = false,
    this.active = true,
    this.onPower,
    this.onPickup,
    this.now = DateTime.now,
  });

  final bool showToday;
  final bool active;
  final VoidCallback? onPower;
  final VoidCallback? onPickup;
  final DateTime Function() now;

  @override
  State<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends State<ScheduleScreen>
    with WidgetsBindingObserver {
  late final SettingsStore _store;
  Timer? _clock;
  late DateTime _previous;
  int _week = 1;
  DateTime? _selectedDate;
  bool _refreshingToday = false;
  bool get _showToday => widget.showToday;

  DateTime? _lastStart;
  ScheduleData? _lastSchedule;

  @override
  void initState() {
    super.initState();
    _store = context.read<SettingsStore>();
    _previous = widget.now();
    _week = _store.currentWeek(_previous);
    _lastStart = _store.semesterStart;
    _lastSchedule = _store.schedule;
    _store.addListener(_onStoreChanged);
    WidgetsBinding.instance.addObserver(this);
    _scheduleTick(_previous);
  }

  void _scheduleTick(DateTime now) {
    _clock?.cancel();
    final elapsed = Duration(
      seconds: now.second,
      milliseconds: now.millisecond,
    );
    _clock = Timer(const Duration(minutes: 1) - elapsed, _refreshClock);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshClock();
    } else if (state == AppLifecycleState.paused) {
      _clock?.cancel();
    }
  }

  void _refreshClock() {
    final now = widget.now();
    _scheduleTick(now);
    if (_showToday || !DateUtils.isSameDay(_previous, now)) {
      setState(() {
        if (_week == _store.currentWeek(_previous)) {
          _week = _store.currentWeek(now);
        }
      });
    }
    _previous = now;
  }

  void _onStoreChanged() {
    if (!mounted) return;
    if (_lastStart == _store.semesterStart &&
        _lastSchedule == _store.schedule) {
      return;
    }
    // A silent refresh can finish after resume while browsing another week.
    final keepSelection =
        _lastSchedule != null &&
        _lastSchedule!.semester == _store.schedule?.semester &&
        _lastStart == _store.semesterStart &&
        _week <= _store.maxWeek &&
        _week != _store.currentWeek(_previous);
    setState(() {
      _lastStart = _store.semesterStart;
      _lastSchedule = _store.schedule;
      _previous = widget.now();
      if (!keepSelection) {
        _week = _store.currentWeek(_previous);
        if (_selectedDate != null &&
            SemesterCalendar.mondayOf(_selectedDate!) !=
                _weekStart(_previous)) {
          _selectedDate = null;
        }
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _store.removeListener(_onStoreChanged);
    _clock?.cancel();
    super.dispose();
  }

  List<ScheduleSlot> get _slots {
    final slots = _store.schedule?.slots ?? const <ScheduleSlot>[];
    return ScheduleSlot.forDisplay(slots);
  }

  List<Course> get _weekCourses =>
      _store.schedule?.coursesFor(week: _week) ?? const <Course>[];

  DateTime _weekStart(DateTime now) {
    final start = _store.semesterStart;
    if (_store.schedule == null || start == null) {
      final monday = SemesterCalendar.mondayOf(now);
      return monday.add(Duration(days: (_week - 1) * 7));
    }
    return SemesterCalendar.startOfWeek(start, _week);
  }

  Future<void> _openAcademicImport() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const ShiguangAdapterPage()),
    );
    if (!mounted) return;
    // A successful adapter commit refreshes the displayed week through the
    // SettingsStore listener above; no legacy CAPTCHA login is attempted.
  }

  /// Today's pull gesture refreshes live data rather than replacing the
  /// user's timetable from the academic system.
  Future<void> _refreshTodayData() async {
    if (_refreshingToday) return;
    setState(() => _refreshingToday = true);
    var weatherOk = false;
    var electricityOk = false;
    String? warning;
    ElectricityService? electricity;
    try {
      electricity = context.read<ElectricityService>();
    } catch (_) {
      // A standalone timetable preview may not mount the electricity service.
    }
    try {
      await WeatherService.shared.update(DateTime.now(), force: true);
      weatherOk = true;
    } catch (_) {
      warning = '天气刷新失败，请稍后重试';
    }
    if (_store.roomNo.trim().isNotEmpty && electricity != null) {
      try {
        await electricity.refresh();
        electricityOk = true;
      } on ElectricityCooldownException catch (error) {
        warning = error.message;
      } catch (_) {
        warning ??= '宿舍电量刷新失败，请稍后重试';
      }
    }
    if (mounted) {
      setState(() => _refreshingToday = false);
      if (warning != null) {
        _snack(warning);
      } else if (weatherOk || electricityOk) {
        _snack(_store.roomNo.trim().isEmpty ? '天气已刷新' : '天气和宿舍电量已刷新');
      }
    }
  }

  Future<void> _handlePull() async {
    if (_showToday) return _refreshTodayData();
    if (!_store.schedulePreferences.pullToAdd) return;
    final now = widget.now();
    final day = _selectedDate?.weekday ?? now.weekday;
    await openScheduleEditor(context, week: _week, day: day);
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  void _shiftWeek(int delta) {
    final max = _store.maxWeek;
    final next = (_week + delta).clamp(1, max);
    if (next != _week) {
      setState(() {
        _week = next;
        _selectedDate = null;
      });
    }
  }

  Future<void> _pickWeek() async {
    final selected = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      sheetAnimationStyle: _sheetMotion(context),
      builder: (_) => _WeekPicker(
        week: _week,
        currentWeek: () => _store.currentWeek(widget.now()),
        count: _store.maxWeek,
      ),
    );
    if (mounted && selected != null) {
      setState(() {
        _week = selected.clamp(1, _store.maxWeek);
        _selectedDate = null;
      });
    }
  }

  Future<void> _pickDate() async {
    final start = _store.semesterStart;
    if (start == null) return;
    final now = widget.now();
    final monday = _weekStart(now);
    final initial =
        _selectedDate ??
        (SemesterCalendar.mondayOf(now) == monday ? now : monday);
    final date = await pickScheduleDate(
      context,
      start,
      _store.maxWeek,
      initial,
    );
    if (mounted && date != null && start == _store.semesterStart) {
      setState(() {
        _week = SemesterCalendar.weekForDate(
          date,
          start,
        ).clamp(1, _store.maxWeek);
        _selectedDate = date;
      });
    }
  }

  Future<void> _undo() async {
    try {
      await _store.undoScheduleEdit();
    } catch (_) {
      _snack('撤销失败，请重新打开课表');
    }
  }

  void _showCourse(Course course, int week) {
    showCourseDetails(context, course, week);
  }

  Widget _refreshable(Widget child) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return RefreshIndicator.noSpinner(onRefresh: _handlePull, child: child);
    }
    return RefreshIndicator(
      onRefresh: _handlePull,
      semanticsLabel: _showToday ? '下拉刷新天气和宿舍电量' : '下拉添加课程或活动',
      child: child,
    );
  }

  Widget _emptySchedule(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconBadge(
              icon: Icons.event_note_rounded,
              size: 46,
              radius: 17,
              color: colors.onTertiaryContainer,
              background: colors.tertiaryContainer,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('尚未导入课表', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  FilledButton.tonal(
                    onPressed: _openAcademicImport,
                    child: const Text('教务导入'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.now();
    final current = _store.currentWeek(now);
    final schedule = _store.schedule;
    final agenda = schedule == null
        ? null
        : TodayAgenda(
            schedule: schedule,
            semesterStart:
                _store.semesterStart ?? SemesterCalendar.mondayOf(now),
            now: now,
          );
    final colors = Theme.of(context).colorScheme;
    final hasData = schedule != null;
    final first = _weekStart(now);
    final date = DateFormat('M月d日');
    final sync = IconButton(
      tooltip: '教务导入',
      onPressed: _openAcademicImport,
      icon: const Icon(Icons.cloud_download_outlined, size: 22),
    );
    final day = _selectedDate?.weekday ?? now.weekday;
    final tools = ScheduleTools(
      week: _showToday ? current : _week,
      day: _showToday ? now.weekday : day,
    );
    return SafeArea(
      bottom: false,
      child: _ScheduleFrame(
        header: _showToday
            ? _TodayHeader(
                now: now,
                agenda: agenda,
                active: widget.active,
                sync: sync,
                tools: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: '全局搜索',
                      icon: const Icon(Icons.search_rounded),
                      onPressed: () => showGlobalSearch(context),
                    ),
                    tools,
                  ],
                ),
              )
            : Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 14, 3),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (hasData)
                          TextButton.icon(
                            onPressed: _pickWeek,
                            iconAlignment: IconAlignment.end,
                            icon: const Icon(
                              Icons.expand_more_rounded,
                              size: 24,
                            ),
                            label: Text('第 $_week 周'),
                            style: TextButton.styleFrom(
                              padding: EdgeInsets.zero,
                              textStyle: Theme.of(context)
                                  .textTheme
                                  .headlineSmall,
                              foregroundColor: colors.onSurface,
                            ),
                          )
                        else
                          Text(
                            '我的课表',
                            style: Theme.of(context).textTheme.headlineSmall,
                          ),
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (_store.canUndoScheduleEdit)
                              _HeaderAction(
                                child: IconButton(
                                  tooltip: '撤销上次修改',
                                  onPressed: _undo,
                                  icon: const Icon(Icons.undo_rounded),
                                ),
                              ),
                            _HeaderAction(child: sync),
                            _HeaderAction(
                              child: IconButton(
                                tooltip: '添加课程',
                                icon: const Icon(Icons.add_rounded),
                                onPressed: () => openScheduleEditor(
                                  context,
                                  week: _week,
                                  day: day,
                                ),
                              ),
                            ),
                            _HeaderAction(child: tools),
                          ],
                        ),
                      ],
                    ),
                    if (hasData)
                      SizedBox(
                        height: 28,
                        child: Row(
                          children: [
                            IconButton(
                              tooltip: '上一周',
                              visualDensity: VisualDensity.compact,
                              style: IconButton.styleFrom(
                                minimumSize: const Size(32, 28),
                                fixedSize: const Size(32, 28),
                                padding: EdgeInsets.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                disabledForegroundColor: colors.onSurface
                                    .withValues(alpha: .22),
                              ),
                              onPressed: _week > 1
                                  ? () => _shiftWeek(-1)
                                  : null,
                              icon: const Icon(
                                Icons.chevron_left_rounded,
                                size: 23,
                              ),
                            ),
                            Expanded(
                              child: Tooltip(
                                message: '按日期浏览',
                                child: TextButton(
                                  onPressed: _pickDate,
                                  style: TextButton.styleFrom(
                                    minimumSize: const Size(0, 28),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                    ),
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                    foregroundColor: colors.onSurface,
                                    textStyle: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(fontWeight: FontWeight.w600),
                                  ),
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      '${date.format(first)} – ${date.format(first.add(const Duration(days: 6)))}',
                                      maxLines: 1,
                                      style: const TextStyle(
                                        fontFeatures: [
                                          ui.FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: '下一周',
                              visualDensity: VisualDensity.compact,
                              style: IconButton.styleFrom(
                                minimumSize: const Size(32, 28),
                                fixedSize: const Size(32, 28),
                                padding: EdgeInsets.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                disabledForegroundColor: colors.onSurface
                                    .withValues(alpha: .22),
                              ),
                              onPressed: _week < _store.maxWeek
                                  ? () => _shiftWeek(1)
                                  : null,
                              icon: const Icon(
                                Icons.chevron_right_rounded,
                                size: 23,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
        child: _refreshable(
          IndexedStack(
            index: _showToday ? 0 : 1,
            sizing: StackFit.expand,
            children: [
              _DayAgenda(
                key: ValueKey(DateUtils.dateOnly(now)),
                agenda: agenda,
                active: _showToday && widget.active,
                now: now,
                onPower: widget.onPower,
                onPickup: widget.onPickup,
                empty: agenda == null ? _emptySchedule(context) : null,
                onOpen: _showCourse,
              ),
              if (agenda == null)
                SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(20),
                  child: _emptySchedule(context),
                )
              else
                _WeekGrid(
                  start: first,
                  week: _week,
                  selectedDate: _selectedDate,
                  slots: _slots,
                  courses: _weekCourses,
                  onOpen: (course) => _showCourse(course, _week),
                  onWeekChanged: (week) {
                    if (week == _week || week < 1 || week > _store.maxWeek) {
                      return;
                    }
                    setState(() {
                      _week = week;
                      _selectedDate = null;
                    });
                  },
                  now: now,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeaderAction extends StatelessWidget {
  const _HeaderAction({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.center,
    children: [
      CircleAvatar(
        radius: 19,
        backgroundColor: Theme.of(context).colorScheme.surfaceContainerLowest,
      ),
      child,
    ],
  );
}

class _ScheduleFrame extends StatelessWidget {
  const _ScheduleFrame({required this.header, required this.child});
  final Widget header;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: bounds.maxHeight * .48),
          child: SingleChildScrollView(
            key: ValueKey(header.runtimeType),
            primary: false,
            child: header,
          ),
        ),
        Expanded(child: child),
      ],
    ),
  );
}

const _days = ['一', '二', '三', '四', '五', '六', '日'];

/// Calendar offset from the Monday that opens a teaching week. Sunday belongs
/// before Monday in a Sunday-first display but remains weekday 7 in storage.
int _weekdayOffset(int weekday) =>
    weekday == DateTime.sunday ? -1 : weekday - 1;

// Keep a course's ink and paper colours consistent across both views and its sheet.
({Color paper, Color ink}) _courseColors(BuildContext context, Course course) {
  final preferences = context.watch<SettingsStore>().schedulePreferences;
  return scheduleCourseColors(
    course,
    dark: Theme.of(context).brightness == Brightness.dark,
    lightPool: preferences.lightCourseColors,
    darkPool: preferences.darkCourseColors,
  );
}
