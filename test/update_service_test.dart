import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:newclass/data/update_service.dart';
import 'package:newclass/features/update/update_preferences.dart';

void main() {
  test('release metadata uses the public CZ-Connect repository', () {
    final route = UpdateRoute.automatic;
    final version = route.asset('version.json');
    final apk = route.asset('czconnect.apk');

    expect(
      version.toString(),
      'https://v4.gh-proxy.org/https://github.com/LYX3412/CZ-Connect/releases/latest/download/version.json',
    );
    expect(
      apk.path,
      '/https://github.com/LYX3412/CZ-Connect/releases/latest/download/czconnect.apk',
    );
    expect(apk.host, isNot('github.com'));
    expect(
      const UpdateInfo(
        versionName: '2.6.0',
        versionCode: 64,
        apk: 'czconnect.apk',
        sha256:
            '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
        size: 26000000,
        notes: '正式版',
      ).downloadUrl,
      contains('github.com/LYX3412/CZ-Connect'),
    );
  });

  test('metadata validates the renamed package and signing hash', () {
    Map<String, dynamic> valid() => <String, dynamic>{
      'versionName': '2.6.0',
      'versionCode': 64,
      'apk': 'czconnect.apk',
      'sha256':
          '0123456789ABCDEF0123456789abcdef0123456789abcdef0123456789abcdef',
      'size': 26000000,
      'notes': '正式版',
      'publishedAt': '2026-12-23T00:00:00Z',
    };

    final info = UpdateInfo.fromJson(valid());
    expect(info.versionName, '2.6.0');
    expect(info.apk, 'czconnect.apk');
    expect(info.sha256, startsWith('0123456789abcdef'));

    expect(
      () => UpdateInfo.fromJson(valid()..['apk'] = 'newclass.apk'),
      throwsA(isA<UpdateException>()),
    );
    expect(
      () => UpdateInfo.fromJson(valid()..['sha256'] = 'not-a-sha256'),
      throwsA(isA<UpdateException>()),
    );
  });

  test('automatic checks are a no-op in the test build', () async {
    await checkAutomaticUpdate(_FakeBuildContext());
  });

  testWidgets('the old update preferences panel renders nothing', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: UpdatePreferences())),
    );
    expect(find.byType(UpdatePreferences), findsOneWidget);
    expect(find.textContaining('更新'), findsNothing);
    expect(find.byType(ButtonStyleButton), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

class _FakeBuildContext implements BuildContext {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
