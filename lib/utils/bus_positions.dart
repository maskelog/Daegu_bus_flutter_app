import 'dart:math' as math;

/// 실시간 버스 한 대의 위치 (WGS84)
class BusPosition {
  final String routeNo;
  final String vehicleNo;
  final String moveDir;
  final double latitude;
  final double longitude;

  const BusPosition({
    required this.routeNo,
    required this.vehicleNo,
    required this.moveDir,
    required this.latitude,
    required this.longitude,
  });
}

/// 대구 버스 서버의 TM 좌표(ngisXPos/ngisYPos)를 WGS84 위경도로 바꾼다.
///
/// 서버 좌표계는 GRS80 타원체의 TM 동부원점(EPSG:5187)이다:
/// 원점 38°N 129°E, 축척 1, 가산값 X 200,000m / Y 600,000m.
/// 같은 응답에 함께 오는 정류장 위경도와 0.1m 이내로 일치한다.
({double latitude, double longitude}) daeguTmToWgs84(double x, double y) {
  const a = 6378137.0;
  const f = 1 / 298.257222101;
  const lat0 = 38.0 * math.pi / 180;
  const lon0 = 129.0;
  const falseEasting = 200000.0;
  const falseNorthing = 600000.0;

  const e2 = f * (2 - f);
  const ep2 = e2 / (1 - e2);
  final e4 = e2 * e2;
  final e6 = e4 * e2;
  final m0 = a *
      ((1 - e2 / 4 - 3 * e4 / 64 - 5 * e6 / 256) * lat0 -
          (3 * e2 / 8 + 3 * e4 / 32 + 45 * e6 / 1024) * math.sin(2 * lat0) +
          (15 * e4 / 256 + 45 * e6 / 1024) * math.sin(4 * lat0) -
          (35 * e6 / 3072) * math.sin(6 * lat0));

  final m = m0 + (y - falseNorthing);
  final mu = m / (a * (1 - e2 / 4 - 3 * e4 / 64 - 5 * e6 / 256));
  final e1 = (1 - math.sqrt(1 - e2)) / (1 + math.sqrt(1 - e2));
  final phi1 = mu +
      (3 * e1 / 2 - 27 * math.pow(e1, 3) / 32) * math.sin(2 * mu) +
      (21 * e1 * e1 / 16 - 55 * math.pow(e1, 4) / 32) * math.sin(4 * mu) +
      (151 * math.pow(e1, 3) / 96) * math.sin(6 * mu) +
      (1097 * math.pow(e1, 4) / 512) * math.sin(8 * mu);

  final sinPhi = math.sin(phi1);
  final cosPhi = math.cos(phi1);
  final tanPhi = math.tan(phi1);
  final c1 = ep2 * cosPhi * cosPhi;
  final t1 = tanPhi * tanPhi;
  final n1 = a / math.sqrt(1 - e2 * sinPhi * sinPhi);
  final r1 = a * (1 - e2) / math.pow(1 - e2 * sinPhi * sinPhi, 1.5);
  final d = (x - falseEasting) / n1;

  final lat = phi1 -
      (n1 * tanPhi / r1) *
          (d * d / 2 -
              (5 + 3 * t1 + 10 * c1 - 4 * c1 * c1 - 9 * ep2) *
                  math.pow(d, 4) /
                  24 +
              (61 + 90 * t1 + 298 * c1 + 45 * t1 * t1 - 252 * ep2 - 3 * c1 * c1) *
                  math.pow(d, 6) /
                  720);
  final lon = (d -
          (1 + 2 * t1 + c1) * math.pow(d, 3) / 6 +
          (5 - 2 * c1 + 28 * t1 - 3 * c1 * c1 + 8 * ep2 + 24 * t1 * t1) *
              math.pow(d, 5) /
              120) /
      cosPhi;

  return (latitude: lat * 180 / math.pi, longitude: lon0 + lon * 180 / math.pi);
}

/// realtime/pos/{routeId} 응답에서 지도에 그릴 버스 위치를 뽑는다.
///
/// 응답 body의 각 차량은 위경도 없이 TM 좌표만 주므로 여기서 바꾼다.
/// 좌표가 없거나 대구 밖으로 바뀌는 항목은 버린다.
List<BusPosition> parseBusPositions(Map<String, dynamic> response) {
  final body = response['body'];
  if (body is! List) return const [];

  final result = <BusPosition>[];
  for (final item in body) {
    if (item is! Map) continue;
    final x = _toDouble(item['ngisXPos']);
    final y = _toDouble(item['ngisYPos']);
    if (x == null || y == null) continue;
    final p = daeguTmToWgs84(x, y);
    if (!_inDaegu(p.latitude, p.longitude)) continue;
    result.add(BusPosition(
      routeNo: '${item['routeNo'] ?? ''}',
      vehicleNo: '${item['vhcNo2'] ?? ''}',
      moveDir: '${item['moveDir'] ?? ''}',
      latitude: p.latitude,
      longitude: p.longitude,
    ));
  }
  return result;
}

double? _toDouble(Object? value) =>
    value is num ? value.toDouble() : double.tryParse('${value ?? ''}');

bool _inDaegu(double lat, double lng) =>
    lat > 35.4 && lat < 36.4 && lng > 128.1 && lng < 129.1;
