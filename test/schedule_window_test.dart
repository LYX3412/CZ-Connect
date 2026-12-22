import 'package:flutter_test/flutter_test.dart';
import 'package:newclass/core/schedule/sync_window.dart';
import 'package:newclass/core/storage/settings_store.dart';

void main() {
  test('course sync has no Beijing-time night restriction', () {
    for (final hour in List.generate(24, (i) => i)) {
      final instant = DateTime.utc(2026, 12, 14, hour);
      expect(ScheduleWindow.paused(instant), isFalse);
    }
    final morning = DateTime.utc(2026, 12, 14, 22);
    final night = DateTime.utc(2026, 12, 14, 16, 4);
    expect(ScheduleWindow.untilMorning(morning), const Duration(hours: 1));
    expect(
      SettingsStore.scheduleAutoSyncDue(
        now: morning,
        fetchedAt: null,
        lastAttempt: night,
      ),
      isFalse,
    );
    expect(
      SettingsStore.scheduleAutoSyncDue(
        now: night.add(const Duration(hours: 24)),
        fetchedAt: null,
        lastAttempt: night,
      ),
      isTrue,
    );
  });
}
