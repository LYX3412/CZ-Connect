import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:newclass/features/settings/about_page.dart';

void main() {
  const channel = MethodChannel('newclass/native');

  testWidgets('shows CZConnect, its repository and upstream credits', (
    tester,
  ) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final externalLinks = <Object?>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'appVersion') {
        return <String, dynamic>{'name': '1.8.0', 'code': 37};
      }
      if (call.method == 'openExternalUrl') {
        externalLinks.add(call.arguments['url']);
        return true;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await tester.pumpWidget(const MaterialApp(home: AboutPage()));
    await tester.pumpAndSettle();

    expect(find.text('关于滁职通'), findsWidgets);
    expect(find.text('滁职通'), findsOneWidget);
    expect(find.text('CZConnect'), findsOneWidget);
    expect(find.text('滁职通 1.8.0 (37)'), findsOneWidget);
    expect(find.text('Hello'), findsNothing);
    expect(find.text('认识开发者'), findsNothing);
    expect(find.textContaining('独立开发'), findsNothing);

    final current = find.text('开源作者 · LYX3412');
    await tester.scrollUntilVisible(
      current,
      180,
      scrollable: find.byType(Scrollable),
    );
    expect(current, findsOneWidget);
    expect(find.text('CZ-Connect'), findsOneWidget);

    final currentLink = find.text('查看 CZ-Connect 项目主页');
    await tester.ensureVisible(currentLink);
    await tester.pumpAndSettle();
    await tester.tap(currentLink);
    await tester.pumpAndSettle();
    expect(externalLinks, ['https://github.com/LYX3412/CZ-Connect']);

    final first = find.text('开源作者 · adnogpu');
    await tester.scrollUntilVisible(
      first,
      180,
      scrollable: find.byType(Scrollable),
    );
    expect(first, findsOneWidget);
    expect(find.text('newclass'), findsOneWidget);

    final second = find.text('开源作者 · XingHeYuZhuan / shiguangschedule');
    await tester.scrollUntilVisible(
      second,
      180,
      scrollable: find.byType(Scrollable),
    );
    expect(second, findsOneWidget);
    expect(find.text('拾光课程表'), findsOneWidget);

    final firstLink = find.text('查看 adnogpu 的 newclass');
    await tester.ensureVisible(firstLink);
    await tester.pumpAndSettle();
    await tester.tap(firstLink);
    await tester.pumpAndSettle();
    expect(externalLinks, [
      'https://github.com/LYX3412/CZ-Connect',
      'https://github.com/adnogpu/newclass',
    ]);

    final secondLink = find.text('查看拾光课程表项目');
    await tester.ensureVisible(secondLink);
    await tester.pumpAndSettle();
    await tester.tap(secondLink);
    await tester.pumpAndSettle();
    expect(externalLinks, [
      'https://github.com/LYX3412/CZ-Connect',
      'https://github.com/adnogpu/newclass',
      'https://github.com/ShiguangSchedule/shiguangschedule',
    ]);
  });
}
