import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:newclass/core/accounts/campus_accounts.dart';
import 'package:newclass/core/storage/settings_store.dart';
import 'package:newclass/features/settings/settings_screen.dart';
import 'package:newclass/theme/app_theme.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Finder field(String label) => find.byWidgetPredicate(
    (widget) => widget is TextField && widget.decoration?.labelText == label,
  );

  Future<(SettingsStore, FakeCredentialStore)> pumpSettings(
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final credentials = FakeCredentialStore();
    final store = SettingsStore(
      await SharedPreferences.getInstance(),
      credentials,
    );
    await store.load();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: store,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: SettingsScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (store, credentials);
  }

  Future<void> openVault(WidgetTester tester) async {
    await tester.tap(find.text('本地账户库').last);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'vault is one collection entry and only lists the two extra services',
    (tester) async {
      final (store, _) = await pumpSettings(tester);
      await store.saveCampusAccount(
        CampusAccountSystem.secondClassroom,
        account: '20260002',
        password: '',
      );
      await store.saveCampusAccount(
        CampusAccountSystem.finance,
        account: '20260003',
        password: 'finance-pass',
      );
      await tester.pumpAndSettle();

      // The root settings page only shows a summary row; it does not inline
      // or separately list any vault entry.
      expect(find.text('本地账户库'), findsNWidgets(2));
      expect(find.text('2 个系统已保存'), findsOneWidget);
      expect(find.text('20260003 · 已存密码'), findsNothing);
      expect(find.text('财务缴费'), findsNothing);
      expect(find.text('教务登录'), findsOneWidget);

      await openVault(tester);
      expect(find.byType(AppBar), findsOneWidget);
      expect(find.text('教务系统'), findsNothing);
      expect(find.text('第二课堂'), findsOneWidget);
      expect(find.text('财务缴费'), findsOneWidget);
      expect(find.text('20260002 · 未存密码'), findsOneWidget);
      expect(find.text('20260003 · 已存密码'), findsOneWidget);
      expect(
        find.text('仅保存在本机安全存储 · 打开对应系统时自动填入登录页 · 不会自动提交或支付 · 不参与同步或导出'),
        findsOneWidget,
      );

      await tester.tap(find.text('财务缴费'));
      await tester.pumpAndSettle();
      expect(find.text('财务缴费 · 本地账户'), findsOneWidget);
      expect(
        tester.widget<TextField>(field('账号')).controller?.text,
        '20260003',
      );
      final passwordFinder = field('密码（可留空，仅预填账号）');
      expect(
        tester.widget<TextField>(passwordFinder).controller?.text,
        'finance-pass',
      );
      expect(tester.widget<TextField>(passwordFinder).obscureText, isTrue);

      await tester.tap(find.byTooltip('显示密码'));
      await tester.pump();
      expect(tester.widget<TextField>(passwordFinder).obscureText, isFalse);
      await tester.tap(find.byTooltip('隐藏密码'));
      await tester.pump();

      await tester.enterText(field('账号'), '  20269999  ');
      await tester.enterText(passwordFinder, 'new-secret');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(find.text('财务缴费 · 本地账户'), findsNothing);
      expect(
        store.campusAccountFor(CampusAccountSystem.finance),
        const CampusAccount(account: '20269999', password: 'new-secret'),
      );
      expect(find.text('20269999 · 已存密码'), findsOneWidget);
    },
  );

  testWidgets(
    'clearing a saved local login asks first and only removes that service',
    (tester) async {
      final (store, credentials) = await pumpSettings(tester);
      await store.saveCampusAccount(
        CampusAccountSystem.finance,
        account: '20260003',
        password: 'finance-pass',
      );
      await store.saveCampusAccount(
        CampusAccountSystem.secondClassroom,
        account: '20260002',
        password: '',
      );
      await tester.pumpAndSettle();
      await openVault(tester);
      expect(find.text('20260003 · 已存密码'), findsOneWidget);
      expect(find.text('20260002 · 未存密码'), findsOneWidget);

      await tester.tap(find.text('财务缴费'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('清除财务缴费的本地账户'));
      await tester.tap(find.text('清除财务缴费的本地账户'));
      await tester.pumpAndSettle();
      expect(find.text('清除财务缴费的本地账户？'), findsOneWidget);

      // Cancelling keeps both the sheet contents and the stored credentials.
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(TextButton, '取消'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        store.campusAccountFor(CampusAccountSystem.finance).hasPassword,
        isTrue,
      );
      expect(find.text('财务缴费 · 本地账户'), findsOneWidget);

      await tester.ensureVisible(find.text('清除财务缴费的本地账户'));
      await tester.tap(find.text('清除财务缴费的本地账户'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(TextButton, '清除'),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        store.campusAccountFor(CampusAccountSystem.finance).isEmpty,
        isTrue,
      );
      expect(
        credentials.campusLogins.containsKey(CampusAccountSystem.finance),
        isFalse,
      );
      expect(
        store.campusAccountFor(CampusAccountSystem.secondClassroom),
        const CampusAccount(account: '20260002'),
      );
      expect(find.text('20260002 · 未存密码'), findsOneWidget);
      expect(find.text('财务缴费 · 本地账户'), findsNothing);
    },
  );
}
