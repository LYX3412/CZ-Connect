import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models/schedule_data.dart';
import '../../core/schedule/schedule_lessons.dart';
import '../../core/schedule/schedule_preferences.dart';
import '../../core/storage/settings_store.dart';

/// Bell schemes live outside the normal timetable preferences. Opening this
/// page is an explicit choice, so the regular settings page stays compact.
class BellSchedulePage extends StatelessWidget {
  const BellSchedulePage({super.key});

  Future<void> _activate(
    BuildContext context,
    SettingsStore store,
    BellMode mode,
  ) async {
    try {
      await store.saveSchedulePreferences(
        store.schedulePreferences.withBell(mode: mode),
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('已启用${mode.label}作息')));
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('作息方案保存失败，请重试')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<SettingsStore>();
    final preferences = store.schedulePreferences;
    final theme = Theme.of(context);
    final slots = SchedulePreferences.baseSlots(store.originalSchedule);
    return Scaffold(
      appBar: AppBar(title: const Text('作息方案管理')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          Text(
            '每一套方案都按单节课设置时间。启用或修改一套方案后，今日课表、周课表、上课提醒和桌面小组件会同步使用新的作息。',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 16),
          for (final mode in BellMode.values) ...[
            _BellSchemeCard(
              mode: mode,
              active: preferences.mode == mode,
              slots: preferences
                  .withBell(mode: mode)
                  .slotsFor(store.originalSchedule),
              onActivate: () => _activate(context, store, mode),
              onEdit: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => BellSchemeEditor(mode: mode),
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          Text(
            '共 ${slots.length} 节可单独调整；结束时间不得早于开始时间，后一节不得早于前一节结束。',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _BellSchemeCard extends StatelessWidget {
  const _BellSchemeCard({
    required this.mode,
    required this.active,
    required this.slots,
    required this.onActivate,
    required this.onEdit,
  });

  final BellMode mode;
  final bool active;
  final List<ScheduleSlot> slots;
  final VoidCallback onActivate;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final first = slots.first.timeRange.split('-').first;
    final last = slots.last.timeRange.split('-').last;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            leading: CircleAvatar(
              backgroundColor: active
                  ? colors.primaryContainer
                  : colors.surfaceContainerHighest,
              foregroundColor: active
                  ? colors.onPrimaryContainer
                  : colors.onSurfaceVariant,
              child: Icon(
                active ? Icons.check_rounded : Icons.schedule_outlined,
              ),
            ),
            title: Text(mode.label),
            subtitle: Text(
              '${slots.length} 节 · $first–$last${active ? ' · 正在使用' : ''}',
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 12, 10),
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 4,
              children: [
                TextButton.icon(
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_calendar_outlined, size: 18),
                  label: const Text('调整时间'),
                ),
                if (!active)
                  FilledButton.tonalIcon(
                    onPressed: onActivate,
                    icon: const Icon(
                      Icons.check_circle_outline_rounded,
                      size: 18,
                    ),
                    label: const Text('启用此方案'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _bellClockText(int minute) =>
    '${(minute ~/ 60).toString().padLeft(2, '0')}:${(minute % 60).toString().padLeft(2, '0')}';

class _BellRow {
  _BellRow(this.start, this.end, {this.alias = ''});

  int start;
  int end;
  String alias;
}

class _BellTimeEdit {
  const _BellTimeEdit(this.start, this.end, this.alias);

  final int start;
  final int end;
  final String alias;
}

/// Edit one scheme the same way as Shiguang's schedule editor: set the
/// default lesson/break duration, then tap a period to pick its start and end
/// on wheel selectors. Changing a period cascades through later periods.
class BellSchemeEditor extends StatefulWidget {
  const BellSchemeEditor({super.key, required this.mode});

  final BellMode mode;

  @override
  State<BellSchemeEditor> createState() => _BellSchemeEditorState();
}

class _BellSchemeEditorState extends State<BellSchemeEditor> {
  late final SettingsStore _store;
  late final List<ScheduleSlot> _slots;
  final _rows = <_BellRow>[];
  late final TextEditingController _uniformDuration;
  late final TextEditingController _uniformBreak;
  int _count = 13;
  int _classDuration = 45;
  int _breakDuration = 5;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _store = context.read<SettingsStore>();
    final preferences = _store.schedulePreferences;
    _slots = SchedulePreferences.baseSlots(_store.originalSchedule);
    final profile = preferences.profiles[widget.mode];
    _count = profile == null
        ? _slots.length
        : _slots.where((s) => profile.containsKey(s.sections.join(','))).length;
    _count = _count.clamp(1, _slots.length);
    for (var i = 0; i < _count; i++) {
      final slot = _slots[i];
      final value =
          profile?[slot.sections.join(',')] ??
          SchedulePreferences.example(widget.mode, slot);
      final interval = lessonTime(value) ?? lessonTime(slot.timeRange)!;
      _rows.add(
        _BellRow(
          interval.start,
          interval.end,
          alias:
              preferences.bellAliases[widget.mode]?[slot.sections.join(',')] ??
              '',
        ),
      );
    }
    _classDuration = _rows.first.end - _rows.first.start;
    _breakDuration = _rows.length > 1
        ? (_rows[1].start - _rows.first.end).clamp(0, 180)
        : 5;
    _uniformDuration = TextEditingController(text: '$_classDuration');
    _uniformBreak = TextEditingController(text: '$_breakDuration');
  }

  @override
  void dispose() {
    _uniformDuration.dispose();
    _uniformBreak.dispose();
    super.dispose();
  }

  void _notice(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  List<int> get _gaps => [
    0,
    for (var i = 1; i < _rows.length; i++)
      (_rows[i].start - _rows[i - 1].end).clamp(0, 1439),
  ];

  /// Applies a change from [changed] onward. Later periods keep their own
  /// duration and the break that separated them from the previous period.
  void _reflowFrom(
    int changed,
    int firstStart,
    int firstDuration, {
    required List<int> gaps,
    required List<int> durations,
  }) {
    final starts = <int>[];
    final ends = <int>[];
    var start = firstStart;
    for (var i = changed; i < _rows.length; i++) {
      final duration = i == changed ? firstDuration : durations[i];
      final end = start + duration;
      if (duration <= 0 || duration > 300 || end > 1439) {
        _notice('时间需在同一天内，请检查课时长度或开始时间');
        return;
      }
      starts.add(start);
      ends.add(end);
      start = end + (i + 1 < gaps.length ? gaps[i + 1] : 0);
    }
    setState(() {
      for (var i = changed; i < _rows.length; i++) {
        final row = _rows[i];
        row.start = starts[i - changed];
        row.end = ends[i - changed];
      }
    });
  }

  void _applyDefaultDurations() {
    if (_rows.isEmpty) return;
    _reflowFrom(
      0,
      _rows.first.start,
      _classDuration,
      gaps: [0, for (var i = 1; i < _rows.length; i++) _breakDuration],
      durations: List<int>.filled(_rows.length, _classDuration),
    );
  }

  void _onUniformDuration(String text) {
    final duration = int.tryParse(text.trim());
    if (duration == null || duration < 1 || duration > 300) return;
    _classDuration = duration;
    _applyDefaultDurations();
  }

  void _onUniformBreak(String text) {
    final gap = int.tryParse(text.trim());
    if (gap == null || gap < 0 || gap > 180) return;
    _breakDuration = gap;
    _applyDefaultDurations();
  }

  void _resize(int delta) {
    final next = (_rows.length + delta).clamp(1, _slots.length);
    if (next == _rows.length) return;
    if (next < _rows.length) {
      setState(() => _rows.removeRange(next, _rows.length));
      return;
    }
    for (var i = _rows.length; i < next; i++) {
      final start = _rows.last.end + _breakDuration;
      final end = start + _classDuration;
      if (end > 1439) {
        _notice('无法再增加一节课，请先缩短课时或课间');
        break;
      }
      _rows.add(_BellRow(start, end));
    }
    setState(() {});
  }

  Future<void> _editPeriod(int index) async {
    final result = await showModalBottomSheet<_BellTimeEdit>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _BellTimeEditorSheet(
        initialStart: _rows[index].start,
        initialEnd: _rows[index].end,
        initialAlias: _rows[index].alias,
      ),
    );
    if (result == null || !mounted) return;
    final gaps = _gaps;
    final durations = [for (final row in _rows) row.end - row.start];
    _rows[index].alias = result.alias;
    _reflowFrom(
      index,
      result.start,
      result.end - result.start,
      gaps: gaps,
      durations: durations,
    );
  }

  Future<void> _save() async {
    if (_saving) return;
    final times = {
      for (var i = 0; i < _rows.length; i++)
        _slots[i].sections.join(','):
            '${_bellClockText(_rows[i].start)}-${_bellClockText(_rows[i].end)}',
    };
    final aliases = {
      for (var i = 0; i < _rows.length; i++)
        if (_rows[i].alias.trim().isNotEmpty)
          _slots[i].sections.join(','): _rows[i].alias.trim(),
    };
    if (!SchedulePreferences.ordered(times.values)) {
      _notice('作息时间需按节次先后填写，后一节不能早于前一节结束');
      return;
    }
    setState(() => _saving = true);
    try {
      final preferences = _store.schedulePreferences;
      final profiles = {
        for (final entry in preferences.profiles.entries)
          entry.key: {...entry.value},
        widget.mode: times,
      };
      final allAliases = {
        for (final entry in preferences.bellAliases.entries)
          entry.key: {...entry.value},
        if (aliases.isNotEmpty) widget.mode: aliases,
      };
      await _store.saveSchedulePreferences(
        preferences.withBell(
          mode: widget.mode,
          profiles: profiles,
          bellAliases: allAliases,
        ),
      );
      if (mounted) Navigator.maybePop(context);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('保存失败，请重新打开作息方案')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('编辑专属作息'),
        actions: [
          IconButton(
            key: const ValueKey('bell-period-add'),
            tooltip: '增加一节课',
            onPressed: _rows.length < _slots.length ? () => _resize(1) : null,
            icon: const Icon(Icons.add_rounded),
          ),
          IconButton(
            key: const ValueKey('bell-save'),
            tooltip: '保存并启用',
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.save_outlined),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.25,
        child: SafeArea(
          top: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
            children: [
              Text(
                '${widget.mode.label}作息 · 修改后自动顺延后续节次',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                '默认时长设置',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('bell-uniform-duration'),
                      controller: _uniformDuration,
                      keyboardType: TextInputType.number,
                      onChanged: _onUniformDuration,
                      decoration: const InputDecoration(
                        labelText: '一节课时长（分钟）',
                        floatingLabelBehavior: FloatingLabelBehavior.always,
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      key: const ValueKey('bell-uniform-break'),
                      controller: _uniformBreak,
                      keyboardType: TextInputType.number,
                      onChanged: _onUniformBreak,
                      decoration: const InputDecoration(
                        labelText: '课间休息（分钟）',
                        floatingLabelBehavior: FloatingLabelBehavior.always,
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '今日总课数',
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      IconButton.filledTonal(
                        key: const ValueKey('bell-count-minus'),
                        tooltip: '减少一节课',
                        onPressed: _rows.length > 1 ? () => _resize(-1) : null,
                        icon: const Icon(Icons.remove_rounded),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Text(
                          '${_rows.length} 节',
                          key: const ValueKey('bell-period-count'),
                          style: theme.textTheme.titleLarge,
                        ),
                      ),
                      IconButton.filledTonal(
                        key: const ValueKey('bell-count-plus'),
                        tooltip: '增加一节课',
                        onPressed: _rows.length < _slots.length
                            ? () => _resize(1)
                            : null,
                        icon: const Icon(Icons.add_rounded),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '各节时间',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    '点击一节课调整时间',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              for (var i = 0; i < _rows.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Material(
                    color: colors.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(14),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      key: ValueKey('bell-${widget.mode.name}-${i + 1}'),
                      onTap: () => _editPeriod(i),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
                        child: Row(
                          children: [
                            Container(
                              width: 34,
                              height: 34,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: colors.primaryContainer,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '${i + 1}',
                                style: theme.textTheme.titleSmall?.copyWith(
                                  color: colors.onPrimaryContainer,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _rows[i].alias.isEmpty
                                        ? '第 ${i + 1} 节'
                                        : _rows[i].alias,
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 1),
                                  Text(
                                    '${_bellClockText(_rows[i].start)} - ${_bellClockText(_rows[i].end)}',
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(
                                          fontWeight: FontWeight.w700,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              Icons.chevron_right_rounded,
                              color: colors.onSurfaceVariant,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BellTimeEditorSheet extends StatefulWidget {
  const _BellTimeEditorSheet({
    required this.initialStart,
    required this.initialEnd,
    required this.initialAlias,
  });

  final int initialStart;
  final int initialEnd;
  final String initialAlias;

  @override
  State<_BellTimeEditorSheet> createState() => _BellTimeEditorSheetState();
}

class _BellTimeEditorSheetState extends State<_BellTimeEditorSheet> {
  late int _startHour;
  late int _startMinute;
  late int _endHour;
  late int _endMinute;
  late final TextEditingController _alias;
  late final FixedExtentScrollController _startHourWheel;
  late final FixedExtentScrollController _startMinuteWheel;
  late final FixedExtentScrollController _endHourWheel;
  late final FixedExtentScrollController _endMinuteWheel;

  @override
  void initState() {
    super.initState();
    _startHour = widget.initialStart ~/ 60;
    _startMinute = widget.initialStart % 60;
    _endHour = widget.initialEnd ~/ 60;
    _endMinute = widget.initialEnd % 60;
    _alias = TextEditingController(text: widget.initialAlias);
    _startHourWheel = FixedExtentScrollController(initialItem: _startHour);
    _startMinuteWheel = FixedExtentScrollController(initialItem: _startMinute);
    _endHourWheel = FixedExtentScrollController(initialItem: _endHour);
    _endMinuteWheel = FixedExtentScrollController(initialItem: _endMinute);
  }

  @override
  void dispose() {
    _alias.dispose();
    _startHourWheel.dispose();
    _startMinuteWheel.dispose();
    _endHourWheel.dispose();
    _endMinuteWheel.dispose();
    super.dispose();
  }

  int get _start => _startHour * 60 + _startMinute;
  int get _end => _endHour * 60 + _endMinute;

  Widget _wheel({
    required Key key,
    required FixedExtentScrollController controller,
    required int selected,
    required ValueChanged<int> onSelected,
    int count = 60,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Expanded(
      child: SizedBox(
        height: 156,
        child: ListWheelScrollView(
          key: key,
          controller: controller,
          physics: const FixedExtentScrollPhysics(),
          itemExtent: 44,
          diameterRatio: 1.8,
          squeeze: 1.02,
          onSelectedItemChanged: (value) => setState(() => onSelected(value)),
          children: [
            for (var value = 0; value < count; value++)
              Center(
                child: AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 120),
                  style: TextStyle(
                    color: value == selected
                        ? colors.primary
                        : colors.onSurfaceVariant.withValues(alpha: .72),
                    fontSize: value == selected ? 32 : 26,
                    fontWeight: value == selected
                        ? FontWeight.w600
                        : FontWeight.w400,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                  child: Text(value.toString().padLeft(2, '0')),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _separator(String text, {double width = 14}) {
    return SizedBox(
      width: width,
      height: 156,
      child: Center(
        child: Text(
          text,
          style: Theme.of(context).textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.w500),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final valid = _end > _start;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surfaceContainerLowest,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 10, 22, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.outlineVariant,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                '编辑时间段',
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('bell-alias'),
                controller: _alias,
                maxLength: 5,
                decoration: const InputDecoration(
                  hintText: '别名（可选）',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.all(Radius.circular(12)),
                  ),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 4),
              const Row(
                children: [
                  Expanded(
                    child: Center(
                      child: Text('开始\n小时', textAlign: TextAlign.center),
                    ),
                  ),
                  SizedBox(width: 14),
                  Expanded(
                    child: Center(
                      child: Text('分钟', textAlign: TextAlign.center),
                    ),
                  ),
                  SizedBox(width: 14),
                  Expanded(
                    child: Center(
                      child: Text('结束\n小时', textAlign: TextAlign.center),
                    ),
                  ),
                  SizedBox(width: 14),
                  Expanded(
                    child: Center(
                      child: Text('分钟', textAlign: TextAlign.center),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  _wheel(
                    key: const ValueKey('bell-wheel-start-hour'),
                    controller: _startHourWheel,
                    selected: _startHour,
                    onSelected: (value) => _startHour = value,
                    count: 24,
                  ),
                  _separator(':', width: 16),
                  _wheel(
                    key: const ValueKey('bell-wheel-start-minute'),
                    controller: _startMinuteWheel,
                    selected: _startMinute,
                    onSelected: (value) => _startMinute = value,
                  ),
                  _separator('-', width: 24),
                  _wheel(
                    key: const ValueKey('bell-wheel-end-hour'),
                    controller: _endHourWheel,
                    selected: _endHour,
                    onSelected: (value) => _endHour = value,
                    count: 24,
                  ),
                  _separator(':', width: 16),
                  _wheel(
                    key: const ValueKey('bell-wheel-end-minute'),
                    controller: _endMinuteWheel,
                    selected: _endMinute,
                    onSelected: (value) => _endMinute = value,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                valid
                    ? '${_bellClockText(_start)} - ${_bellClockText(_end)}'
                    : '结束时间需晚于开始时间',
                key: const ValueKey('bell-edit-preview'),
                style: valid
                    ? theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w500,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      )
                    : theme.textTheme.bodyMedium?.copyWith(
                        color: colors.error,
                        fontWeight: FontWeight.w600,
                      ),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 10),
                  FilledButton(
                    key: const ValueKey('bell-time-save'),
                    onPressed: valid
                        ? () => Navigator.pop(
                            context,
                            _BellTimeEdit(_start, _end, _alias.text.trim()),
                          )
                        : null,
                    child: const Text('保存更改'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
