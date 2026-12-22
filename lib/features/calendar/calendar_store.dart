import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/widgets/planner_bridge.dart';
import 'calendar_data.dart';

const _feedUrl =
    'https://raw.githubusercontent.com/adnogpu/newclass/calendar-data/calendar.json';

Future<String> _download() async {
  for (final prefix in ['', 'https://v4.gh-proxy.org/']) {
    final client = http.Client();
    try {
      final response = await client
          .send(http.Request('GET', Uri.parse('$prefix$_feedUrl')))
          .timeout(const Duration(seconds: 6));
      if (response.statusCode != 200) continue;
      final bytes = <int>[];
      await for (final chunk in response.stream.timeout(
        const Duration(seconds: 6),
      )) {
        if (bytes.length + chunk.length > 128 * 1024) {
          throw const FormatException();
        }
        bytes.addAll(chunk);
      }
      return utf8.decode(bytes);
    } on Exception {
      continue;
    } finally {
      client.close();
    }
  }
  throw const FormatException('无法下载校历');
}

class _DateOverride {
  const _DateOverride({required this.date, required this.end, this.weeks});

  final DateTime date;
  final DateTime end;
  final int? weeks;

  Map<String, dynamic> toJson() => {
    'date': dateKey(date),
    'end': dateKey(end),
    if (weeks != null) 'weeks': weeks,
  };
}

class CalendarStore extends ChangeNotifier {
  CalendarStore({
    this.download = _download,
    this.publish = publishCountdowns,
    this.clock = DateTime.now,
  }) {
    _rebuildYears();
  }
  static const cacheKey = 'calendar.feed.v1';
  static const customKey = 'calendar.custom.v1';
  static const overridesKey = 'calendar.overrides.v1';
  static const _attemptKey = 'calendar.attempt.v1';
  static const _successKey = 'calendar.success.v1';
  static const cacheKeys = [cacheKey, _attemptKey, _successKey];
  final Future<String> Function() download;
  final Future<void> Function(List<Map<String, dynamic>>) publish;
  final DateTime Function() clock;
  final _baseYears = {2026: CalendarYear.read(builtInYear)};
  final years = <int, CalendarYear>{};
  final _overrides = <String, _DateOverride>{};
  List<CalendarEvent> _custom = [];
  DateTime? updated;
  bool failed = false;
  bool _loaded = false;
  Future<void>? _loading;
  Future<void>? _refreshing;
  Future<void>? _publication;
  Timer? _midnight;

  bool get hasOverrides => _overrides.isNotEmpty;

  String _termKey(int year, int index) => 'term:$year:$index';
  String _eventKey(int year, int index) => 'event:$year:$index';

  /// Keeps downloaded/bundled data separate from the user's local date edits.
  /// A feed refresh therefore never silently throws away personal adjustments.
  void _rebuildYears() {
    final effective = <int, CalendarYear>{};
    for (final base in _baseYears.values) {
      final terms = <SchoolTerm>[];
      for (var i = 0; i < base.terms.length; i++) {
        final original = base.terms[i];
        final edit = _overrides[_termKey(base.year, i)];
        terms.add(
          edit == null
              ? original
              : (
                  start: edit.date,
                  end: edit.end,
                  weeks: edit.weeks ?? original.weeks,
                ),
        );
      }
      final events = <CalendarEvent>[];
      for (var i = 0; i < base.events.length; i++) {
        final original = base.events[i];
        final edit = _overrides[_eventKey(base.year, i)];
        events.add(
          edit == null
              ? original
              : CalendarEvent(
                  original.kind,
                  original.title,
                  edit.date,
                  end: edit.end,
                  tentative: original.tentative,
                ),
        );
      }
      effective[base.year] = CalendarYear(base.year, terms, events);
    }
    years
      ..clear()
      ..addAll(effective);
  }

  DateTime? _parseOverrideDate(Object? raw) {
    if (raw is! String) return null;
    final value = DateTime.tryParse(raw);
    if (value == null || dateKey(value) != raw) return null;
    return localDay(value);
  }

  void _readOverrides(SharedPreferences prefs) {
    _overrides.clear();
    try {
      final raw = jsonDecode(prefs.getString(overridesKey) ?? '{}');
      if (raw is! Map) return;
      for (final entry in raw.entries) {
        final key = '${entry.key}';
        final value = entry.value;
        if (!(key.startsWith('term:') || key.startsWith('event:')) ||
            value is! Map) {
          continue;
        }
        final date = _parseOverrideDate(value['date']);
        final end = _parseOverrideDate(value['end'] ?? value['date']);
        if (date == null || end == null || end.isBefore(date)) continue;
        if (date.year < 1900 ||
            date.year > 2200 ||
            end.year < 1900 ||
            end.year > 2200) {
          continue;
        }
        final rawWeeks = value['weeks'];
        final weeks = rawWeeks is int && rawWeeks >= 1 && rawWeeks <= 60
            ? rawWeeks
            : null;
        _overrides[key] = _DateOverride(date: date, end: end, weeks: weeks);
      }
    } catch (_) {
      // Damaged overrides fall back to the official dates.
      _overrides.clear();
    }
  }

  bool termOverridden(int year, int index) =>
      _overrides.containsKey(_termKey(year, index));

  bool eventOverridden(CalendarEvent event) {
    final position = locateSchoolEvent(event);
    return position != null &&
        _overrides.containsKey(_eventKey(position.year, position.index));
  }

  /// Finds the stable position of an effective school event in the base data.
  /// Local custom countdowns are edited through [save], not this method.
  ({int year, int index})? locateSchoolEvent(CalendarEvent event) {
    if (event.kind == EventKind.custom) return null;
    for (final year in years.values) {
      final index = year.events.indexWhere((item) => identical(item, event));
      final base = _baseYears[year.year];
      if (index >= 0 && base != null && index < base.events.length) {
        return (year: year.year, index: index);
      }
    }
    return null;
  }

  Future<void> _putOverride(String key, _DateOverride value) async {
    final prefs = await SharedPreferences.getInstance();
    final next = {..._overrides, key: value};
    final encoded = jsonEncode({
      for (final entry in next.entries) entry.key: entry.value.toJson(),
    });
    if (!await prefs.setString(overridesKey, encoded)) {
      throw StateError('保存失败');
    }
    _overrides
      ..clear()
      ..addAll(next);
    _rebuildYears();
    await _changed();
  }

  void _checkDates(DateTime start, DateTime end, {required String name}) {
    if (end.isBefore(start)) throw ArgumentError('$name结束日期不能早于开始日期');
    if (start.year < 1900 ||
        start.year > 2200 ||
        end.year < 1900 ||
        end.year > 2200) {
      throw ArgumentError('$name日期超出可保存范围');
    }
  }

  Future<void> saveTermDates({
    required int year,
    required int index,
    required DateTime start,
    required DateTime end,
  }) async {
    await load();
    final base = _baseYears[year];
    if (base == null || index < 0 || index >= base.terms.length) {
      throw StateError('学期不存在');
    }
    final first = localDay(start);
    final last = localDay(end);
    _checkDates(first, last, name: '学期');
    final totalDays = daysBetween(first, last) + 1;
    if (totalDays > 60 * 7) throw ArgumentError('学期时长不能超过 60 周');
    final weeks = (totalDays + 6) ~/ 7;
    await _putOverride(
      _termKey(year, index),
      _DateOverride(date: first, end: last, weeks: weeks),
    );
  }

  Future<void> saveEventDates({
    required int year,
    required int index,
    required DateTime start,
    required DateTime end,
  }) async {
    await load();
    final base = _baseYears[year];
    if (base == null || index < 0 || index >= base.events.length) {
      throw StateError('校历事项不存在');
    }
    final first = localDay(start);
    final last = localDay(end);
    _checkDates(first, last, name: '校历事项');
    await _putOverride(
      _eventKey(year, index),
      _DateOverride(date: first, end: last),
    );
  }

  Future<void> resetOverrides() async {
    await load();
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.remove(overridesKey)) throw StateError('恢复失败');
    _overrides.clear();
    _rebuildYears();
    await _changed();
  }

  SchoolTerm? term(String semester) {
    for (final entry in years.entries) {
      final prefix = '${entry.key}-${entry.key + 1}';
      if (semester == '$prefix-1') return entry.value.terms.first;
      if (semester == '$prefix-2') return entry.value.terms.last;
    }
    return null;
  }

  bool vacation(DateTime day) => years.values
      .expand((year) => year.events)
      .any((event) => event.kind == EventKind.vacation && event.active(day));

  List<CalendarEvent> events(DateTime day, {bool includePast = false}) {
    final result = [
      for (final year in years.values) ...year.events,
      ..._custom,
    ];
    if (!includePast) {
      result.removeWhere((event) => daysBetween(day, event.end) < 0);
    }
    result.sort((a, b) {
      final order = a.date.compareTo(b.date);
      if (order != 0) return order;
      return b.kind.index.compareTo(a.kind.index);
    });
    return result;
  }

  void _apply(CalendarFeed feed) {
    updated = feed.updated;
    for (final year in feed.years) {
      _baseYears[year.year] = year;
    }
    _rebuildYears();
  }

  Future<void> load() {
    if (_loaded) return Future.value();
    return _loading ??= _load().whenComplete(() => _loading = null);
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString(cacheKey);
    if (cached != null) {
      try {
        _apply(CalendarFeed.decode(cached));
      } catch (_) {
        // A damaged feed must never prevent loading personal events.
        failed = true;
      }
    }
    _readOverrides(prefs);
    _rebuildYears();
    await _readCustom(prefs);
    _loaded = true;
  }

  Future<void> reloadCustom() async {
    await _loading;
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    _readOverrides(prefs);
    _rebuildYears();
    await _readCustom(prefs);
  }

  Future<void> _readCustom(SharedPreferences prefs) async {
    _custom = [];
    try {
      final items = jsonDecode(prefs.getString(customKey) ?? '[]') as List;
      for (final item in items) {
        try {
          _custom.add(CalendarEvent.read(item, custom: true));
        } catch (_) {
          continue;
        }
      }
    } catch (_) {
      // Keep the school calendar available even with corrupt local settings.
    }
    await _changed();
  }

  Future<void> _changed() async {
    notifyListeners();
    final items = events(clock()).map((event) => event.toItem()).toList();
    // Preserve publication order when a download completes during an edit.
    final previous = _publication;
    final next = _publication = () async {
      await previous;
      try {
        await publish(items);
      } catch (_) {
        // The projection is retried on resume, independently of data storage.
      }
    }();
    await next;
    if (identical(_publication, next)) _publication = null;
  }

  Future<void> save({
    CalendarEvent? original,
    CalendarEvent? replacement,
  }) async {
    await load();
    final next = [..._custom];
    if (original != null) next.remove(original);
    if (replacement != null) next.add(replacement);
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(
      customKey,
      jsonEncode(next.map((e) => e.toItem()).toList()),
    )) {
      throw StateError('保存失败');
    }
    _custom = next;
    await _changed();
  }

  Future<void> clearCache() async {
    if (_refreshing != null) throw StateError('校历正在刷新');
    await (_refreshing = _clearFeed().whenComplete(() => _refreshing = null));
  }

  Future<void> _clearFeed() async {
    await _loading;
    final prefs = await SharedPreferences.getInstance();
    for (final key in cacheKeys) {
      if (!await prefs.remove(key)) throw StateError('校历缓存清理失败');
    }
    _baseYears
      ..clear()
      ..[2026] = CalendarYear.read(builtInYear);
    _rebuildYears();
    updated = null;
    failed = false;
    // Republish the built-in calendar together with personal countdowns.
    if (_loaded) {
      await _changed();
    } else {
      await load();
    }
  }

  Future<void> refresh({bool force = false}) =>
      _refreshing ??= _refresh(force).whenComplete(() => _refreshing = null);

  Future<void> _refresh(bool force) async {
    final loaded = _loaded;
    await load();
    if (loaded) await _changed();
    final prefs = await SharedPreferences.getInstance();
    final now = clock().toLocal();
    if (!force) {
      // The app owns midnight updates. Opening a page or refreshing manually
      // does not start a second clock or keep a disposed page alive.
      _midnight?.cancel();
      _midnight = Timer(
        DateTime(now.year, now.month, now.day + 1).difference(now),
        () async {
          await _refreshing;
          await refresh();
        },
      );
      final attempt = prefs.getInt(_attemptKey);
      final success = prefs.getInt(_successKey);
      if (attempt != null) {
        final elapsed = now.millisecondsSinceEpoch - attempt;
        final days = updated != null && attempt == success ? 7 : 1;
        if (elapsed >= 0 && elapsed < Duration(days: days).inMilliseconds) {
          return;
        }
      }
    }
    try {
      await prefs.setInt(_attemptKey, now.millisecondsSinceEpoch);
      await prefs.remove(_successKey);
      final raw = await download();
      final feed = CalendarFeed.decode(raw);
      if ((updated != null && feed.updated.isBefore(updated!)) ||
          feed.years.last.year < years.keys.last) {
        throw const FormatException('校历版本回退');
      }
      if (!await prefs.setString(cacheKey, raw)) throw StateError('保存失败');
      _apply(feed);
      await prefs.setInt(_successKey, now.millisecondsSinceEpoch);
      failed = false;
      await _changed();
    } catch (_) {
      failed = true;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _midnight?.cancel();
    super.dispose();
  }
}
