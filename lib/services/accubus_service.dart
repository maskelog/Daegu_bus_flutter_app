import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import '../utils/precision_vehicle_id.dart';

/// 대구시 버스정보 웹(businfo.daegu.go.kr)의 "초정밀 버스"가 쓰는 위치 서버.
///
/// 문서화된 공개 API가 아니므로 형식이 바뀌거나 막힐 수 있다. 실패는 실제 빈 운행 목록과 구분한다. 선택한 노선 하나만, 화면이 보일 때만 조회한다.
class AccubusApi {
  static const baseUrl = 'https://accubus.daegu.go.kr:8095/dbms_web_api';
  static const _timeout = Duration(seconds: 6);

  // Production creates one independent client per session; the origin holdoff,
  // however, also applies when a different screen creates a new tracker.
  static final _productionHoldoff = AccubusRetryAfter();
  final AccubusRetryAfter _holdoff;
  final http.Client _client;
  final _inFlight = <Completer<void>>{};

  AccubusApi({
    http.Client? client,
    @visibleForTesting AccubusRetryAfter? retryAfter,
  }) : _client = client ?? _defaultClient(),
       _holdoff =
           retryAfter ??
           (client == null ? _productionHoldoff : AccubusRetryAfter());

  /// 서버가 TLS 체인에 엉뚱한 중간 인증서(코드 서명용)를 보내서, 브라우저와 달리 빠진
  /// 인증서를 스스로 받아 오지 않는 앱에서는 검증이 실패한다. 실제 발급자인 공개 중간
  /// 인증서를 이 서버 요청에만 신뢰 목록으로 더한다. 루트는 기기의 GlobalSign Root R3,
  /// 호스트 이름 검증도 그대로다(검증을 끄지 않는다).
  static http.Client _defaultClient() {
    try {
      final context = SecurityContext(withTrustedRoots: true)
        ..setTrustedCertificatesBytes(utf8.encode(_globalSignGccR3DvTls2020));
      final httpClient = HttpClient(context: context)
        ..maxConnectionsPerHost = 4
        ..connectionTimeout = _timeout
        ..userAgent = 'DaeguBusApp';
      return IOClient(httpClient);
    } catch (e) {
      debugPrint('[accubus] 중간 인증서 추가 실패: $e');
      return http.Client();
    }
  }

  /// 노선에서 지금 운행 중인 차량 목록
  Future<List<AccubusVehicle>> routeVehicles(String routeId) async {
    final body = await _get('/realtime/pos/${Uri.encodeComponent(routeId)}');
    if (body is! List) throw const FormatException('차량 목록 형식 오류');
    final vehicles =
        [
              for (final item in body)
                if (item is Map)
                  AccubusVehicle.fromJson(Map<String, dynamic>.from(item)),
            ]
            .where(
              (v) =>
                  validPrecisionVehicleId(v.crfId) &&
                  (v.routeId.isEmpty || v.routeId == routeId),
            )
            .toList();
    if (body.isNotEmpty && vehicles.isEmpty) {
      throw const FormatException('선택 노선 차량 식별자 없음');
    }
    return vehicles;
  }

  /// 차량 한 대의 위치. [cursor]가 있으면 그 뒤로 지나간 도로 점들을 함께 받는다.
  Future<AccubusFix?> vehicleFix(
    String crfId, {
    AccubusCursor? cursor,
    String? expectedRoute,
    String? expectedDirection,
  }) async {
    final query = cursor == null
        ? 'posNo=0'
        : 'posNo=${cursor.posNo}&linkId=${Uri.encodeQueryComponent(cursor.linkId)}'
              '&linkSeq=${cursor.linkSeq}&vertexSeq=${cursor.vertexSeq}';
    final body = await _get(
      '/realtime/vhcPos/${Uri.encodeComponent(crfId)}?$query',
    );
    if (body is! Map) throw const FormatException('차량 위치 응답 형식 오류');
    final actualId = precisionVehicleId(body['crfId']);
    final actualRoute = '${body['routeId'] ?? ''}'.trim();
    final actualDirection = '${body['moveDir'] ?? ''}'.trim();
    if (actualId != crfId ||
        (actualRoute.isNotEmpty &&
            expectedRoute != null &&
            actualRoute != expectedRoute) ||
        (actualDirection.isNotEmpty &&
            expectedDirection != null &&
            expectedDirection.isNotEmpty &&
            actualDirection != expectedDirection)) {
      throw const _MismatchedVehicle();
    }
    return AccubusFix.fromJson(Map<String, dynamic>.from(body));
  }

  Future<Object?> _get(String path) async {
    // Future.timeout만으로는 소켓이 살아남는다. 실제 전송도 함께 중단한다.
    final abort = Completer<void>();
    final request = http.AbortableRequest(
      'GET',
      Uri.parse('$baseUrl$path'),
      abortTrigger: abort.future,
    );
    _inFlight.add(abort);
    late final http.Response response;
    try {
      response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(
            _timeout,
            onTimeout: () {
              if (!abort.isCompleted) abort.complete();
              throw TimeoutException('초정밀 조회 시간 초과', _timeout);
            },
          );
    } finally {
      _inFlight.remove(abort);
    }
    if (response.statusCode == 429 || response.statusCode == 503) {
      throw _OriginBusy(response.headers['retry-after']);
    }
    if (response.statusCode != 200) {
      throw http.ClientException('HTTP ${response.statusCode}');
    }
    // 정류장 이름이 가끔 깨져서 오므로 잘못된 바이트는 대체 문자로 둔다.
    final decoded = jsonDecode(
      utf8.decode(response.bodyBytes, allowMalformed: true),
    );
    if (decoded is! Map) throw const FormatException('초정밀 응답 형식 오류');
    final header = decoded['header'];
    if (header is Map && header['success'] == false) {
      throw const FormatException('초정밀 조회 실패');
    }
    return decoded['body'];
  }

  void cancelPending() {
    for (final abort in _inFlight) {
      if (!abort.isCompleted) abort.complete();
    }
  }

  void close() {
    cancelPending();
    _client.close();
  }
}

class _MismatchedVehicle implements Exception {
  const _MismatchedVehicle();
}

/// 여러 tracker가 동일한 서버의 Retry-After를 우회하지 않도록 한다.
@visibleForTesting
class AccubusRetryAfter {
  DateTime? _notBefore;

  Duration? remaining(DateTime now) => _notBefore?.difference(now);

  void _update(DateTime? at) {
    if (at != null && (_notBefore == null || at.isAfter(_notBefore!))) {
      _notBefore = at;
    }
  }
}

/// 서버가 과부하를 알리면 같은 주기의 대기 차량을 더 조회하지 않는다.
class _OriginBusy implements Exception {
  final String? retryAfter;
  const _OriginBusy(this.retryAfter);

  DateTime? retryAt(DateTime now) {
    final value = retryAfter?.trim();
    if (value == null) return null;
    final seconds = int.tryParse(value);
    if (seconds != null && seconds >= 0 && seconds <= 2147483647) {
      return now.add(Duration(seconds: seconds));
    }
    try {
      return HttpDate.parse(value);
    } on FormatException {
      return null;
    } on HttpException {
      return null;
    }
  }
}

class AccubusVehicle {
  final String crfId;
  final String routeId;
  final String moveDir;
  final String vehicleNo;
  final String lastStopId;

  const AccubusVehicle({
    required this.crfId,
    required this.routeId,
    required this.moveDir,
    required this.vehicleNo,
    required this.lastStopId,
  });

  factory AccubusVehicle.fromJson(Map<String, dynamic> json) => AccubusVehicle(
    crfId: precisionVehicleId(json['crfId']) ?? '',
    routeId: '${json['routeId'] ?? ''}'.trim(),
    moveDir: '${json['moveDir'] ?? ''}'.trim(),
    vehicleNo: '${json['vhcNo2'] ?? json['vhcNo'] ?? ''}'.trim(),
    lastStopId: '${json['bsId'] ?? ''}',
  );
}

/// 다음 요청에 넘길 위치 커서(마지막으로 받은 도로 점)
class AccubusCursor {
  final int posNo;
  final String linkId;
  final int linkSeq;
  final int vertexSeq;

  const AccubusCursor(this.posNo, this.linkId, this.linkSeq, this.vertexSeq);
}

class AccubusPoint {
  final double latitude;
  final double longitude;
  const AccubusPoint(this.latitude, this.longitude);
}

class AccubusFix {
  final String crfId;
  final int posNo;
  final double latitude;
  final double longitude;
  final int heading;
  final int speedKmh;
  final String prevStopId;
  final String nextStopId;
  final String nextStopName;

  /// 차량 GPS 시각 (HHmmss, 한국 시간)
  final String gpsTime;

  /// 지난 위치부터 지금 위치까지 도로를 따라 약 1m 간격의 점들 (마지막이 지금 위치)
  final List<AccubusPoint> path;
  final AccubusCursor? cursor;

  const AccubusFix({
    required this.crfId,
    required this.posNo,
    required this.latitude,
    required this.longitude,
    required this.heading,
    required this.speedKmh,
    required this.prevStopId,
    required this.nextStopId,
    required this.nextStopName,
    required this.gpsTime,
    required this.path,
    required this.cursor,
  });

  static AccubusFix? fromJson(Map<String, dynamic> json) {
    final crfId = precisionVehicleId(json['crfId']);
    if (crfId == null) return null;
    final vertices = json['vertexList'];
    if (vertices is! List || vertices.isEmpty) return null;
    final lastVertex = vertices.last;
    if (lastVertex is! Map) return null;
    final lat = _double(lastVertex['yPos']);
    final lng = _double(lastVertex['xPos']);
    // 시 지도와 같은 마지막 보정점만 사용한다. 원시 GPS나 앞선 점으로 대체하지 않는다.
    if (!_inDaegu(lat, lng)) return null;

    final path = <AccubusPoint>[];
    for (final vertex in vertices) {
      final y = vertex is Map ? _double(vertex['yPos']) : null;
      final x = vertex is Map ? _double(vertex['xPos']) : null;
      if (_inDaegu(y, x)) {
        path.add(AccubusPoint(y!, x!));
      } else {
        path.clear(); // 끊어진 구간을 가로질러 애니메이션하지 않는다.
      }
    }
    final posNo = _int(json['posNo']) ?? 0;
    final linkId = '${lastVertex['linkId'] ?? ''}'.split(',').first;
    final linkSeq = _int(lastVertex['linkSeq']);
    final vertexSeq = _int(lastVertex['vertexSeq']);
    final cursor = linkId.isNotEmpty && linkSeq != null && vertexSeq != null
        ? AccubusCursor(posNo, linkId, linkSeq, vertexSeq)
        : null;
    final nextName = '${lastVertex['dstBsNm'] ?? ''}';
    return AccubusFix(
      crfId: crfId,
      posNo: posNo,
      latitude: lat!,
      longitude: lng!,
      heading: _int(json['heading']) ?? 0,
      speedKmh: _int(lastVertex['speed']) ?? _int(json['speed']) ?? 0,
      prevStopId: '${json['prevNodeId'] ?? ''}',
      nextStopId: '${lastVertex['dstBsId'] ?? json['dstNodeId'] ?? ''}',
      // 깨진 이름(대체 문자 포함)은 쓰지 않고 정류장 ID로 찾게 한다.
      nextStopName: nextName.contains('�') ? '' : nextName,
      gpsTime: '${json['gpsTm'] ?? ''}',
      path: path,
      cursor: cursor,
    );
  }

  /// GPS 시각이 [now] 기준 몇 초 전인지. 해석할 수 없으면 null.
  int? ageSeconds(DateTime now) => gpsAgeSeconds(gpsTime, now);

  static double? _double(Object? value) =>
      value is num ? value.toDouble() : double.tryParse('${value ?? ''}');
  static int? _int(Object? value) =>
      value is num ? value.toInt() : int.tryParse('${value ?? ''}');
  static bool _inDaegu(double? lat, double? lng) =>
      lat != null &&
      lng != null &&
      lat > 35.4 &&
      lat < 36.4 &&
      lng > 128.1 &&
      lng < 129.1;
}

/// HHmmss(한국 시간) 관측 시각이 [now]보다 몇 초 전인지. 자정을 넘긴 경우도 처리한다.
@visibleForTesting
int? gpsAgeSeconds(String hhmmss, DateTime now) {
  if (!RegExp(r'^\d{6}$').hasMatch(hhmmss)) return null;
  final h = int.tryParse(hhmmss.substring(0, 2));
  final m = int.tryParse(hhmmss.substring(2, 4));
  final s = int.tryParse(hhmmss.substring(4, 6));
  if (h == null || m == null || s == null || h > 23 || m > 59 || s > 59) {
    return null;
  }
  final kst = now.toUtc().add(const Duration(hours: 9));
  final nowSec = kst.hour * 3600 + kst.minute * 60 + kst.second;
  var diff = nowSec - (h * 3600 + m * 60 + s);
  if (diff < -43200) diff += 86400; // 관측은 어제 23시대, 지금은 0시대
  if (diff > 43200) diff -= 86400;
  return diff;
}

/// 화면에 그릴 초정밀 차량 한 대
class PrecisionBus {
  final String crfId;
  final String vehicleNo;
  final String moveDir;
  final AccubusFix fix;

  /// 이번 갱신에서 지나간 도로 점들 (지도 애니메이션용)
  final List<AccubusPoint> recentPath;

  const PrecisionBus({
    required this.crfId,
    required this.vehicleNo,
    required this.moveDir,
    required this.fix,
    required this.recentPath,
  });
}

/// 선택한 노선 하나의 초정밀 위치를 주기적으로 받아 온다.
///
/// 차량 목록은 30초마다, 각 차량 위치는 [interval]마다 조회한다. 시 웹은 0.6초마다
/// 묻지만, 응답에 지난 위치부터의 도로 점이 모두 담겨 오므로 5초 간격으로도 움직임을
/// 그대로 재현할 수 있다. [start]/[stop]으로 화면이 보일 때만 돌린다.
class PrecisionBusTracker extends ChangeNotifier {
  final String routeId;
  final AccubusApi _api;
  final Duration interval;
  final DateTime Function() _now;

  /// GPS가 이보다 오래되면 표시하지 않는다.
  static const staleAfter = Duration(seconds: 90);
  static const _vehicleListEvery = Duration(seconds: 30);
  static const _maxVehicles = 40;
  static const _concurrency = 4;
  static const _maxFailureDelay = Duration(seconds: 60);

  PrecisionBusTracker(
    this.routeId, {
    AccubusApi? api,
    this.interval = const Duration(seconds: 5),
    DateTime Function()? now,
  }) : _api = api ?? AccubusApi(),
       _now = now ?? DateTime.now;

  Timer? _timer;
  Timer? _expiry;
  bool _running = false;
  bool _busy = false;
  bool _disposed = false;
  int _generation = 0;
  int _consecutiveFailures = 0;
  DateTime? _vehiclesAt;
  List<AccubusVehicle> _vehicles = const [];
  final Map<String, AccubusFix> _fixes = {};
  // HHmmss만 매번 비교하면 어제 멈춘 관측이 24시간 뒤 다시 신선해질 수 있다.
  final Map<String, DateTime> _gpsInstants = {};
  final Map<String, List<AccubusPoint>> _recent = {};

  /// 마지막 조회가 실패했는지 (화면에서 "초정밀 연결 안 됨" 표시용)
  bool failed = false;

  /// 성공·실패와 무관하게 첫 조회가 끝났는지
  bool loaded = false;

  bool get isRunning => _running;
  int get listedVehicleCount => _vehicles.length;

  List<PrecisionBus> get buses {
    final now = _now();
    final result = <PrecisionBus>[];
    for (final vehicle in _vehicles) {
      final fix = _fixes[vehicle.crfId];
      if (fix == null) continue;
      final instant = _gpsInstants[vehicle.crfId];
      final age = instant == null ? null : now.difference(instant).inSeconds;
      if (age == null || age > staleAfter.inSeconds || age < -60) continue;
      result.add(
        PrecisionBus(
          crfId: vehicle.crfId,
          vehicleNo: vehicle.vehicleNo,
          moveDir: vehicle.moveDir,
          fix: fix,
          recentPath: _recent[vehicle.crfId] ?? const [],
        ),
      );
    }
    return result;
  }

  void start() {
    if (_running || _disposed) return;
    _running = true;
    _scheduleExpiry();
    unawaited(_tick());
  }

  void stop() {
    _running = false;
    _generation++;
    _api.cancelPending();
    _expiry?.cancel();
    _expiry = null;
    _recent.clear();
    _timer?.cancel();
    _timer = null;
  }

  // 서버 요청 없이 표시만 만료시킨다. 긴 Retry-After 중에도 90초를 넘겨
  // '실시간' 차량을 화면에 남기지 않는다.
  void _scheduleExpiry() {
    _expiry?.cancel();
    _expiry = null;
    if (!_running || _disposed) return;
    final now = _now();
    Duration? first;
    for (final instant in _gpsInstants.values) {
      final remaining = instant
          .add(staleAfter + const Duration(seconds: 1))
          .difference(now);
      if (remaining > Duration.zero && (first == null || remaining < first)) {
        first = remaining;
      }
    }
    if (first != null) {
      _expiry = Timer(first, () {
        if (!_running || _disposed) return;
        _recent.clear();
        notifyListeners();
        _scheduleExpiry();
      });
    }
  }

  Future<void> refreshNow() async {
    _vehiclesAt = null;
    await _tick();
  }

  Future<void> _tick() async {
    if (_busy || _disposed) return;
    final delay = _api._holdoff.remaining(_now());
    if (delay != null && delay > Duration.zero) {
      if (_running) {
        _timer?.cancel();
        _timer = Timer(delay, _tick);
      }
      return;
    }
    _busy = true;
    final generation = _generation;
    bool active() => !_disposed && generation == _generation;
    void honorRetryAfter(_OriginBusy error) {
      _api._holdoff._update(error.retryAt(_now()));
    }

    try {
      final now = _now();
      if (_vehiclesAt == null ||
          now.difference(_vehiclesAt!) >= _vehicleListEvery) {
        final vehicles = await _api.routeVehicles(routeId);
        if (!active()) return;
        final seen = <String>{};
        _vehicles = vehicles
            .where(
              (v) =>
                  (v.routeId.isEmpty || v.routeId == routeId) &&
                  seen.add(v.crfId),
            )
            .take(_maxVehicles)
            .toList();
        _vehiclesAt = now;
        _fixes.removeWhere((id, _) => !seen.contains(id));
        _gpsInstants.removeWhere((id, _) => !seen.contains(id));
      }
      // 한 차량 실패로 타 차량의 성공 관측을 버리지 않되 대기열은 화면과 수명을 같이한다.
      final fixes = <String, AccubusFix>{};
      final mismatched = <String>{};
      var next = 0;
      var detailFailed = false;
      var overloaded = false;
      Future<void> worker() async {
        while (active() &&
            !overloaded &&
            next < _vehicles.length &&
            (_api._holdoff.remaining(_now()) ?? Duration.zero) <=
                Duration.zero) {
          final vehicle = _vehicles[next++];
          final id = vehicle.crfId;
          try {
            final fix = await _api.vehicleFix(
              id,
              cursor: _fixes[id]?.cursor,
              expectedRoute: routeId,
              expectedDirection: vehicle.moveDir,
            );
            if (fix != null) fixes[id] = fix;
          } on _MismatchedVehicle {
            mismatched.add(id);
            detailFailed = true;
          } on _OriginBusy catch (e) {
            overloaded = true;
            detailFailed = true;
            honorRetryAfter(e);
          } catch (_) {
            detailFailed = true;
          }
        }
      }

      await Future.wait([
        for (var i = 0; i < _concurrency && i < _vehicles.length; i++) worker(),
      ]);
      if (!active()) return;
      _recent.clear(); // 실패·무변화 차량의 이전 궤적을 다시 움직이지 않는다.
      for (final id in mismatched) {
        _fixes.remove(id);
        _gpsInstants.remove(id);
      }
      final observedAt = _now();
      for (final entry in fixes.entries) {
        final id = entry.key;
        final fix = entry.value;
        final previous = _fixes[id];
        final age = fix.ageSeconds(observedAt);
        if (age == null || age < -60 || age > staleAfter.inSeconds) continue;
        final oldInstant = _gpsInstants[id];
        final gpsInstant = DateTime.fromMillisecondsSinceEpoch(
          ((observedAt.millisecondsSinceEpoch ~/ 1000) - age) * 1000,
          isUtc: true,
        );
        if (oldInstant != null &&
            (gpsInstant.isBefore(oldInstant) ||
                (previous?.posNo == fix.posNo &&
                    previous?.gpsTime == fix.gpsTime &&
                    gpsInstant.difference(oldInstant) >=
                        const Duration(hours: 12)))) {
          continue;
        }
        _gpsInstants[id] = gpsInstant;
        _fixes[id] = fix;
        if (previous == null || fix.posNo != previous.posNo) {
          _recent[id] = fix.path;
        }
      }
      failed = detailFailed;
      loaded = true;
    } catch (e) {
      if (e is _OriginBusy) honorRetryAfter(e);
      if (!active()) return;
      _recent.clear();
      failed = true;
      loaded = true;
      debugPrint('[accubus] $routeId 조회 실패: $e');
    } finally {
      _busy = false;
      if (active()) {
        if (failed) {
          if (_consecutiveFailures < 6) _consecutiveFailures++;
        } else {
          _consecutiveFailures = 0;
        }
        _scheduleExpiry();
        notifyListeners();
      }
      if (!_disposed && _running && !_busy) {
        _timer?.cancel();
        if (generation != _generation) {
          unawaited(_tick()); // stop → start 중 늦게 끝난 이전 세대는 결과 없이 인계.
        } else {
          var delay = interval * (1 << _consecutiveFailures);
          if (_consecutiveFailures > 0 && delay > _maxFailureDelay) {
            delay = _maxFailureDelay;
          }
          final retryDelay = _api._holdoff.remaining(_now());
          if (retryDelay != null && retryDelay > delay) delay = retryDelay;
          _timer = Timer(delay, _tick);
        }
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    stop();
    _api.close();
    super.dispose();
  }
}

/// GlobalSign GCC R3 DV TLS CA 2020 (발급자 GlobalSign Root CA - R3, 2029-03-18 만료)
/// SHA-256 76:25:38:43:95:09:C4:11:C4:37:D3:C5:67:56:3E:13:78:67:12:81:FC:4A:14:64:AD:D0:31:87:08:43:67:6E
/// businfo.daegu.go.kr:8095가 체인에 함께 보내는 것과 같은 공개 인증서다.
const _globalSignGccR3DvTls2020 = '''
-----BEGIN CERTIFICATE-----
MIIEsDCCA5igAwIBAgIQd70OB0LV2enQSdd00CpvmjANBgkqhkiG9w0BAQsFADBM
MSAwHgYDVQQLExdHbG9iYWxTaWduIFJvb3QgQ0EgLSBSMzETMBEGA1UEChMKR2xv
YmFsU2lnbjETMBEGA1UEAxMKR2xvYmFsU2lnbjAeFw0yMDA3MjgwMDAwMDBaFw0y
OTAzMTgwMDAwMDBaMFMxCzAJBgNVBAYTAkJFMRkwFwYDVQQKExBHbG9iYWxTaWdu
IG52LXNhMSkwJwYDVQQDEyBHbG9iYWxTaWduIEdDQyBSMyBEViBUTFMgQ0EgMjAy
MDCCASIwDQYJKoZIhvcNAQEBBQADggEPADCCAQoCggEBAKxnlJV/de+OpwyvCXAJ
IcxPCqkFPh1lttW2oljS3oUqPKq8qX6m7K0OVKaKG3GXi4CJ4fHVUgZYE6HRdjqj
hhnuHY6EBCBegcUFgPG0scB12Wi8BHm9zKjWxo3Y2bwhO8Fvr8R42pW0eINc6OTb
QXC0VWFCMVzpcqgz6X49KMZowAMFV6XqtItcG0cMS//9dOJs4oBlpuqX9INxMTGp
6EASAF9cnlAGy/RXkVS9nOLCCa7pCYV+WgDKLTF+OK2Vxw3RUJ/p8009lQeUARv2
UCcNNPCifYX1xIspvarkdjzLwzOdLahDdQbJON58zN4V+lMj0msg+c0KnywPIRp3
BMkCAwEAAaOCAYUwggGBMA4GA1UdDwEB/wQEAwIBhjAdBgNVHSUEFjAUBggrBgEF
BQcDAQYIKwYBBQUHAwIwEgYDVR0TAQH/BAgwBgEB/wIBADAdBgNVHQ4EFgQUDZjA
c3+rvb3ZR0tJrQpKDKw+x3wwHwYDVR0jBBgwFoAUj/BLf6guRSSuTVD6Y5qL3uLd
G7wwewYIKwYBBQUHAQEEbzBtMC4GCCsGAQUFBzABhiJodHRwOi8vb2NzcDIuZ2xv
YmFsc2lnbi5jb20vcm9vdHIzMDsGCCsGAQUFBzAChi9odHRwOi8vc2VjdXJlLmds
b2JhbHNpZ24uY29tL2NhY2VydC9yb290LXIzLmNydDA2BgNVHR8ELzAtMCugKaAn
hiVodHRwOi8vY3JsLmdsb2JhbHNpZ24uY29tL3Jvb3QtcjMuY3JsMEcGA1UdIARA
MD4wPAYEVR0gADA0MDIGCCsGAQUFBwIBFiZodHRwczovL3d3dy5nbG9iYWxzaWdu
LmNvbS9yZXBvc2l0b3J5LzANBgkqhkiG9w0BAQsFAAOCAQEAy8j/c550ea86oCkf
r2W+ptTCYe6iVzvo7H0V1vUEADJOWelTv07Obf+YkEatdN1Jg09ctgSNv2h+LMTk
KRZdAXmsE3N5ve+z1Oa9kuiu7284LjeS09zHJQB4DJJJkvtIbjL/ylMK1fbMHhAW
i0O194TWvH3XWZGXZ6ByxTUIv1+kAIql/Mt29PmKraTT5jrzcVzQ5A9jw16yysuR
XRrLODlkS1hyBjsfyTNZrmL1h117IFgntBA5SQNVl9ckedq5r4RSAU85jV8XK5UL
REjRZt2I6M9Po9QL7guFLu4sPFJpwR1sPJvubS2THeo7SxYoNDtdyBHs7euaGcMa
D/fayQ==
-----END CERTIFICATE-----
''';
