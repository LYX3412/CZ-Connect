import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:newclass/data/electricity_api.dart';
import 'package:sm_crypto/sm_crypto.dart';

const _base = 'https://energy.example.test/ICBS_V2_Server';
const _publicKey =
    '04b238b7d42c87a25e1a4eaddca81e8f33fd95773ccd471408e4195db62aa4085'
    'f6e0a3b695cad8d60acece1af348f534b7f72d312f2966b144248c9c590c930fc';
const _amountError = '官方页面未返回可识别的剩余金额';

late final String _encryptedP1;
late final String _encryptedP2;

http.Response _json(Object data) => http.Response.bytes(
  utf8.encode(jsonEncode(data)),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Map<String, dynamic> _ok(Map<String, dynamic> data) => {
  'Code': 0,
  'Mess': '',
  'Data': data,
};

Map<String, dynamic> _room(String id, String name) => {
  'RoomNo': id,
  'RoomName': name,
};

Map<String, dynamic> _architecture() => {
  'Code': 0,
  'Mess': '',
  'Data': {
    'architectureInfoList': [
      {
        'ArchitectureID': 'B20',
        'ArchitectureName': '1号宿舍楼',
        'ArchitectureStorys': 6,
      },
      {
        'ArchitectureID': 'B21',
        'ArchitectureName': '2号宿舍楼',
        'ArchitectureStorys': 6,
      },
      {
        'ArchitectureID': 'B22',
        'ArchitectureName': '7号宿舍楼',
        'ArchitectureStorys': 12,
      },
    ],
  },
};

MockClient _client({
  bool failArchitecture = false,
  bool invalidAmount = false,
  bool noMeter = false,
  bool expireOnce = false,
}) {
  var expired = false;
  final auth = _ok({
    'access_Jwt': 'fixture-token',
  });
  return MockClient((request) async {
    final path = request.url.path;
    if (path.endsWith('/v1/Authentication/GetAP')) {
      return _json(_ok({'P1': _encryptedP1, 'P2': _encryptedP2}));
    }
    if (path.endsWith('/v3/XINTFLg/SpecialSignIn')) {
      return _json(auth);
    }
    if (failArchitecture) {
      return _json({'Code': 500, 'Mess': '系统维护中'});
    }
    if (path.endsWith('/v3/XINTF/GetArchitectureInfo')) {
      expect(request.url.queryParameters['AreaID'], '0002');
      expect(request.headers['Authorization'], 'Bearer fixture-token');
      return _json(_architecture());
    }
    if (path.endsWith('/v3/XINTF/GetRoomInfo')) {
      final build = request.url.queryParameters['ArchitectureID'];
      final floor = request.url.queryParameters['Floor'];
      if (build == 'B20' && floor == '1') {
        return _json(_ok({'roomInfoList': [_room('00001028', '101'), _room('00001029', '102')]}));
      }
      if (build == 'B20' && floor == '5') {
        return _json(_ok({'roomInfoList': [_room('00001506', '506')]}));
      }
      if (build == 'B21' && floor == '1') {
        return _json(_ok({'roomInfoList': [_room('00002101', '101')]}));
      }
      return _json(_ok({'roomInfoList': <Object>[]}));
    }
    if (path.endsWith('/v3/XINTF/GetRoomMeterInfo')) {
      expect(request.url.queryParameters['RoomID'], isNotEmpty);
      return _json(_ok({
        'meterList': noMeter
            ? <Object>[]
            : [
                {'meterId': '3002.001123.1'},
              ],
      }));
    }
    if (path.endsWith('/v3/XINTF/GetReserve')) {
      if (expireOnce && !expired) {
        expired = true;
        return _json({'Code': 401, 'Mess': '登录已过期'});
      }
      expect(request.url.queryParameters['MeterID'], '3002.001123.1');
      return _json(_ok({
        'remainPower': invalidAmount ? '暂无数据' : '0.00',
        'remainName': '元',
        'ZVlaue': '22355.57',
        'unit': '度',
        'state': '单相电表-在线',
        'readTime': '2026-12-21 23:51:36',
      }));
    }
    return http.Response('not found', 404);
  });
}

void main() {
  setUpAll(() {
    _encryptedP1 = SM2.encrypt(data: 'fixture-p1', publicKey: _publicKey);
    _encryptedP2 = SM2.encrypt(data: 'fixture-p2', publicKey: _publicKey);
  });

  test('resolves a room in the chosen building and maps official fields', () async {
    final api = ElectricityApi(client: _client(), baseUrl: _base);
    final room = await api.findRoom('101', buildFilter: '1');
    expect(room.buildName, '1号宿舍楼');
    expect(room.buildid, 'B20');
    expect(room.floorid, '1');
    expect(room.floorName, '1楼');
    expect(room.roomid, '00001028');
    expect(room.roomName, '101');
    expect(room.roomNo, '101');
    expect(room.sysid, ElectricityApi.energySysId);
    api.close();
  });

  test('accepts an explicit building prefix without another request', () async {
    final api = ElectricityApi(client: _client(), baseUrl: _base);
    final room = await api.findRoom('2-101');
    expect(room.buildName, '2号宿舍楼');
    expect(room.buildid, 'B21');
    expect(room.roomNo, '2-101');
    api.close();
  });

  test('reports ambiguous rooms instead of guessing a building', () async {
    final api = ElectricityApi(client: _client(), baseUrl: _base);
    await expectLater(
      api.findRoom('101'),
      throwsA(
        isA<AmbiguousRoomException>().having(
          (error) => error.candidates.map((room) => room.buildid),
          'candidate buildings',
          ['B20', 'B21'],
        ),
      ),
    );
    api.close();
  });

  test('queries the room meter and reports balance separately from reading', () async {
    final api = ElectricityApi(client: _client(), baseUrl: _base);
    final room = await api.findRoom('101', buildFilter: '1');
    final balance = await api.queryBalance(room);
    expect(balance.amount, '0.00');
    expect(balance.displayAmount, '0');
    expect(balance.currency, '元');
    expect(balance.meterReading, '22355.57');
    expect(balance.displayMeterReading, '22355.57');
    expect(balance.meterReadingUnit, '度');
    expect(balance.meterState, '单相电表-在线');
    expect(balance.meterReadTime, '2026-12-21 23:51:36');
    expect(balance.room?.roomid, '00001028');
    api.close();
  });

  test('rejects an unreadable official balance', () async {
    final api = ElectricityApi(
      client: _client(invalidAmount: true),
      baseUrl: _base,
    );
    final room = await api.findRoom('101', buildFilter: '1');
    await expectLater(
      api.queryBalance(room),
      throwsA(
        isA<ElectricityApiException>().having(
          (error) => error.message,
          'message',
          _amountError,
        ),
      ),
    );
    api.close();
  });

  test('explains a room without a remote meter', () async {
    final api = ElectricityApi(client: _client(noMeter: true), baseUrl: _base);
    final room = await api.findRoom('101', buildFilter: '1');
    await expectLater(
      api.queryBalance(room),
      throwsA(isA<ElectricityApiException>()),
    );
    api.close();
  });

  test('maps official non-zero Code and Mess to a readable error', () async {
    final api = ElectricityApi(
      client: _client(failArchitecture: true),
      baseUrl: _base,
    );
    await expectLater(
      api.findRoom('101'),
      throwsA(
        isA<ElectricityApiException>().having(
          (error) => error.message,
          'message',
          '系统维护中',
        ),
      ),
    );
    api.close();
  });

  test('renews an expired guest token and retries the query', () async {
    final api = ElectricityApi(
      client: _client(expireOnce: true),
      baseUrl: _base,
    );
    final room = await api.findRoom('101', buildFilter: '1');
    final balance = await api.queryBalance(room);
    expect(balance.amount, '0.00');
    api.close();
  });

  test('rejects invalid room numbers without a request', () async {
    var called = false;
    final api = ElectricityApi(
      client: MockClient((_) async {
        called = true;
        return http.Response('{}', 500);
      }),
      baseUrl: _base,
    );
    await expectLater(
      api.findRoom('12x'),
      throwsA(isA<ElectricityApiException>()),
    );
    expect(called, isFalse);
    api.close();
  });

  test('wraps transport failures as network errors', () async {
    final api = ElectricityApi(
      client: MockClient((_) async => throw Exception('offline')),
      baseUrl: _base,
    );
    await expectLater(
      api.findRoom('101', buildFilter: '1'),
      throwsA(isA<ElectricityNetworkException>()),
    );
    api.close();
  });
}
