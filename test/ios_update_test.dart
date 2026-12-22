import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:newclass/core/app_version.dart';
import 'package:newclass/data/update_service.dart';

void main() {
  test('iOS shares the public CZ-Connect update route', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    expect(AppVersion.isIOS, isTrue);
    expect(
      UpdateRoute.automatic.asset('czconnect.apk').path,
      '/https://github.com/LYX3412/CZ-Connect/releases/latest/download/czconnect.apk',
    );
  });
}
