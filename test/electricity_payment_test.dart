import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:newclass/data/electricity_payment.dart';
import 'package:newclass/features/electricity/widgets/electricity_summary_card.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('newclass/native');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('Alipay launch uses the fixed native method and maps results', () async {
    final methods = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      methods.add(call.method);
      return 'alipay';
    });

    expect(
      await openElectricityPortalInAlipay(),
      ElectricityPaymentLaunchResult.alipayRequested,
    );
    expect(methods, ['openElectricityPayment']);

    messenger.setMockMethodCallHandler(channel, (call) async => 'browser');
    expect(
      await openElectricityPortalInAlipay(),
      ElectricityPaymentLaunchResult.browserFallbackOpened,
    );
  });

  test('browser launch and failures map to the right UI states', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => 'browserOpened',
    );
    expect(
      await openElectricityPortalInBrowser(),
      ElectricityPaymentLaunchResult.browserOpened,
    );

    messenger.setMockMethodCallHandler(
      channel,
      (call) async => throw PlatformException(code: 'failed'),
    );
    expect(
      await openElectricityPortalInAlipay(),
      ElectricityPaymentLaunchResult.failed,
    );
    expect(
      await openElectricityPortalInBrowser(),
      ElectricityPaymentLaunchResult.failed,
    );
  });

  testWidgets('payment buttons stay wired to Alipay and browser actions', (
    tester,
  ) async {
    var alipay = 0;
    var browser = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ElectricitySummaryCard(
            balance: null,
            room: null,
            roomLabel: '未设置房间',
            updatedLabel: '',
            loading: false,
            onRefresh: () {},
            paymentOpening: false,
            onAlipay: () => alipay++,
            onOpenInBrowser: () => browser++,
          ),
        ),
      ),
    );

    await tester.tap(find.text('用支付宝打开缴费页'));
    await tester.tap(find.text('用浏览器打开官方缴费页'));
    await tester.pump();

    expect(alipay, 1);
    expect(browser, 1);
    expect(find.textContaining('缴费只打开学校官方入口'), findsOneWidget);
  });
}
