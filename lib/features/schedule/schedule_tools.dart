import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models/course.dart';
import '../../core/models/schedule_data.dart';
import '../../core/schedule/schedule_exchange.dart';
import '../../core/schedule/schedule_edits.dart';
import '../../core/storage/settings_store.dart';
import 'schedule_export.dart';
import 'schedule_layout.dart';
import 'shiguang_adapter_page.dart';

export 'schedule_layout.dart' show layoutScheduleDay, scheduleCourseColors;

part 'course_editor.dart';

enum _Tool {
  add,
  import,
  adapter,
  restore,
  picture,
  calendar,
  systemCalendar,
  json,
}

class ScheduleTools extends StatefulWidget {
  const ScheduleTools({super.key, required this.week, required this.day});
  final int week;
  final int day;

  @override
  State<ScheduleTools> createState() => _ScheduleToolsState();
}

class _ScheduleToolsState extends State<ScheduleTools> {
  bool _exporting = false;

  Future<void> _select(_Tool tool) async {
    final store = context.read<SettingsStore>();
    if (tool == _Tool.add) {
      await openScheduleEditor(context, week: widget.week, day: widget.day);
      return;
    }
    if (tool == _Tool.import) {
      await _importSchedule();
      return;
    }
    if (tool == _Tool.adapter) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const ShiguangAdapterPage()),
      );
      return;
    }
    if (tool == _Tool.restore) {
      final entries = store.edits
          .series(store.originalSchedule)
          .values
          .where((c) => store.edits.hidden.contains(c.editId));
      final id = await showModalBottomSheet<String>(
        context: context,
        useSafeArea: true,
        builder: (context) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              const ListTile(title: Text('恢复已隐藏的课程和活动')),
              for (final c in entries)
                ListTile(
                  title: Text(c.name),
                  subtitle: Text(
                    '${ScheduleData.weekdayNames[c.day - 1]} · ${c.periodLabel} ${c.room}',
                  ),
                  trailing: const Icon(Icons.visibility_outlined),
                  onTap: () => Navigator.pop(context, c.editId),
                ),
            ],
          ),
        ),
      );
      if (id != null && mounted) await _save(context, store.edits.restore(id));
      return;
    }
    final schedule = store.schedule;
    if (schedule == null || _exporting) return;
    final start =
        store.semesterStart ?? SemesterCalendar.defaultStart(schedule.semester);
    final week = widget.week;
    if (tool == _Tool.json) {
      setState(() => _exporting = true);
      try {
        final text = scheduleExchangeJson(schedule, store.semesterStart);
        final saved = await saveScheduleExport(
          '滁职通课表.json',
          Uint8List.fromList(utf8.encode(text)),
        );
        if (mounted) {
          _message(context, saved ? '已保存 滁职通课表.json' : '未保存文件');
        }
      } catch (_) {
        if (mounted) _message(context, '导出失败，请稍后重试');
      } finally {
        if (mounted) setState(() => _exporting = false);
      }
      return;
    }
    if (tool == _Tool.systemCalendar) {
      setState(() => _exporting = true);
      try {
        final events = scheduleSystemEvents(schedule, start);
        if (events.isEmpty) {
          if (mounted) _message(context, '暂无可写入系统日历的定时课程');
          return;
        }
        final count = await const MethodChannel('newclass/native')
            .invokeMethod<int>('addToSystemCalendar', events);
        if (mounted) {
          _message(context, '已写入系统日历：${count ?? 0} 个课程安排');
        }
      } on PlatformException catch (error) {
        if (mounted) {
          _message(
            context,
            error.code == 'permission_denied'
                ? '需要日历权限才能写入课程安排'
                : error.message ?? '写入系统日历失败',
          );
        }
      } catch (_) {
        if (mounted) _message(context, '写入系统日历失败');
      } finally {
        if (mounted) setState(() => _exporting = false);
      }
      return;
    }
    final picture = tool == _Tool.picture;
    setState(() => _exporting = true);
    try {
      final bytes = picture
          ? await scheduleWeekImage(schedule, start, week)
          : scheduleCalendar(schedule, start);
      final name = picture ? '第$week周课表.png' : '学期课表.ics';
      final saved = await saveScheduleExport(name, bytes);
      if (mounted) _message(context, saved ? '已保存 $name' : '未保存文件');
    } catch (_) {
      if (mounted) _message(context, '导出失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _importSchedule() async {
    if (_exporting) return;
    final store = context.read<SettingsStore>();
    Map<String, dynamic>? picked;
    try {
      picked = await const MethodChannel('newclass/native')
          .invokeMapMethod<String, dynamic>('pickScheduleImport');
    } catch (_) {
      if (mounted) _message(context, '无法打开文件选择器，请稍后重试');
      return;
    }
    if (picked == null || !mounted) return;
    final text = '${picked['text'] ?? ''}';
    final name = '${picked['name'] ?? '课表文件'}';
    late final ScheduleImportResult parsed;
    try {
      parsed = parseScheduleExchange(text);
    } on FormatException catch (error) {
      if (mounted) _message(context, '导入失败：${error.message}');
      return;
    } catch (_) {
      if (mounted) _message(context, '导入失败：文件内容不完整');
      return;
    }
    final existing = store.schedule;
    if (existing != null && existing.courses.isNotEmpty) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('替换当前课表？'),
          content: Text(
            '将用“$name”中的 ${parsed.courseCount} 门课程替换现有 '
            '${existing.courses.length} 门课程，旧的手动调课和隐藏记录会一并清除。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('替换并导入'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    setState(() => _exporting = true);
    try {
      await store.importSchedule(
        parsed.data,
        semesterStart: parsed.semesterStart,
      );
      if (mounted) {
        _message(context, '已从${parsed.source}导入 ${parsed.courseCount} 门课程');
      }
    } catch (_) {
      if (mounted) _message(context, '导入失败，课表未能保存');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<SettingsStore>();
    if (_exporting) {
      return const SizedBox.square(
        dimension: 48,
        child: Center(
          child: SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    return PopupMenuButton<_Tool>(
      tooltip: '课表工具',
      icon: const Icon(Icons.more_horiz_rounded),
      onSelected: _select,
      itemBuilder: (_) => [
        const PopupMenuItem(value: _Tool.add, child: Text('添加课程或活动')),
        const PopupMenuItem(
          value: _Tool.import,
          child: Text('导入课表（滁职通 / 拾光 JSON）'),
        ),
        const PopupMenuItem(
          value: _Tool.adapter,
          child: Text('教务导入（拾光适配仓库）'),
        ),
        if (store.edits.hidden.isNotEmpty &&
            store.edits
                .series(store.originalSchedule)
                .keys
                .any(store.edits.hidden.contains))
          const PopupMenuItem(value: _Tool.restore, child: Text('恢复隐藏')),
        if (store.schedule case final schedule?) ...[
          const PopupMenuDivider(),
          if (schedule.fetchedAt.millisecondsSinceEpoch != 0)
            PopupMenuItem(
              enabled: false,
              child: Text(
                '上次同步 ${DateFormat('M.d HH:mm').format(schedule.fetchedAt)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          PopupMenuItem(
            value: _Tool.picture,
            child: Text('导出第 ${widget.week} 周图片'),
          ),
          PopupMenuItem(
            value: _Tool.calendar,
            enabled: store.schedule!.courses.isNotEmpty,
            child: const Text('导出学期日历 (.ics)'),
          ),
          PopupMenuItem(
            value: _Tool.systemCalendar,
            enabled: store.schedule!.courses.isNotEmpty,
            child: const Text('导入课程到系统日历'),
          ),
          const PopupMenuItem(value: _Tool.json, child: Text('导出课表备份 (.json)')),
        ],
      ],
    );
  }
}

void _message(BuildContext context, String message) =>
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));

Future<bool> _save(BuildContext context, ScheduleEdits edits) =>
    saveScheduleEdits(context, edits);

class CourseActions extends StatelessWidget {
  const CourseActions({super.key, required this.course, required this.week});
  final Course course;
  final int week;

  @override
  Widget build(BuildContext context) {
    final store = context.watch<SettingsStore>();
    final id = course.editId;
    final edits = store.edits;
    final local = edits.added.containsKey(id);
    final series = edits.series(store.originalSchedule)[id];
    if (series == null ||
        !(store.schedule?.courses.contains(course) ?? false)) {
      return const Text('课表已更新，请重新打开');
    }
    if (course.makeupFrom case final source?) {
      return Text(
        '按 ${source.month} 月 ${source.day} 日的课表补课。请在课表设置的“调休与补课”中修改或撤销。',
      );
    }
    Future<void> edit(bool once) async {
      final saved = await openScheduleEditor(
        context,
        week: week,
        day: once ? course.day : series.day,
        course: once ? course : series,
        series: series,
        once: once,
      );
      if (saved && context.mounted) Navigator.pop(context);
    }

    Future<void> change(ScheduleEdits value, {String? confirm}) async {
      if (confirm != null) {
        final ok = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(confirm),
            content: Text('“${series.name}”的全部周次及单次调课都会受到影响。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('确定'),
              ),
            ],
          ),
        );
        if (ok != true || !context.mounted || store.edits != edits) return;
      }
      if (await _save(context, value) && context.mounted) {
        Navigator.pop(context);
      }
    }

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        FilledButton.tonal(
          onPressed: () => edit(false),
          child: const Text('编辑全部周次'),
        ),
        OutlinedButton(
          onPressed: () => edit(true),
          child: Text(course.movedFromWeek == null ? '单次调课' : '修改本次调课'),
        ),
        if (course.movedFromWeek case final int w)
          TextButton(
            onPressed: () => change(edits.undoMove(id, w)),
            child: const Text('撤销本次调课'),
          ),
        TextButton(
          onPressed: () => change(edits.hide(id), confirm: '隐藏全部周次？可在课表工具中恢复'),
          child: const Text('隐藏'),
        ),
        if (local)
          TextButton(
            onPressed: () => change(edits.delete(id), confirm: '删除这项日程？'),
            child: Text(
              '删除',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          )
        else if (edits.modified(id))
          TextButton(
            onPressed: () => change(edits.reset(id), confirm: '恢复教务课表中的内容？'),
            child: const Text('恢复原课表'),
          ),
      ],
    );
  }
}
