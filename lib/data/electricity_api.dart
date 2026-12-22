import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:sm_crypto/sm_crypto.dart';

import '../core/models/electricity_balance.dart';
import '../core/models/room_ref.dart';
import 'http_client_factory.dart';

class ElectricityException implements Exception {
  const ElectricityException(this.message);

  final String message;

  @override
  String toString() => message;
}

class ElectricityApiException extends ElectricityException {
  const ElectricityApiException(super.message);
}

class ElectricityNetworkException extends ElectricityException {
  const ElectricityNetworkException(super.message);
}

class AmbiguousRoomException extends ElectricityException {
  const AmbiguousRoomException(this.roomNo, this.candidates)
    : super('房间 $roomNo 在多个楼栋中存在');

  final String roomNo;
  final List<RoomRef> candidates;
}

/// 滁州职业技术学院「掌上能效」宿舍电费查询。
///
/// 只使用学校网页公开提供的访客登录流程，不涉及统一身份认证密码、
/// 校园卡密码或支付账户。返回的 `remainPower` 是账户余额（通常以元计），
/// `ZVlaue` 是电表累计读数，两者不能混用。
class ElectricityApi {
  ElectricityApi({http.Client? client, String? baseUrl, Duration? timeout})
    : _client = client ?? createElectricityHttpClient(_host),
      _ownsClient = client == null,
      baseUrl = baseUrl ?? ElectricityApi.defaultBaseUrl,
      timeout = timeout ?? const Duration(seconds: 30);

  static const defaultBaseUrl = 'http://218.23.237.236:8088/ICBS_V2_Server';
  static const _host = '218.23.237.236';
  static const energySysId = 'chzc-energy';
  static const _studentAreaId = '0002';
  static const _userAgent =
      'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120 Mobile Safari/537.36';

  // These are the public client credentials embedded in the official
  // MobilePayWeb page and are used only for its anonymous guest flow.
  static const _protectPrivateKey =
      '088c1e9d62ec63b990e3f7d9e643f01dda19ae5e4779295b6bd3712c1be2034b';
  static const _protectPublicKey =
      '04b238b7d42c87a25e1a4eaddca81e8f33fd95773ccd471408e4195db62aa4085'
      'f6e0a3b695cad8d60acece1af348f534b7f72d312f2966b144248c9c590c930fc';

  final http.Client _client;
  final bool _ownsClient;
  final String baseUrl;
  final Duration timeout;

  String? _accessToken;
  final Map<String, List<Map<String, dynamic>>> _roomsByFloor = {};
  List<Map<String, dynamic>>? _builds;

  void close() {
    if (_ownsClient) _client.close();
  }

  /// 支持 `101`，也支持楼栋与房号一起输入：`2-101`、`2#101`、
  /// `2栋101`、`2号楼101`。仅带房号且多栋都有该房时，由界面选择楼栋。
  Future<RoomRef> findRoom(String roomNo, {String? buildFilter}) async {
    final input = roomNo.trim();
    var target = input.replaceAll(RegExp(r'\s+'), '');
    var requestedBuild = buildFilter?.trim() ?? '';
    final prefixed = RegExp(r'^(\d{1,2})(?:号楼|号宿舍楼|号公寓|栋|#|-)')
        .firstMatch(target);
    if (prefixed != null) {
      requestedBuild = prefixed.group(1)!;
      target = target.substring(prefixed.end);
    }
    if (!RegExp(r'^\d{3,4}$').hasMatch(target)) {
      throw const ElectricityApiException('请输入正确房号，如 101 或 2-101');
    }

    final builds = await _loadBuilds();
    if (builds.isEmpty) {
      throw const ElectricityApiException('没有可用的学生宿舍楼');
    }
    List<Map<String, dynamic>> scoped;
    if (requestedBuild.isNotEmpty) {
      final number = int.tryParse(
        requestedBuild.replaceFirst('号楼', '').replaceFirst('栋', ''),
      );
      scoped = builds
          .where((b) => _buildingNumber(_name(b)) == number)
          .toList(growable: false);
      if (scoped.isEmpty) {
        throw ElectricityApiException('找不到 $requestedBuild 号楼');
      }
    } else {
      scoped = builds;
    }

    var found = await _scan(scoped, target, input);
    if (found.isNotEmpty) {
      if (found.length == 1) return found.single;
      throw AmbiguousRoomException(input, found);
    }

    // 兼容原来“楼号 + 三位房号”的输入习惯（如 2 号楼 101 写作 2101）。
    // 只有完整房号不存在时才推断，且多栋匹配仍交给用户选择。
    if (requestedBuild.isEmpty && target.length == 4) {
      final suffix = target.substring(1);
      final implicit = builds
          .where((b) => _buildingNumber(_name(b)) == int.parse(target[0]))
          .toList(growable: false);
      found = await _scan(implicit, suffix, input);
      if (found.length == 1) return found.single;
      if (found.length > 1) throw AmbiguousRoomException(input, found);
    }
    throw ElectricityApiException('未找到房间 $input，请核对楼栋和房号');
  }

  Future<List<RoomRef>> _scan(
    List<Map<String, dynamic>> builds,
    String roomName,
    String storedRoomNo,
  ) async {
    // 学院宿舍房号规则为“楼层 + 两位房号”，如 101、212、506。
    final floor = int.parse(roomName.substring(0, 1));
    final found = <RoomRef>[];
    for (final build in builds) {
      if (floor < 1 || floor > _stories(build)) continue;
      final buildid = _buildingId(build);
      final items = await _rooms(buildid, floor);
      for (final item in items) {
        final name = '${item['RoomName'] ?? ''}'.trim();
        if (name != roomName && int.tryParse(name) != int.tryParse(roomName)) {
          continue;
        }
        found.add(
          RoomRef(
            // Keep the user's original spelling so service/store comparisons
            // work for both "101" and explicit "2-101".
            roomNo: storedRoomNo,
            sysid: energySysId,
            areaid: _studentAreaId,
            districtid: 'student',
            buildid: buildid,
            floorid: '$floor',
            roomid: '${item['RoomNo'] ?? ''}',
            roomName: name,
            buildName: _name(build),
            floorName: '$floor楼',
          ),
        );
      }
    }
    return found;
  }

  Future<ElectricityBalance> queryBalance(RoomRef room) async {
    try {
      var meterId = room.meterId;
      if (meterId.isEmpty) {
        final data = await _getData(
          '/v3/XINTF/GetRoomMeterInfo',
          query: {'RoomID': room.roomid},
        );
        final meters = data['meterList'];
        if (meters is List) {
          for (final raw in meters) {
            if (raw is! Map) continue;
            final item = Map<String, dynamic>.from(raw);
            final candidate = '${item['meterId'] ?? ''}'.trim();
            if (candidate.isNotEmpty) {
              meterId = candidate;
              break;
            }
          }
        }
      }
      if (meterId.isEmpty) {
        throw const ElectricityApiException('该房间没有可查询的远传电表');
      }
      final data = await _getData(
        '/v3/XINTF/GetReserve',
        query: {'MeterID': meterId},
      );
      final amount = '${data['remainPower'] ?? ''}'.trim();
      if (double.tryParse(amount) == null) {
        throw const ElectricityApiException('官方页面未返回可识别的剩余金额');
      }
      var currency = '${data['remainName'] ?? ''}'.trim();
      if (currency.isEmpty) currency = '元';
      var readingUnit = '${data['unit'] ?? ''}'.trim();
      if (readingUnit.isEmpty) readingUnit = '度';
      return ElectricityBalance(
        amount: amount,
        currency: currency,
        meterReading: '${data['ZVlaue'] ?? ''}'.trim(),
        meterReadingUnit: readingUnit,
        meterState: '${data['state'] ?? ''}'.trim(),
        meterReadTime: '${data['readTime'] ?? ''}'.trim(),
        fetchedAt: DateTime.now(),
        room: room,
      );
    } on ElectricityException {
      rethrow;
    } on TimeoutException {
      throw const ElectricityNetworkException('连接超时，请稍后重试');
    } catch (_) {
      throw const ElectricityNetworkException('网络连接失败，请稍后重试');
    }
  }

  Future<List<Map<String, dynamic>>> _loadBuilds() async {
    final cached = _builds;
    if (cached != null) return cached;
    final data = await _getData(
      '/v3/XINTF/GetArchitectureInfo',
      query: {'AreaID': _studentAreaId},
    );
    final raw = data['architectureInfoList'];
    final builds = raw is List
        ? raw
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList(growable: false)
        : const <Map<String, dynamic>>[];
    _builds = builds;
    return builds;
  }

  Future<List<Map<String, dynamic>>> _rooms(String buildid, int floor) async {
    final key = '$buildid/$floor';
    final cached = _roomsByFloor[key];
    if (cached != null) return cached;
    final data = await _getData(
      '/v3/XINTF/GetRoomInfo',
      query: {'ArchitectureID': buildid, 'Floor': '$floor'},
    );
    final raw = data['roomInfoList'];
    final rooms = raw is List
        ? raw
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList(growable: false)
        : const <Map<String, dynamic>>[];
    _roomsByFloor[key] = rooms;
    return rooms;
  }

  Future<void> _authenticate() async {
    final apRaw = await _requestJson(
      '/v1/Authentication/GetAP',
      query: {'id': '1'},
      authenticated: false,
    );
    final ap = _dataFrom(apRaw);
    final p1 = SM2.decrypt(
      data: '${ap['P1'] ?? ''}',
      privateKey: _protectPrivateKey,
      mode: SM2CipherMode.C1C3C2,
    );
    final p2 = SM2.decrypt(
      data: '${ap['P2'] ?? ''}',
      privateKey: _protectPrivateKey,
      mode: SM2CipherMode.C1C3C2,
    );
    if (p1.isEmpty || p2.isEmpty) {
      throw const ElectricityApiException('能源服务认证失败，请稍后重试');
    }
    final p2Hash = md5.convert(utf8.encode(p2)).toString();
    final timestamp = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final q = 'p1=$p1&p2=$p2Hash&p3=1&t=$timestamp';
    final signature = SM2.encrypt(data: q, publicKey: _protectPublicKey);
    final raw = await _requestJson(
      '/v3/XINTFLg/SpecialSignIn',
      query: {
        'p1': p1,
        'p2': p2Hash,
        'p3': '1',
        't': '$timestamp',
        's': signature,
      },
      authenticated: false,
    );
    final data = _dataFrom(raw);
    final token = '${data['access_Jwt'] ?? ''}'.trim();
    if (token.isEmpty) {
      throw const ElectricityApiException('能源服务未返回登录令牌');
    }
    _accessToken = token;
  }

  Future<Map<String, dynamic>> _getData(
    String path, {
    Map<String, String>? query,
  }) async {
    Map<String, dynamic>? raw;
    for (var attempt = 0; attempt < 2; attempt++) {
      final token = _accessToken;
      if (token == null) await _authenticate();
      raw = await _requestJson(path, query: query, authenticated: true);
      final code = raw['Code'];
      final message = '${raw['Mess'] ?? raw['Msg'] ?? ''}';
      if ('$code' == '0' || '$code' == '200') return _dataFrom(raw);
      final authProblem =
          '$code' == '401' ||
          message.contains('登录') ||
          message.toLowerCase().contains('token') ||
          message.toLowerCase().contains('jwt');
      if (!authProblem || attempt == 1) {
        throw ElectricityApiException(message.isEmpty ? '查询失败' : message);
      }
      _accessToken = null;
    }
    throw const ElectricityApiException('查询失败');
  }

  Map<String, dynamic> _dataFrom(Map<String, dynamic> raw) {
    final data = raw['Data'];
    if (data is Map) return Map<String, dynamic>.from(data);
    if (data is List) return {'items': data};
    return const {};
  }

  Future<Map<String, dynamic>> _requestJson(
    String path, {
    Map<String, String>? query,
    required bool authenticated,
  }) async {
    final uri = Uri.parse('$baseUrl$path').replace(queryParameters: query);
    final headers = <String, String>{'User-Agent': _userAgent};
    final token = _accessToken;
    if (authenticated && token != null) {
      headers['Authorization'] = 'Bearer $token';
    }
    try {
      final response = await _client
          .get(uri, headers: headers)
          .timeout(timeout);
      if (response.statusCode >= 400) {
        throw const ElectricityApiException('能源服务暂时不可用，请稍后重试');
      }
      final decoded = jsonDecode(
        utf8.decode(response.bodyBytes, allowMalformed: true),
      );
      if (decoded is! Map) {
        throw const ElectricityApiException('能源服务返回异常');
      }
      return Map<String, dynamic>.from(decoded);
    } on ElectricityException {
      rethrow;
    } on TimeoutException {
      throw const ElectricityNetworkException('连接超时，请稍后重试');
    } on FormatException {
      throw const ElectricityApiException('能源服务返回异常');
    } catch (_) {
      throw const ElectricityNetworkException('网络连接失败，请稍后重试');
    }
  }

  static String _buildingId(Map<String, dynamic> item) =>
      '${item['ArchitectureID'] ?? ''}'.trim();

  static String _name(Map<String, dynamic> item) =>
      '${item['ArchitectureName'] ?? item['ArchitectureNameNew'] ?? ''}'.trim();

  static int _stories(Map<String, dynamic> item) {
    final value = item['ArchitectureStorys'];
    return value is num ? value.toInt() : int.tryParse('$value') ?? 0;
  }

  static int? _buildingNumber(String name) =>
      int.tryParse(RegExp(r'^(\d+)').firstMatch(name)?.group(1) ?? '');
}
