import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'core/background/background_tasks.dart';
import 'core/usage_tracker.dart';
import 'core/ui/app_ui.dart' show AppHaptics;
import 'features/schedule/cat_profile.dart';
import 'core/schedule/sync_window.dart';
import 'core/storage/settings_store.dart';
import 'core/widgets/widget_bridge.dart';
import 'core/widgets/widget_data.dart';
import 'data/electricity_service.dart';
import 'data/schedule_service.dart';
import 'features/calendar/campus_calendar.dart';
import 'features/tasks/tasks.dart';
import 'features/schedule/insights.dart';
import 'features/weather/weather_service.dart';
import 'theme/app_background.dart';
import 'theme/appearance.dart';
import 'features/campus/campus_home_page.dart';
import 'features/campus/campus_screen.dart';
import 'features/schedule/schedule_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/setup/setup_screen.dart';
import 'features/study/study_screen.dart';
import 'features/update/update_preferences.dart';
import 'theme/app_theme.dart';

part 'main_shell.dart';

class NewClassApp extends StatefulWidget {
  const NewClassApp({
    super.key,
    required this.store,
    required this.electricityService,
    required this.scheduleService,
    required this.widgets,
    this.enablePlatformServices = true,
    this.now = DateTime.now,
    this.usage,
  });

  final SettingsStore store;
  final ElectricityService electricityService;
  final ScheduleService scheduleService;
  final WidgetPublisher widgets;
  final bool enablePlatformServices;
  final UsageTracker? usage;
  final DateTime Function() now;

  @override
  State<NewClassApp> createState() => _NewClassAppState();
}

enum _MainTab { today, week, study, life, campus, settings }

typedef _Destination = ({_MainTab main, CampusTab campus});

class _NewClassAppState extends State<NewClassApp> with WidgetsBindingObserver {
  final _destination = ValueNotifier<_Destination>((
    main: _MainTab.today,
    campus: CampusTab.overview,
  ));
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  StreamSubscription<Uri?>? _widgetClickSubscription;

  final _taskShares = TaskShareReceiver();
  Timer? _morningSync;
  int? _lastRevision;
  bool _openedFromShortcut = false;

  void _onIdentityChanged() {
    if (_lastRevision == widget.store.revision) return;
    _lastRevision = widget.store.revision;
    unawaited(syncTasks(widget.store).catchError((_) {}));
  }

  void _refreshPlanner() {
    if (!widget.enablePlatformServices) return;
    _lastRevision = null;
    _onIdentityChanged();
    unawaited(refreshCalendar().catchError((_) {}));
    unawaited(refreshWeatherIfNeeded().catchError((_) {}));
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.enablePlatformServices) {
      widget.store.addListener(_onIdentityChanged);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_mobile) {
          widget.usage?.foreground(
            WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
          );
          unawaited(syncWidgetPalette());
          unawaited(AppHaptics.requestPermission());
        }
        _refreshPlanner();
        unawaited(_initPlatform());
      });
    }
  }

  static const _launch = MethodChannel('newclass/launch');
  bool get _ios => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  bool get _mobile =>
      _ios || (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  Future<void> _initPlatform() async {
    if (!_mobile) return;
    _taskShares.start(_navigatorKey, widget.store);
    try {
      if (_ios) {
        _launch.setMethodCallHandler((call) async {
          if (mounted && call.method == 'open' && call.arguments is String) {
            _applyWidgetUri(Uri.tryParse(call.arguments as String));
          }
        });
        final initial = await _launch.invokeMethod<String>('ready');
        if (mounted && initial != null) _applyWidgetUri(Uri.tryParse(initial));
      } else {
        var receivedClick = false;
        _widgetClickSubscription = widgetClickStream().listen((uri) {
          if (!mounted || uri == null) return;
          receivedClick = true;
          _applyWidgetUri(uri);
        });
        final initial = await initialWidgetLaunch();
        if (!mounted) return;
        if (!receivedClick) _applyWidgetUri(initial);
      }
    } catch (_) {}
    try {
      await initBackgroundRefresh();
    } catch (_) {}
    try {
      await widget.store.reloadCaches(publish: true);
    } catch (_) {}
    if (widget.store.isConfigured) {
      _refreshScheduleSilently(reload: false);
      final context = _navigatorKey.currentState?.overlay?.context;
      if (!_openedFromShortcut &&
          !_taskShares.busy &&
          context != null &&
          context.mounted) {
        await checkAutomaticUpdate(context).catchError((_) {});
      }
    }
  }

  void _refreshScheduleSilently({bool reload = true}) {
    if (!widget.enablePlatformServices ||
        !_mobile ||
        !widget.store.isConfigured) {
      return;
    }
    _morningSync?.cancel();
    _morningSync = Timer(ScheduleWindow.untilMorning(DateTime.now()), () {
      if (mounted &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        _refreshScheduleSilently();
      }
    });
    unawaited(
      (reload ? widget.store.reloadCaches() : Future<void>.value())
          .then((_) => widget.scheduleService.maybeDailySilentSync())
          .catchError((_) => false),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_mobile && widget.enablePlatformServices) {
      widget.usage?.foreground(state == AppLifecycleState.resumed);
    }
    // Returning from the background is not a refresh gesture. Weather,
    // electricity and the schedule were already loaded on first entry; keep
    // their cached state and only let the visible widgets tick their clocks.
  }

  void _applyWidgetUri(Uri? uri) {
    if (uri?.scheme != 'newclass') return;
    _openedFromShortcut = true;
    final previous = _destination.value;
    _destination.value = switch (uri!.host) {
      'electricity' => (main: _MainTab.life, campus: CampusTab.electricity),
      'schedule' || 'cat' => (main: _MainTab.today, campus: previous.campus),
      'identity' => (main: _MainTab.life, campus: CampusTab.delivery),
      'study' => (main: _MainTab.study, campus: previous.campus),
      'week' => (main: _MainTab.week, campus: previous.campus),
      'pickup' => (main: _MainTab.life, campus: CampusTab.delivery),
      'settings' ||
      'update' => (main: _MainTab.settings, campus: previous.campus),
      _ => previous,
    };
    if (!widget.store.isConfigured) return;
    if (const {
      'calendar',
      'changes',
      'tasks',
      'update',
      'cat',
    }.contains(uri.host)) {
      unawaited(_openPlanner(uri.host));
    }
  }

  Future<void> _openPlanner(String host) async {
    await widget.store.reloadCaches();
    final navigator = _navigatorKey.currentState;
    if (!mounted || navigator == null || !widget.store.isConfigured) return;
    final overlay = navigator.overlay;
    if (host == 'update') {
      if (overlay != null) await openUpdateCenter(overlay.context);
      return;
    }
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => switch (host) {
          'calendar' => const CalendarPage(),
          'changes' => const ChangesPage(),
          'cat' => const CatProfilePage(),
          _ => const TasksPage(),
        },
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _morningSync?.cancel();
    widget.store.removeListener(_onIdentityChanged);
    _taskShares.dispose();
    widget.usage?.foreground(false);
    _widgetClickSubscription?.cancel();
    if (_ios && widget.enablePlatformServices) {
      _launch.setMethodCallHandler(null);
    }
    _destination.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        if (_mobile && widget.usage != null)
          ChangeNotifierProvider<UsageTracker>.value(value: widget.usage!),
        ChangeNotifierProvider<SettingsStore>.value(value: widget.store),
        Provider<ElectricityService>.value(value: widget.electricityService),
        Provider<ScheduleService>.value(value: widget.scheduleService),
        Provider<WidgetPublisher>.value(value: widget.widgets),
      ],
      child: ValueListenableBuilder<String>(
        valueListenable: appPalette,
        builder: (_, palette, _) => MaterialApp(
          title: '滁职通',
          debugShowCheckedModeBanner: false,
          navigatorKey: _navigatorKey,
          theme: AppTheme.light(palette),
          darkTheme: AppTheme.dark(palette),
          themeMode: ThemeMode.system,
          locale: const Locale('zh', 'CN'),
          supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          builder: (context, child) =>
              _GlobalTapFeedback(child: child ?? const SizedBox.shrink()),
          home: _RootGate(destination: _destination, now: widget.now),
        ),
      ),
    );
  }
}

/// Most controls in the app are custom InkWells rather than Material buttons,
/// so relying on a handful of individual onTap callbacks makes haptics feel
/// random. Listen at the root instead: every deliberate finger tap gives one
/// short tick, while scrolling and long presses are ignored.
class _GlobalTapFeedback extends StatefulWidget {
  const _GlobalTapFeedback({required this.child});
  final Widget child;

  @override
  State<_GlobalTapFeedback> createState() => _GlobalTapFeedbackState();
}

class _GlobalTapFeedbackState extends State<_GlobalTapFeedback> {
  final Map<int, ({Offset origin, DateTime started})> _taps = {};

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: (event) => _taps[event.pointer] = (
      origin: event.localPosition,
      started: DateTime.now(),
    ),
    onPointerMove: (event) {
      final down = _taps[event.pointer];
      if (down != null && (event.localPosition - down.origin).distance > 14) {
        _taps.remove(event.pointer);
      }
    },
    onPointerUp: (event) {
      final down = _taps.remove(event.pointer);
      if (down == null ||
          (event.localPosition - down.origin).distance > 14 ||
          DateTime.now().difference(down.started) >
              const Duration(milliseconds: 650)) {
        return;
      }
      unawaited(AppHaptics.tap());
    },
    onPointerCancel: (event) => _taps.remove(event.pointer),
    child: widget.child,
  );
}

class _RootGate extends StatelessWidget {
  const _RootGate({required this.destination, required this.now});

  final DateTime Function() now;

  final ValueNotifier<_Destination> destination;

  @override
  Widget build(BuildContext context) {
    return Selector<SettingsStore, bool>(
      selector: (_, store) => store.isConfigured,
      builder: (context, configured, _) {
        return AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 350),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          child: configured
              ? _MainShell(
                  key: const ValueKey('main'),
                  destination: destination,
                  now: now,
                )
              : const SetupScreen(key: ValueKey('setup')),
        );
      },
    );
  }
}
