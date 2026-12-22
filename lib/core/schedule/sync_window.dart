/// Course fetching no longer has a night-time restriction. The helpers stay
/// available for the educational adapters and any scheduled refresh jobs.
abstract final class ScheduleWindow {
  static const message = '教务同步已恢复，请重试';

  static bool paused(DateTime instant) => false;

  static Duration untilMorning(DateTime instant) => const Duration(hours: 1);
}
