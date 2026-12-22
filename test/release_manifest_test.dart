import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:newclass/data/update_service.dart';

void main() {
  test('v2.6.0 release manifest matches the public package and checksum', () {
    final file = File('version.json');
    expect(file.existsSync(), isTrue);
    final info = UpdateInfo.fromJson(
      jsonDecode(file.readAsStringSync()) as Map<String, dynamic>,
    );
    expect(info.versionName, '2.6.0');
    expect(info.versionCode, 2064);
    expect(info.apk, 'czconnect.apk');
    expect(info.size, 25556199);
    expect(
      info.sha256,
      '58c80398fe5329bfb26ea1ac4f9f48c0133eb49f25ba1b0a0b3fb64c55e5d3a9',
    );
    expect(info.notes, isNotEmpty);
    expect(info.history.single.versionName, '2.6.0');
    final apk = File('release/czconnect.apk');
    if (apk.existsSync()) {
      expect(apk.lengthSync(), info.size);
    }
  });
}
