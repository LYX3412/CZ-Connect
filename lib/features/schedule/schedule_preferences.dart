import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models/course.dart';
import '../../core/models/schedule_data.dart';
import '../../core/notifications/course_reminder_bridge.dart';
import '../../core/notifications/course_reminder_plan.dart';
import '../../core/schedule/schedule_archive.dart';
import '../../core/schedule/schedule_preferences.dart';
import '../../core/storage/settings_store.dart';
import '../report/semester_report.dart';
import 'bell_schedule_page.dart';
import 'schedule_adjustments_page.dart';
import 'schedule_layout.dart' show schedulePoolColors;

Future<DateTime?> pickScheduleDate(
  BuildContext context,
  DateTime start,
  int weeks,
  DateTime initial,
) => showDatePicker(
  context: context,
  helpText: '按日期查看课表',
  firstDate: start,
  lastDate: start.add(Duration(days: weeks * 7 - 1)),
  initialDate: initial,
);

class SchedulePreferencesPage extends StatelessWidget {
  const SchedulePreferencesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<SettingsStore>();
    final slots = SchedulePreferences.baseSlots(store.originalSchedule);
    return _PreferencesEditor(
      key: ValueKey((
        store.schedulePreferencesKey,
        store.schedule?.semester,
        slots.map((e) => e.sections.join(',')).join('/'),
      )),
      store: store,
      slots: slots,
    );
  }
}

class _PreferencesEditor extends StatefulWidget {
  const _PreferencesEditor({
    super.key,
    required this.store,
    required this.slots,
  });
  final SettingsStore store;
  final List<ScheduleSlot> slots;
  @override
  State<_PreferencesEditor> createState() => _PreferencesEditorState();
}

class _PreferencesEditorState extends State<_PreferencesEditor> {
  final _form = GlobalKey<FormState>();
  late final _initial = widget.store.schedulePreferences;
  late WeekStart _weekStart = _initial.weekStart;
  late bool _weekends = _initial.weekends,
      _room = _initial.room,
      _teacher = _initial.teacher,
      _note = _initial.note,
      _showTime = _initial.showTime,
      _showPeriod = _initial.showPeriod,
      _showWeeks = _initial.showWeeks,
      _pullToAdd = _initial.pullToAdd;
  late bool _remindersEnabled = _initial.remindersEnabled;
  late int _reminderMinutes = _initial.reminderMinutes;
  late double _opacity = _initial.opacity;
  late double _radius = _initial.radius;
  late double _gap = _initial.gap;
  late bool _showNotCurrentWeek = _initial.showNotCurrentWeek;
  late bool _use24HourTimeline = _initial.use24HourTimeline;
  late bool _hideSectionTime = _initial.hideSectionTime;
  late bool _hideGridLines = _initial.hideGridLines;
  late double _rowHeight = _initial.rowHeight;
  late double _axisWidth = _initial.axisWidth;
  late double _headerHeight = _initial.headerHeight;
  late int? _pageTextColor = _initial.pageTextColor;
  late int? _blockTextColor = _initial.blockTextColor;
  late bool _showStartTime = _initial.showStartTime;
  late bool _removeLocationAt = _initial.removeLocationAt;
  late bool _centerHorizontal = _initial.centerHorizontal;
  late bool _centerVertical = _initial.centerVertical;
  late CourseBorderStyle _borderStyle = _initial.borderStyle;
  late double _fontScale = _initial.fontScale;
  late double _innerPadding = _initial.innerPadding;
  late List<int> _lightCourseColors = List.of(_initial.lightCourseColors);
  late List<int> _darkCourseColors = List.of(_initial.darkCourseColors);
  bool _saving = false;

  void _message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _resetDefaults() async {
    if (_saving) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('恢复课表设置默认值？'),
        content: const Text(
          '周课表显示、课程块样式、自定义显示和上课提醒将恢复到初始状态。已设置的作息方案、课程、调课、校历和学期存档不会改变。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('恢复默认值'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    const defaults = SchedulePreferences();
    setState(() {
      _weekStart = defaults.weekStart;
      _weekends = defaults.weekends;
      _room = defaults.room;
      _teacher = defaults.teacher;
      _note = defaults.note;
      _showTime = defaults.showTime;
      _showPeriod = defaults.showPeriod;
      _showWeeks = defaults.showWeeks;
      _pullToAdd = defaults.pullToAdd;
      _remindersEnabled = defaults.remindersEnabled;
      _reminderMinutes = defaults.reminderMinutes;
      _opacity = defaults.opacity;
      _radius = defaults.radius;
      _gap = defaults.gap;
      _showNotCurrentWeek = defaults.showNotCurrentWeek;
      _use24HourTimeline = defaults.use24HourTimeline;
      _hideSectionTime = defaults.hideSectionTime;
      _hideGridLines = defaults.hideGridLines;
      _rowHeight = defaults.rowHeight;
      _axisWidth = defaults.axisWidth;
      _headerHeight = defaults.headerHeight;
      _pageTextColor = defaults.pageTextColor;
      _blockTextColor = defaults.blockTextColor;
      _showStartTime = defaults.showStartTime;
      _removeLocationAt = defaults.removeLocationAt;
      _centerHorizontal = defaults.centerHorizontal;
      _centerVertical = defaults.centerVertical;
      _borderStyle = defaults.borderStyle;
      _fontScale = defaults.fontScale;
      _innerPadding = defaults.innerPadding;
      _lightCourseColors = List.of(defaults.lightCourseColors);
      _darkCourseColors = List.of(defaults.darkCourseColors);
    });
    _message('已恢复默认值，请点右上角保存');
  }

  Future<void> _toggleReminders(bool enabled) async {
    if (_saving) return;
    if (!enabled) {
      setState(() => _remindersEnabled = false);
      return;
    }
    final granted = await CourseReminderBridge.requestPermission();
    if (!mounted) return;
    if (granted) {
      setState(() => _remindersEnabled = true);
    } else {
      _message('未获得通知权限，无法开启上课提醒。请先在系统设置中允许通知。');
    }
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await widget.store.saveSchedulePreferences(
        SchedulePreferences(
          mode: _initial.mode,
          profiles: _initial.profiles,
          weekends: _weekends,
          room: _room,
          teacher: _teacher,
          note: _note,
          opacity: _opacity,
          weekStart: _weekStart,
          radius: _radius,
          gap: _gap,
          showTime: _showTime,
          showPeriod: _showPeriod,
          showWeeks: _showWeeks,
          pullToAdd: _pullToAdd,
          remindersEnabled: _remindersEnabled,
          reminderMinutes: _reminderMinutes,
          showNotCurrentWeek: _showNotCurrentWeek,
          use24HourTimeline: _use24HourTimeline,
          hideSectionTime: _hideSectionTime,
          hideGridLines: _hideGridLines,
          rowHeight: _rowHeight,
          axisWidth: _axisWidth,
          headerHeight: _headerHeight,
          pageTextColor: _pageTextColor,
          blockTextColor: _blockTextColor,
          showStartTime: _showStartTime,
          removeLocationAt: _removeLocationAt,
          centerHorizontal: _centerHorizontal,
          centerVertical: _centerVertical,
          borderStyle: _borderStyle,
          fontScale: _fontScale,
          innerPadding: _innerPadding,
          lightCourseColors: _lightCourseColors,
          darkCourseColors: _darkCourseColors,
        ),
      );
      if (mounted) Navigator.maybePop(context);
    } catch (_) {
      if (mounted) _message('保存失败，请重新打开课表设置');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  SchedulePreferences get _current => SchedulePreferences(
    mode: _initial.mode,
    profiles: _initial.profiles,
    weekends: _weekends,
    room: _room,
    teacher: _teacher,
    note: _note,
    opacity: _opacity,
    weekStart: _weekStart,
    radius: _radius,
    gap: _gap,
    showTime: _showTime,
    showPeriod: _showPeriod,
    showWeeks: _showWeeks,
    pullToAdd: _pullToAdd,
    remindersEnabled: _remindersEnabled,
    reminderMinutes: _reminderMinutes,
    showNotCurrentWeek: _showNotCurrentWeek,
    use24HourTimeline: _use24HourTimeline,
    hideSectionTime: _hideSectionTime,
    hideGridLines: _hideGridLines,
    rowHeight: _rowHeight,
    axisWidth: _axisWidth,
    headerHeight: _headerHeight,
    pageTextColor: _pageTextColor,
    blockTextColor: _blockTextColor,
    showStartTime: _showStartTime,
    removeLocationAt: _removeLocationAt,
    centerHorizontal: _centerHorizontal,
    centerVertical: _centerVertical,
    borderStyle: _borderStyle,
    fontScale: _fontScale,
    innerPadding: _innerPadding,
    lightCourseColors: _lightCourseColors,
    darkCourseColors: _darkCourseColors,
  );

  Future<void> _pickInkColor({required bool pageText}) async {
    const palette = <int>[
      0xFF1B1B1F,
      0xFF0061A4,
      0xFF00796B,
      0xFFC2185B,
      0xFF6A4DB3,
      0xFFB54B00,
      0xFFF7F7FA,
    ];
    final current = pageText ? _pageTextColor : _blockTextColor;
    final result = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(pageText ? '课表页面文字颜色' : '课程块文字颜色'),
        content: Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final value in palette)
              InkWell(
                key: ValueKey('ink-$value'),
                borderRadius: BorderRadius.circular(24),
                onTap: () => Navigator.pop(context, value),
                child: Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: Color(value),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: current == value
                          ? Theme.of(context).colorScheme.primary
                          : Colors.black26,
                      width: current == value ? 3 : 1,
                    ),
                  ),
                  child: current == value
                      ? Icon(
                          Icons.check_rounded,
                          color: value == 0xFFF7F7FA
                              ? Colors.black
                              : Colors.white,
                        )
                      : null,
                ),
              ),
          ],
        ),
        actions: [
          if (current != null)
            TextButton(
              onPressed: () => Navigator.pop(context, -1),
              child: const Text('清除自定义'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
        ],
      ),
    );
    if (!mounted || result == null) return;
    setState(() {
      final color = result == -1 ? null : result;
      if (pageText) {
        _pageTextColor = color;
      } else {
        _blockTextColor = color;
      }
    });
  }

  Future<void> _editCoursePool({required bool dark, required int index}) async {
    const lightChoices = <int>[
      0xFFFFD7B5,
      0xFFFFECA8,
      0xFFE0F89C,
      0xFFBDF6AF,
      0xFFA7F0C5,
      0xFFB9E4FF,
      0xFFC8DCFF,
      0xFFD8CEFF,
      0xFFFFD1E8,
      0xFFFFC7C7,
      0xFFD8EEF2,
      0xFFE8E4D8,
    ];
    const darkChoices = <int>[
      0xFF6B3F22,
      0xFF66511F,
      0xFF4E5E21,
      0xFF36592A,
      0xFF1E5C49,
      0xFF20385C,
      0xFF2B3C63,
      0xFF45315F,
      0xFF57304A,
      0xFF5A3034,
      0xFF2A4A52,
      0xFF46443D,
    ];
    final choices = dark ? darkChoices : lightChoices;
    final current = (dark ? _darkCourseColors : _lightCourseColors)[index];
    final result = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${dark ? '深色' : '浅色'}模式颜色池 · 颜色 ${index + 1}'),
        content: SizedBox(
          width: 280,
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final value in choices)
                InkWell(
                  key: ValueKey(
                    'course-pool-${dark ? 'dark' : 'light'}-'
                    '0x${value.toRadixString(16).toUpperCase().padLeft(8, '0')}',
                  ),
                  borderRadius: BorderRadius.circular(26),
                  onTap: () => Navigator.pop(context, value),
                  child: Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: Color(value),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: value == current
                            ? Theme.of(context).colorScheme.primary
                            : Colors.black26,
                        width: value == current ? 3 : 1,
                      ),
                    ),
                    child: value == current
                        ? Icon(
                            Icons.check_rounded,
                            color: dark ? Colors.white : Colors.black87,
                          )
                        : null,
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
        ],
      ),
    );
    if (!mounted || result == null) return;
    setState(() {
      if (dark) {
        _darkCourseColors = [..._darkCourseColors]..[index] = result;
      } else {
        _lightCourseColors = [..._lightCourseColors]..[index] = result;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final store = widget.store;
    final termKey = store.scheduleEditsKey;
    Widget heading(String title) => Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 8),
      child: Text(
        title,
        style: theme.textTheme.titleMedium?.copyWith(
          color: theme.colorScheme.primary,
        ),
      ),
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('课表设置'),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: const Text('保存'),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
          child: Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                heading('界面预览'),
                _AppearancePreview(preferences: _current),
                const SizedBox(height: 8),
                heading('学期存档'),
                if (store.scheduleArchives.isEmpty)
                  const Text('同步到新学期时，自动保留原课表、开学日和修改记录。')
                else ...[
                  const Text('历史课表仅供查看，不影响当前学期的桌面组件。'),
                  for (final archive in store.scheduleArchives)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(archive.semester),
                      subtitle: Text(
                        '开学日 ${DateFormat('yyyy.M.d').format(archive.semesterStart)} · ${archive.schedule.maxWeek} 周',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              _HistoryPage(archive, store.scheduleArchivesKey),
                        ),
                      ),
                    ),
                ],
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('调休与补课'),
                  subtitle: Text(
                    store.schedule == null
                        ? '请先同步课表或添加课程'
                        : '按日期停课或补课 · 已设置 ${store.edits.adjustments.length} 天',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  enabled: store.schedule != null && !_saving,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => ScheduleAdjustmentsPage(termKey),
                    ),
                  ),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.schedule_rounded),
                  title: const Text('作息方案管理'),
                  subtitle: Text(
                    '当前：${store.schedulePreferences.mode.label}作息 · '
                    '${widget.slots.length} 节可单独调整',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  enabled: !_saving,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => const BellSchedulePage(),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                heading('周课表显示'),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('显示非本周课程'),
                  subtitle: const Text('在本周课表中同时预览后续周次的课程，关闭后只显示本周课程'),
                  value: _showNotCurrentWeek,
                  onChanged: (v) => setState(() => _showNotCurrentWeek = v),
                ),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('下拉添加课程或活动'),
                  subtitle: const Text('在课表页下拉时打开添加界面，不再使用下拉同步教务'),
                  value: _pullToAdd,
                  onChanged: (v) => setState(() => _pullToAdd = v),
                ),
                Text('每周起始日'),
                const SizedBox(height: 6),
                SegmentedButton<WeekStart>(
                  segments: [
                    for (final start in WeekStart.values)
                      ButtonSegment(value: start, label: Text(start.label)),
                  ],
                  selected: {_weekStart},
                  onSelectionChanged: (value) =>
                      setState(() => _weekStart = value.first),
                ),
                const SizedBox(height: 8),
                Text(
                  _weekends
                      ? '周课表从${_weekStart.label}开始排列，周末仍按实际日期显示。'
                      : '已隐藏周末；周课表固定显示周一至周五。',
                ),
                const SizedBox(height: 8),
                for (final (title, value, change)
                    in <(String, bool, ValueChanged<bool>)>[
                      ('显示周末', _weekends, (v) => _weekends = v),
                      ('显示教室', _room, (v) => _room = v),
                      ('显示教师', _teacher, (v) => _teacher = v),
                      ('显示备注', _note, (v) => _note = v),
                      ('课程卡片显示上课时间', _showTime, (v) => _showTime = v),
                      ('课程卡片显示上课节次', _showPeriod, (v) => _showPeriod = v),
                      ('课程卡片显示上课周次', _showWeeks, (v) => _showWeeks = v),
                    ])
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: Text(title),
                    value: value,
                    onChanged: (v) => setState(() => change(v)),
                  ),
                const Divider(height: 24),
                heading('上课提醒'),
                Text(
                  '按当前作息和调课后的实际时间提醒，每门课在开始前只提醒一次。'
                  '提醒在本机生成，不上传课程信息；卸载应用或清除数据后会自动取消。',
                ),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('课前系统通知'),
                  subtitle: const Text('开启时需允许本应用发送通知'),
                  value: _remindersEnabled,
                  onChanged: _saving ? null : _toggleReminders,
                ),
                if (_remindersEnabled)
                  DropdownButtonFormField<int>(
                    initialValue: _reminderMinutes,
                    decoration: const InputDecoration(
                      labelText: '提前提醒时间',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final minutes in CourseReminderPlan.leadChoices)
                        DropdownMenuItem(
                          value: minutes,
                          child: Text('提前 $minutes 分钟'),
                        ),
                    ],
                    onChanged: _saving
                        ? null
                        : (value) {
                            if (value != null) {
                              setState(() => _reminderMinutes = value);
                            }
                          },
                  ),
                Text('课程底色不透明度 ${(_opacity * 100).round()}%'),
                Slider(
                  value: _opacity,
                  min: .2,
                  max: 1,
                  divisions: 16,
                  onChanged: (v) => setState(() => _opacity = v),
                ),
                Text('课程块圆角 ${_radius.round()}'),
                Slider(
                  value: _radius,
                  min: 4,
                  max: 24,
                  divisions: 10,
                  onChanged: (v) => setState(() => _radius = v),
                ),
                Text('课程块间距 ${_gap.round()}'),
                Slider(
                  value: _gap,
                  min: 0,
                  max: 6,
                  divisions: 6,
                  onChanged: (v) => setState(() => _gap = v),
                ),
                const Divider(height: 28),
                heading('拾光风格外观'),
                const Text('以下设置实时反映在上方预览，点右上角保存后应用到周课表。'),
                const SizedBox(height: 8),
                for (final (title, value, change)
                    in <(String, bool, ValueChanged<bool>)>[
                      (
                        '24 小时时间轴模式',
                        _use24HourTimeline,
                        (v) => _use24HourTimeline = v,
                      ),
                      (
                        '隐藏节次具体时间',
                        _hideSectionTime,
                        (v) => _hideSectionTime = v,
                      ),
                      ('隐藏网格线', _hideGridLines, (v) => _hideGridLines = v),
                      ('课程块显示开始时间', _showStartTime, (v) => _showStartTime = v),
                      ('隐藏上课地点', !_room, (v) => _room = !v),
                      ('隐藏授课老师', !_teacher, (v) => _teacher = !v),
                      (
                        '移除地点前的 @ 符号',
                        _removeLocationAt,
                        (v) => _removeLocationAt = v,
                      ),
                      (
                        '文字水平居中',
                        _centerHorizontal,
                        (v) => _centerHorizontal = v,
                      ),
                      ('文字垂直居中', _centerVertical, (v) => _centerVertical = v),
                    ])
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(title),
                    value: value,
                    onChanged: (v) => setState(() => change(v)),
                  ),
                const SizedBox(height: 4),
                Text('课程块边框样式'),
                const SizedBox(height: 6),
                SegmentedButton<CourseBorderStyle>(
                  segments: [
                    for (final item in CourseBorderStyle.values)
                      ButtonSegment(
                        value: item,
                        label: Text(switch (item) {
                          CourseBorderStyle.none => '无',
                          CourseBorderStyle.solid => '实线',
                          CourseBorderStyle.dashed => '虚线',
                        }),
                      ),
                  ],
                  selected: {_borderStyle},
                  onSelectionChanged: (values) =>
                      setState(() => _borderStyle = values.first),
                ),
                const SizedBox(height: 8),
                _ScheduleStyleSlider(
                  label: '格子高度',
                  valueLabel: _rowHeight.round().toString(),
                  value: _rowHeight,
                  min: 40,
                  max: 100,
                  divisions: 30,
                  onChanged: (v) => setState(() => _rowHeight = v),
                ),
                _ScheduleStyleSlider(
                  label: '侧边栏宽度',
                  valueLabel: _axisWidth.round().toString(),
                  value: _axisWidth,
                  min: 28,
                  max: 72,
                  divisions: 22,
                  onChanged: (v) => setState(() => _axisWidth = v),
                ),
                _ScheduleStyleSlider(
                  label: '顶部表头高度',
                  valueLabel: _headerHeight.round().toString(),
                  value: _headerHeight,
                  min: 32,
                  max: 72,
                  divisions: 20,
                  onChanged: (v) => setState(() => _headerHeight = v),
                ),
                _ScheduleStyleSlider(
                  label: '文字缩放比例',
                  valueLabel: _fontScale.toStringAsFixed(2),
                  value: _fontScale,
                  min: .75,
                  max: 1.4,
                  divisions: 13,
                  onChanged: (v) => setState(() => _fontScale = v),
                ),
                _ScheduleStyleSlider(
                  label: '内部填充',
                  valueLabel: _innerPadding.round().toString(),
                  value: _innerPadding,
                  min: 0,
                  max: 14,
                  divisions: 14,
                  onChanged: (v) => setState(() => _innerPadding = v),
                ),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '颜色方案（点击圆形编辑）',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                _CourseColorPoolCard(
                  title: '浅色模式颜色池',
                  colors: _lightCourseColors,
                  dark: false,
                  onEdit: (index) => _editCoursePool(dark: false, index: index),
                ),
                const SizedBox(height: 10),
                _CourseColorPoolCard(
                  title: '深色模式颜色池',
                  colors: _darkCourseColors,
                  dark: true,
                  onEdit: (index) => _editCoursePool(dark: true, index: index),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('课表页面文字颜色'),
                  subtitle: Text(_pageTextColor == null ? '跟随主题' : '已自定义'),
                  trailing: _InkDot(color: _pageTextColor),
                  onTap: () => _pickInkColor(pageText: true),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('课程块文字颜色'),
                  subtitle: Text(_blockTextColor == null ? '跟随课程配色' : '已自定义'),
                  trailing: _InkDot(color: _blockTextColor),
                  onTap: () => _pickInkColor(pageText: false),
                ),
                const Text('点按课程可编辑颜色。长按课程并拖到新节次可单次调课，长按空白处可新增课程。'),
                const SizedBox(height: 20),
                OutlinedButton.icon(
                  onPressed: _saving ? null : _resetDefaults,
                  icon: const Icon(Icons.restart_alt_rounded),
                  label: const Text('恢复课表设置默认值'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ScheduleStyleSlider extends StatelessWidget {
  const _ScheduleStyleSlider({
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
  });
  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
            Text(
              valueLabel,
              style: theme.textTheme.labelLarge?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

class _CourseColorPoolCard extends StatelessWidget {
  const _CourseColorPoolCard({
    required this.title,
    required this.colors,
    required this.dark,
    required this.onEdit,
  });

  final String title;
  final List<int> colors;
  final bool dark;
  final ValueChanged<int> onEdit;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 13),
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF1B1B1F) : const Color(0xFFF5F2F7),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: dark ? Colors.white : const Color(0xFF1B1B1F),
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 11),
          Row(
            children: [
              for (var index = 0; index < colors.length; index++)
                Expanded(
                  child: Column(
                    children: [
                      Semantics(
                        button: true,
                        label: '$title 颜色 ${index + 1}，点按编辑',
                        child: InkWell(
                          key: ValueKey(
                            'course-pool-${dark ? 'dark' : 'light'}-$index',
                          ),
                          customBorder: const CircleBorder(),
                          onTap: () => onEdit(index),
                          child: Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: Color(colors[index]),
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        '${index + 1}',
                        style: TextStyle(
                          color: dark
                              ? Colors.white.withValues(alpha: .76)
                              : const Color(0xFF3F3F4A),
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _InkDot extends StatelessWidget {
  const _InkDot({required this.color});
  final int? color;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        color: color == null ? scheme.surfaceContainerHighest : Color(color!),
        shape: BoxShape.circle,
        border: Border.all(
          color: color == null ? scheme.outline : Colors.black26,
        ),
      ),
      child: color == null
          ? Icon(
              Icons.palette_outlined,
              size: 17,
              color: scheme.onSurfaceVariant,
            )
          : null,
    );
  }
}

String _slotStart(ScheduleSlot slot) => slot.timeRange.split('-').first.trim();

class _AppearancePreview extends StatelessWidget {
  const _AppearancePreview({required this.preferences});
  final SchedulePreferences preferences;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final pool = dark
        ? preferences.darkCourseColors
        : preferences.lightCourseColors;
    final pageInk = preferences.pageTextColor == null
        ? scheme.onSurface
        : Color(preferences.pageTextColor!);
    final line = preferences.hideGridLines
        ? Colors.transparent
        : scheme.outlineVariant.withValues(alpha: 0.55);
    final slots = preferences.slotsFor(null).take(4).toList();
    final axis = preferences.axisWidth.clamp(28.0, 72.0) * .65;
    final header = preferences.headerHeight.clamp(32.0, 72.0) * .65;
    final row = preferences.rowHeight.clamp(40.0, 100.0) * .55;
    final sample = [
      (day: 0, row: 0, title: '高等数学', room: 'A302', teacher: '陈老师'),
      (day: 1, row: 1, title: '程序设计', room: '实验201', teacher: '李老师'),
      (day: 3, row: 2, title: '大学英语', room: 'B205', teacher: '王老师'),
      (day: 4, row: 3, title: '大学体育', room: '田径场', teacher: '赵老师'),
    ];
    return Semantics(
      label: '课表外观实时预览',
      child: Container(
        key: const ValueKey('schedule-appearance-preview'),
        height: 248,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: .6),
          ),
        ),
        child: Column(
          children: [
            Container(
              height: header,
              color: scheme.surfaceContainer,
              child: Row(
                children: [
                  SizedBox(
                    width: axis,
                    child: Icon(
                      Icons.calendar_view_week_rounded,
                      size: 15,
                      color: pageInk.withValues(alpha: .7),
                    ),
                  ),
                  for (final name in ['一', '二', '三', '四', '五'])
                    Expanded(
                      child: Center(
                        child: Text(
                          '周$name',
                          style: TextStyle(
                            color: pageInk.withValues(alpha: .86),
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: Row(
                children: [
                  SizedBox(
                    width: axis,
                    child: Column(
                      children: [
                        for (final slot in slots)
                          Container(
                            height: row,
                            width: double.infinity,
                            decoration: BoxDecoration(
                              border: Border(
                                top: BorderSide(color: line, width: .7),
                              ),
                            ),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 3,
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    if (preferences.use24HourTimeline)
                                      Text(
                                        _slotStart(slot),
                                        style: TextStyle(
                                          color: pageInk,
                                          fontSize: 9,
                                          fontWeight: FontWeight.w700,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      )
                                    else ...[
                                      Text(
                                        slot.label,
                                        style: TextStyle(
                                          color: pageInk,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      if (!preferences.hideSectionTime)
                                        Text(
                                          _slotStart(slot),
                                          style: TextStyle(
                                            color: pageInk.withValues(
                                              alpha: .62,
                                            ),
                                            fontSize: 8,
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                        ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Stack(
                      children: [
                        Column(
                          children: [
                            for (final _ in slots)
                              Container(
                                height: row,
                                decoration: BoxDecoration(
                                  border: Border(
                                    top: BorderSide(color: line, width: .7),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        Positioned.fill(
                          child: Row(
                            children: [
                              for (var day = 0; day < 5; day++)
                                Expanded(
                                  child: Container(
                                    decoration: BoxDecoration(
                                      border: Border(
                                        left: BorderSide(
                                          color: line,
                                          width: .7,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        for (final (index, item) in sample.indexed)
                          Positioned(
                            left:
                                item.day *
                                    (MediaQuery.sizeOf(context).width - 56) /
                                    5 +
                                2.5,
                            width:
                                (MediaQuery.sizeOf(context).width - 56) / 5 - 5,
                            top: item.row * row + 2.5,
                            height: row - 5,
                            child: _PreviewBlock(
                              preferences: preferences,
                              title: item.title,
                              room: item.room,
                              teacher: item.teacher,
                              color: schedulePoolColors(
                                pool[index % pool.length],
                                dark: dark,
                              ).paper,
                              pageInk: pageInk,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 5, 10, 7),
              child: Row(
                children: [
                  Icon(
                    Icons.visibility_outlined,
                    size: 13,
                    color: scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      '实时预览 · 保存后应用到完整课表',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PreviewBlock extends StatelessWidget {
  const _PreviewBlock({
    required this.preferences,
    required this.title,
    required this.room,
    required this.teacher,
    required this.color,
    required this.pageInk,
  });
  final SchedulePreferences preferences;
  final String title;
  final String room;
  final String teacher;
  final Color color;
  final Color pageInk;

  static String _startTime(ScheduleSlot slot) =>
      slot.timeRange.split('-').first.trim();

  @override
  Widget build(BuildContext context) {
    final radius = preferences.radius.clamp(0.0, 24.0);
    final ink = preferences.blockTextColor == null
        ? pageInk
        : Color(preferences.blockTextColor!);
    final padding = preferences.innerPadding.clamp(0.0, 14.0) * .55;
    final scale = preferences.fontScale.clamp(.75, 1.4);
    final previewSlots = preferences.slotsFor(null);
    final details = [
      if (preferences.showStartTime && previewSlots.isNotEmpty)
        _startTime(previewSlots.first),
      if (preferences.room) '${preferences.removeLocationAt ? '' : '@'}$room',
      if (preferences.teacher) teacher,
    ].where((value) => value.isNotEmpty).toList();
    final borderColor = ink.withValues(alpha: .32);
    Widget child = Container(
      padding: EdgeInsets.all(padding.clamp(2.0, 8.0)),
      decoration: BoxDecoration(
        color: color.withValues(alpha: preferences.opacity),
        borderRadius: BorderRadius.circular(radius * .6),
        border: preferences.borderStyle == CourseBorderStyle.solid
            ? Border.all(color: borderColor, width: 1)
            : null,
      ),
      child: ClipRect(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 48,
            child: Column(
              crossAxisAlignment: preferences.centerHorizontal
                  ? CrossAxisAlignment.center
                  : CrossAxisAlignment.start,
              mainAxisAlignment: preferences.centerVertical
                  ? MainAxisAlignment.center
                  : MainAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  textAlign: preferences.centerHorizontal
                      ? TextAlign.center
                      : TextAlign.left,
                  style: TextStyle(
                    color: ink,
                    fontSize: 11 * scale,
                    fontWeight: FontWeight.w800,
                    height: 1.12,
                  ),
                ),
                for (final detail in details)
                  Text(
                    detail,
                    maxLines: 1,
                    overflow: TextOverflow.fade,
                    softWrap: false,
                    style: TextStyle(
                      color: ink.withValues(alpha: .76),
                      fontSize: 8.5 * scale,
                      height: 1.2,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (preferences.borderStyle == CourseBorderStyle.dashed) {
      child = CustomPaint(
        foregroundPainter: _PreviewDashedBorder(
          color: borderColor,
          radius: radius * .6,
        ),
        child: child,
      );
    }
    return child;
  }
}

class _PreviewDashedBorder extends CustomPainter {
  const _PreviewDashedBorder({required this.color, required this.radius});
  final Color color;
  final double radius;
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
      );
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final metric in path.computeMetrics()) {
      for (var distance = 0.0; distance < metric.length; distance += 5) {
        canvas.drawPath(
          metric.extractPath(
            distance,
            (distance + 2.6).clamp(0, metric.length),
          ),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PreviewDashedBorder oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}

class _HistoryPage extends StatefulWidget {
  const _HistoryPage(this.archive, this.owner);
  final ScheduleArchive archive;
  final String owner;
  @override
  State<_HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<_HistoryPage> {
  int _week = 1;
  String _summary(Course c) => [
    c.name,
    ScheduleData.weekdayNames[c.day - 1],
    c.periodLabel,
    c.timeRange,
    c.room,
    c.teacher,
    c.note,
  ].where((s) => s.isNotEmpty).join(' · ');

  @override
  Widget build(BuildContext context) {
    final store = context.watch<SettingsStore>();
    if (store.scheduleArchivesKey != widget.owner ||
        !store.scheduleArchives.any(
          (a) => a.semester == widget.archive.semester,
        )) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('存档已变更，请重新打开')),
      );
    }
    final archive = widget.archive;
    final start = archive.semesterStart;
    final schedule = archive.schedule;
    final first = SemesterCalendar.startOfWeek(start, _week);
    final courses = schedule.coursesFor(week: _week).toList()
      ..sort(
        (a, b) => a.day == b.day
            ? a.startSection.compareTo(b.startSection)
            : a.day.compareTo(b.day),
      );
    return Scaffold(
      appBar: AppBar(
        title: const Text('历史课表'),
        actions: [
          IconButton(
            tooltip: '按日期浏览',
            icon: const Icon(Icons.calendar_month_outlined),
            onPressed: () async {
              final date = await pickScheduleDate(
                context,
                start,
                schedule.maxWeek,
                first,
              );
              if (mounted && date != null) {
                setState(
                  () => _week = SemesterCalendar.weekForDate(date, start),
                );
              }
            },
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              '${archive.semester} · 只读',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text(
              '开学日 ${DateFormat('yyyy.M.d').format(start)} · ${archive.preferences.mode.label}作息',
            ),
            Row(
              children: [
                IconButton(
                  tooltip: '上一周',
                  onPressed: _week > 1 ? () => setState(() => _week--) : null,
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                Expanded(
                  child: Text(
                    '第 $_week 周 · ${DateFormat('M.d').format(first)} – ${DateFormat('M.d').format(first.add(const Duration(days: 6)))}',
                    textAlign: TextAlign.center,
                  ),
                ),
                IconButton(
                  tooltip: '下一周',
                  onPressed: _week < schedule.maxWeek
                      ? () => setState(() => _week++)
                      : null,
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
            if (courses.isEmpty) const ListTile(title: Text('本周没有课程')),
            for (final course in courses)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  '${DateFormat('M.d').format(first.add(Duration(days: course.day - 1)))}  ${course.flag == 'P' ? '调 · ' : ''}${course.name}',
                ),
                subtitle: Text(
                  _summary(course).replaceFirst('${course.name} · ', ''),
                ),
              ),
            if (archive.changes.isNotEmpty)
              ExpansionTile(
                title: const Text('教务变动记录'),
                children: [
                  for (final batch in archive.changes)
                    for (final change in batch.changes)
                      ListTile(
                        title: Text(
                          DateFormat('yyyy.M.d').format(batch.fetchedAt),
                        ),
                        subtitle: Text(
                          [
                            if (change.before case final c?)
                              '原 · ${_summary(c)}',
                            if (change.after case final c?)
                              '新 · ${_summary(c)}',
                          ].join('\n'),
                        ),
                      ),
                ],
              ),
            const SizedBox(height: 16),
            FilledButton.tonal(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => SemesterReportPage(
                    schedule: archive.schedule,
                    semesterStart: archive.semesterStart,
                  ),
                ),
              ),
              child: const Text('学期回顾'),
            ),
          ],
        ),
      ),
    );
  }
}
