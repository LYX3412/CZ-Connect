import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:newclass/features/campus/campus_home_page.dart';

void main() {
  const channel = MethodChannel('newclass/native');
  TestWidgetsFlutterBinding.ensureInitialized();
  late final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  testWidgets('campus page opens WeCom through the native bridge', (
    tester,
  ) async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'openWeCom') return true;
      return null;
    });
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: CampusHomePage())),
    );
    await tester.tap(find.byKey(const ValueKey('open-wecom')));
    await tester.pumpAndSettle();
    expect(calls, ['openWeCom']);
    expect(find.textContaining('未能打开企业微信'), findsNothing);
    expect(find.textContaining('维护中，请使用企业微信端'), findsWidgets);
  });

  testWidgets('campus page explains when no WeCom target can be opened', (
    tester,
  ) async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'openWeCom') return false;
      return null;
    });
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: CampusHomePage())),
    );
    final fallback = find.text('前往企业微信办理');
    await tester.scrollUntilVisible(
      fallback,
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(fallback);
    await tester.pumpAndSettle();
    await tester.tap(fallback);
    await tester.pumpAndSettle();
    expect(calls, contains('openWeCom'));
    expect(find.text('未能打开企业微信，请确认已安装企业微信并重试'), findsOneWidget);
  });

  testWidgets('platform error while opening WeCom is handled as a fallback', (
    tester,
  ) async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'openWeCom') {
        throw PlatformException(code: 'activity_missing');
      }
      return null;
    });
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: CampusHomePage())),
    );
    await tester.tap(find.byKey(const ValueKey('open-wecom')));
    await tester.pumpAndSettle();
    expect(find.text('未能打开企业微信，请确认已安装企业微信并重试'), findsOneWidget);
  });
}
