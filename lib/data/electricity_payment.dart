import 'package:flutter/services.dart';

/// 学校官方电费入口（掌上能效 → 能源易支付）。
///
/// 与学校旧电控查询接口相互独立：本应用只打开该入口，不登录缴费账户，
/// 不读取、转发或保存任何支付凭据。
const officialElectricityPortalUrl =
    'http://218.23.237.236:8088/H5/#/pages/Portal/Portal';

enum ElectricityPaymentLaunchResult {
  /// 已把官方入口交给支付宝打开；不代表缴费成功。
  alipayRequested,

  /// 未能直接唤起支付宝，已退回系统浏览器打开官方入口。
  browserFallbackOpened,

  /// 已用系统浏览器打开官方入口。
  browserOpened,

  /// 没有可用应用或系统阻止了打开。
  failed,
}

// 原生端只接受这两个固定入口，不开放任意 URL 或支付参数。
const _channel = MethodChannel('newclass/native');

/// 尝试用支付宝打开学校官方缴费入口；没有可用支付宝时自动退回浏览器。
Future<ElectricityPaymentLaunchResult> openElectricityPortalInAlipay() async {
  try {
    final result = await _channel.invokeMethod<String>(
      'openElectricityPayment',
    );
    return switch (result) {
      'alipay' => ElectricityPaymentLaunchResult.alipayRequested,
      'browser' => ElectricityPaymentLaunchResult.browserFallbackOpened,
      _ => ElectricityPaymentLaunchResult.failed,
    };
  } on PlatformException {
    return ElectricityPaymentLaunchResult.failed;
  } on MissingPluginException {
    return ElectricityPaymentLaunchResult.failed;
  }
}

/// 直接用系统浏览器打开学校官方缴费入口。
Future<ElectricityPaymentLaunchResult> openElectricityPortalInBrowser() async {
  try {
    final result = await _channel.invokeMethod<String>(
      'openElectricityPortalInBrowser',
    );
    return result == 'browser' || result == 'browserOpened'
        ? ElectricityPaymentLaunchResult.browserOpened
        : ElectricityPaymentLaunchResult.failed;
  } on PlatformException {
    return ElectricityPaymentLaunchResult.failed;
  } on MissingPluginException {
    return ElectricityPaymentLaunchResult.failed;
  }
}
