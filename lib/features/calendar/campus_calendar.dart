import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/ui/app_ui.dart';
import '../../core/widgets/planner_bridge.dart';
import 'calendar_data.dart';
import 'calendar_store.dart';

final _calendar = CalendarStore();
CalendarStore get campusCalendar => _calendar;
Future<void> reloadCalendarAfterRestore() => _calendar.reloadCustom();

Future<void> refreshCalendar() => _calendar.refresh();
bool isVacation(DateTime date) => _calendar.vacation(date);
({DateTime start, DateTime end, int weeks})? schoolTerm(String semester) =>
    _calendar.term(semester);

String _weekend(DateTime now) {
  final days = DateTime.saturday - now.toLocal().weekday;
  return days <= 0 ? '正在周末' : '距周末 $days 天';
}

String _range(DateTime start, DateTime end) {
  final first = '${start.year}年${start.month}月${start.day}日';
  if (start == end) return first;
  final year = start.year == end.year ? '' : '${end.year}年';
  return '$first – $year${end.month}月${end.day}日';
}

class CalendarCard extends StatelessWidget {
  const CalendarCard({super.key, required this.now});
  final DateTime now;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _calendar,
    builder: (context, _) {
      final theme = Theme.of(context);
      final events = _calendar.events(now);
      final personal = events
          .where((e) => e.kind == EventKind.custom)
          .firstOrNull;
      final school = events
          .where((e) => e.kind != EventKind.custom)
          .firstOrNull;
      final vacation = events
          .where((e) => e.kind == EventKind.vacation)
          .firstOrNull;
      final summary = <CalendarEvent>{?personal, ?school, ?vacation};
      return Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => const CalendarPage()),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.event_available_outlined,
                      size: 20,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text('校历倒计时', style: theme.textTheme.titleMedium),
                    ),
                    Flexible(
                      child: Text(
                        _weekend(now),
                        style: theme.textTheme.labelLarge,
                      ),
                    ),
                    const Icon(Icons.chevron_right),
                  ],
                ),
                if (summary.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text('暂无后续校历，点此添加倒计时'),
                  ),
                for (final e in summary)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            e.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            e.status(now),
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: theme.colorScheme.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key});
  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_calendar.load());
  }

  void _notice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _refresh() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _calendar.refresh(force: true);
      _notice(_calendar.failed ? '更新失败，继续使用本地校历' : '校历已更新');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit([CalendarEvent? original]) async {
    final result = await showDialog<({CalendarEvent? event})>(
      context: context,
      builder: (_) => _EventDialog(original: original),
    );
    if (result == null) return;
    try {
      await _calendar.save(original: original, replacement: result.event);
      _notice(result.event == null ? '已删除倒计时' : '已保存倒计时');
    } catch (_) {
      _notice('倒计时保存失败，请重试');
    }
  }

  Future<void> _editTerm(int year, int index, SchoolTerm term) async {
    final result = await showDialog<({DateTime start, DateTime end})>(
      context: context,
      builder: (_) => _DateRangeDialog(
        title: '修改学期日期',
        description: '调整这一学期的起止日期。教学周数会按所选区间自动计算，并保存在本机。',
        start: term.start,
        end: term.end,
      ),
    );
    if (result == null) return;
    try {
      await _calendar.saveTermDates(
        year: year,
        index: index,
        start: result.start,
        end: result.end,
      );
      _notice('已保存学期日期');
    } catch (_) {
      _notice('学期日期保存失败，请检查日期后重试');
    }
  }

  Future<void> _editSchoolEvent(CalendarEvent event) async {
    final position = _calendar.locateSchoolEvent(event);
    if (position == null) return;
    final result = await showDialog<({DateTime start, DateTime end})>(
      context: context,
      builder: (_) => _DateRangeDialog(
        title: '修改「${event.title}」日期',
        description: '只调整这项校历安排的起止日期，不改名称。修改只保存在本机，可随时恢复默认校历。',
        start: event.date,
        end: event.end,
      ),
    );
    if (result == null) return;
    try {
      await _calendar.saveEventDates(
        year: position.year,
        index: position.index,
        start: result.start,
        end: result.end,
      );
      _notice('已保存日期');
    } catch (_) {
      _notice('日期保存失败，请检查日期后重试');
    }
  }

  Future<void> _resetSchoolDates() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('恢复默认校历日期？'),
        content: const Text('所有手动调整的学期与校历事项日期将恢复为官方数据。“我的倒计时”不会受影响。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const ValueKey('calendar-reset-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('恢复默认'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _calendar.resetOverrides();
      _notice('已恢复默认校历日期');
    } catch (_) {
      _notice('恢复失败，请重试');
    }
  }

  Future<void> _pin() async {
    try {
      await _calendar.load();
      if (await pinPlanner(tasks: false)) return;
    } catch (_) {
      // Some launchers only support manual placement.
    }
    _notice('请长按桌面，在小组件中添加倒计时');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('校历倒计时'),
      actions: [
        ListenableBuilder(
          listenable: _calendar,
          builder: (context, _) => IconButton(
            key: const ValueKey('calendar-reset-dates'),
            tooltip: '恢复默认校历日期',
            onPressed: _calendar.hasOverrides ? _resetSchoolDates : null,
            icon: const Icon(Icons.restore_rounded),
          ),
        ),
        IconButton(
          tooltip: '添加桌面组件',
          onPressed: _pin,
          icon: const Icon(Icons.widgets_outlined),
        ),
        IconButton(
          tooltip: '更新校历',
          onPressed: _busy ? null : _refresh,
          icon: _busy
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.refresh),
        ),
      ],
    ),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _edit,
      icon: const Icon(Icons.add),
      label: const Text('添加倒计时'),
    ),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: _calendar,
        builder: (context, _) {
          final now = DateTime.now();
          final today = localDay(now);
          final all = _calendar.events(today, includePast: true);
          final active = all.where((e) => !e.end.isBefore(today));
          final past = all
              .where((e) => e.end.isBefore(today))
              .toList()
              .reversed;
          final theme = Theme.of(context);
          final year = _calendar.years.values.lastWhere(
            (year) => !today.isBefore(DateTime(year.year, 9)),
            orElse: () => _calendar.years.values.first,
          );
          final term = year.terms
              .where((t) => !today.isBefore(t.start) && !today.isAfter(t.end))
              .firstOrNull;
          final vacation = active
              .where((e) => e.kind == EventKind.vacation && e.active(today))
              .firstOrNull;
          final opening = active
              .where((e) => e.kind == EventKind.opening)
              .firstOrNull;
          final week = term == null
              ? null
              : daysBetween(term.start, today) ~/ 7 + 1;
          final heading = term != null
              ? '第 $week 周 · 共 ${term.weeks} 周'
              : vacation?.label ?? '校历安排';
          final progress = term != null
              ? (daysBetween(term.start, today) + 1) /
                    (daysBetween(term.start, term.end) + 1)
              : vacation != null
              ? (daysBetween(vacation.date, today) + 1) / vacation.duration
              : null;
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 104),
              children: [
                Card(
                  color: theme.colorScheme.primaryContainer,
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '${year.year}–${year.year + 1} 学年  ·  ${_weekend(now)}',
                        ),
                        const SizedBox(height: 8),
                        Text(heading, style: theme.textTheme.headlineSmall),
                        if (progress != null) ...[
                          const SizedBox(height: 12),
                          LinearProgressIndicator(
                            value: progress,
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ],
                        const SizedBox(height: 12),
                        Text(
                          opening == null
                              ? '后续开学时间未公布'
                              : '开学 · ${opening.label}  ${opening.status(today)}',
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                for (final (label, kinds) in [
                  ('我的倒计时', {EventKind.custom}),
                  ('寒暑假', {EventKind.vacation}),
                  ('节假日', {EventKind.holiday}),
                  ('报到与上课', {EventKind.registration, EventKind.opening}),
                  ('调休补课', {EventKind.makeup}),
                ]) ...[
                  SectionLabel(text: label),
                  const SizedBox(height: 6),
                  if (active.any((e) => kinds.contains(e.kind)))
                    Card(
                      margin: EdgeInsets.zero,
                      child: Column(
                        children: [
                          for (final e in active.where(
                            (e) => kinds.contains(e.kind),
                          ))
                            _tile(e, today),
                        ],
                      ),
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        kinds.contains(EventKind.custom)
                            ? '可添加生日、社团活动等重要日期'
                            : kinds.contains(EventKind.makeup)
                            ? '校历未列出后续调休补课日期'
                            : '暂无后续安排',
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                  const SizedBox(height: 16),
                ],
                ExpansionTile(
                  title: const Text('学期起止日期'),
                  children: [
                    for (final y in _calendar.years.values.toList().reversed)
                      for (final (i, t) in y.terms.indexed)
                        ListTile(
                          key: ValueKey('calendar-term-${y.year}-$i'),
                          onTap: () => _editTerm(y.year, i, t),
                          title: Text(
                            '${y.year}–${y.year + 1} 第${i == 0 ? '一' : '二'}学期 · ${t.weeks} 周',
                          ),
                          subtitle: Text(
                            '${_range(t.start, t.end)}${_calendar.termOverridden(y.year, i) ? '\n已自定义 · 点此修改' : ''}',
                          ),
                          isThreeLine: _calendar.termOverridden(y.year, i),
                          trailing: const Icon(Icons.edit_calendar_outlined),
                        ),
                  ],
                ),
                if (past.isNotEmpty)
                  ExpansionTile(
                    title: Text('已结束 (${past.length})'),
                    children: [for (final e in past) _tile(e, today)],
                  ),
                const SizedBox(height: 16),
                Text(
                  '来源：滁州职业技术学院校历\n节假日和调休安排以学校通知为准。\n${_calendar.hasOverrides ? '学期或事项日期已在本机手动调整；点右上角可恢复默认。\n' : ''}${_calendar.failed ? '更新失败，使用' : ''}${_calendar.updated == null ? '内置校历' : '缓存校历 · 发布于 ${dateKey(_calendar.updated!)}'}',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          );
        },
      ),
    ),
  );

  Widget _tile(CalendarEvent e, DateTime today) {
    final custom = e.kind == EventKind.custom;
    final schoolOverride = _calendar.eventOverridden(e);
    return ListTile(
      key: ValueKey('calendar-event-${e.kind.name}-${dateKey(e.date)}'),
      onTap: custom ? () => _edit(e) : () => _editSchoolEvent(e),
      title: Text(e.label),
      subtitle: Text(
        '${_range(e.date, e.end)}\n${e.status(today)}${schoolOverride ? '\n已自定义 · 点此修改' : ''}',
      ),
      isThreeLine: !schoolOverride,
      trailing: Icon(
        custom ? Icons.edit_outlined : Icons.edit_calendar_outlined,
      ),
    );
  }
}

class _DateRangeDialog extends StatefulWidget {
  const _DateRangeDialog({
    required this.title,
    required this.description,
    required this.start,
    required this.end,
  });

  final String title;
  final String description;
  final DateTime start;
  final DateTime end;

  @override
  State<_DateRangeDialog> createState() => _DateRangeDialogState();
}

class _DateRangeDialogState extends State<_DateRangeDialog> {
  late DateTime _start = localDay(widget.start);
  late DateTime _end = localDay(widget.end);

  Future<void> _choose(bool end) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: end ? _end : _start,
      firstDate: DateTime(1900),
      lastDate: DateTime(2200, 12, 31),
    );
    if (!mounted || picked == null) return;
    setState(() {
      if (end) {
        _end = localDay(picked);
        if (_end.isBefore(_start)) _start = _end;
      } else {
        _start = localDay(picked);
        if (_end.isBefore(_start)) _end = _start;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      scrollable: true,
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.description, style: theme.textTheme.bodySmall),
          const SizedBox(height: 8),
          ListTile(
            key: const ValueKey('calendar-range-start'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event_outlined),
            title: const Text('开始日期'),
            subtitle: Text(dateKey(_start)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _choose(false),
          ),
          ListTile(
            key: const ValueKey('calendar-range-end'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event_available_outlined),
            title: const Text('结束日期'),
            subtitle: Text(dateKey(_end)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _choose(true),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const ValueKey('calendar-date-save'),
          onPressed: () => Navigator.pop(context, (start: _start, end: _end)),
          child: const Text('保存日期'),
        ),
      ],
    );
  }
}

class _EventDialog extends StatefulWidget {
  const _EventDialog({this.original});
  final CalendarEvent? original;
  @override
  State<_EventDialog> createState() => _EventDialogState();
}

class _EventDialogState extends State<_EventDialog> {
  late final _name = TextEditingController(text: widget.original?.title);
  late DateTime _date = widget.original?.date ?? localDay(DateTime.now());
  late DateTime _end = widget.original?.end ?? _date;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _choose(bool end) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: end ? _end : _date,
      firstDate: end ? _date : DateTime(1900),
      lastDate: DateTime(2200, 12, 31),
    );
    if (!mounted || picked == null) return;
    setState(() {
      if (end || _date == _end || _end.isBefore(picked)) _end = picked;
      if (!end) _date = picked;
    });
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = '请输入名称');
      return;
    }
    Navigator.pop(context, (
      event: CalendarEvent(EventKind.custom, name, _date, end: _end),
    ));
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除这个倒计时？'),
        content: Text(widget.original!.title),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('确认删除'),
          ),
        ],
      ),
    );
    if (mounted && confirmed == true) Navigator.pop(context, (event: null));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(widget.original == null ? '添加倒计时' : '编辑倒计时'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _name,
          maxLength: 40,
          decoration: InputDecoration(labelText: '名称', errorText: _error),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('开始日期'),
          subtitle: Text(dateKey(_date)),
          onTap: () => _choose(false),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('结束日期'),
          subtitle: Text(dateKey(_end)),
          onTap: () => _choose(true),
        ),
      ],
    ),
    actions: [
      if (widget.original != null)
        TextButton(onPressed: _delete, child: const Text('删除')),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: _save, child: const Text('保存')),
    ],
  );
}
