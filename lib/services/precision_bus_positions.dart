import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../utils/bus_positions.dart';

enum BusPositionSource {
  legacy('BIS', '대구 BIS'),
  stop('DAEGU_BIS_STOP', '대구 BIS · 정류장 기준'),
  national('KLID_GNSS', '전국 GNSS'),
  city('DAEGU_ACCUBUS', '대구 초정밀');

  const BusPositionSource(this.wire, this.label);
  final String wire;
  final String label;
}

class BusMapPosition {
  final double latitude;
  final double longitude;
  final String label;
  final DateTime? observedAt;
  final DateTime? expiresAt;

  const BusMapPosition(
    this.latitude,
    this.longitude,
    this.label, {
    this.observedAt,
    this.expiresAt,
  });
}

class BusPositionSnapshot {
  final List<BusMapPosition> buses;
  final BusPositionSource source;

  const BusPositionSnapshot(
    this.buses, {
    this.source = BusPositionSource.legacy,
  });
  static const empty = BusPositionSnapshot([]);
  bool get isGnss => source == BusPositionSource.national;
  Duration get interval => Duration(
    seconds: buses.isNotEmpty && (isGnss || source == BusPositionSource.city)
        ? 20
        : 90,
  );

  BusPositionSnapshot visibleAt(DateTime now) {
    final fresh = buses
        .where((b) => b.expiresAt?.isAfter(now) ?? true)
        .toList();
    return fresh.isEmpty ? empty : BusPositionSnapshot(fresh, source: source);
  }
}

typedef DaeguSample = ({BusPositionSnapshot snapshot, int retryAfter});

/// The handset sends only a route ID. The OpenAPI key stays on the proxy.
class PrecisionBusPositions {
  static const _proxyUrl = String.fromEnvironment('PRECISION_BUS_PROXY_URL');
  static const freshness = Duration(seconds: 90);
  final Uri? endpoint;
  final Future<http.Response> Function(Uri) get;
  final Future<http.Response> Function(Uri) post;
  final bool allowManual;
  final DateTime Function() now;

  PrecisionBusPositions({
    Uri? endpoint,
    Future<http.Response> Function(Uri)? get,
    Future<http.Response> Function(Uri)? post,
    this.allowManual = const bool.fromEnvironment('PRECISION_BUS_DAEGU_MANUAL'),
    DateTime Function()? now,
  }) : endpoint = endpoint ?? Uri.tryParse(_proxyUrl),
       get = get ?? ((uri) => _fetch(uri)),
       post = post ?? ((uri) => _fetch(uri, manual: true)),
       now = now ?? DateTime.now;

  static Future<http.Response> _fetch(Uri uri, {bool manual = false}) async {
    final client = http.Client();
    try {
      final request = http.Request(manual ? 'POST' : 'GET', uri)
        ..followRedirects = false;
      if (manual) request.headers['X-Bus-Action'] = 'manual-sample';
      final response = await client
          .send(request)
          .timeout(Duration(seconds: manual ? 8 : 4));
      final bytes = <int>[];
      await for (final chunk in response.stream.timeout(
        const Duration(seconds: 4),
      )) {
        if (bytes.length + chunk.length > 512 * 1024) {
          throw const FormatException('Precision response too large');
        }
        bytes.addAll(chunk);
      }
      return http.Response.bytes(bytes, response.statusCode);
    } finally {
      client.close();
    }
  }

  bool get isConfigured {
    final uri = endpoint;
    return uri != null &&
        uri.scheme == 'https' &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty &&
        !uri.hasQuery &&
        !uri.hasFragment;
  }

  bool canSample(String? id) =>
      allowManual &&
      isConfigured &&
      id == '3000623002' &&
      endpoint!.path == '/api/precision/positions';

  // Only the explicit map-button handler calls this. Never call from load().
  Future<DaeguSample> sample(String routeId) async {
    const unavailable = (snapshot: BusPositionSnapshot.empty, retryAfter: 300);
    if (!canSample(routeId)) return unavailable;
    try {
      final uri = endpoint!.replace(
        path: '/api/precision/daegu-sample',
        queryParameters: {'routeId': routeId},
      );
      final response = await post(uri).timeout(const Duration(seconds: 9));
      if (![200, 429].contains(response.statusCode) ||
          response.bodyBytes.length > 16384) {
        return unavailable;
      }
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (data is! Map ||
          data['routeId'] != routeId ||
          data['partial'] != true) {
        return unavailable;
      }
      final retry = data['retryAfter'];
      final wait = retry is int && retry >= 1 && retry <= 86400 ? retry : 300;
      final rows = data['buses'];
      if (response.statusCode != 200 || rows is! List || rows.length > 2) {
        return (snapshot: BusPositionSnapshot.empty, retryAfter: wait);
      }
      // A pre-fix proxy sent raw GPS under the same source name. The manual
      // layer must never silently mix those points with the city's map vertices.
      final mapped = rows.where((row) =>
          row is Map && row['coordinateSource'] == 'WEB_LAST_VERTEX').toList();
      final result = _parse(mapped, routeId, source: BusPositionSource.city);
      return (snapshot: result, retryAfter: wait);
    } catch (_) {
      return unavailable;
    }
  }

  Future<BusPositionSnapshot> load(
    String routeId,
    Future<Map<String, dynamic>?> Function(String) fallback,
  ) async {
    if (isConfigured && routeId.trim().isNotEmpty) {
      try {
        final uri = endpoint!.replace(queryParameters: {'routeId': routeId});
        final response = await get(uri).timeout(const Duration(seconds: 4));
        if (response.statusCode == 200 &&
            response.bodyBytes.length <= 512 * 1024) {
          final data = jsonDecode(utf8.decode(response.bodyBytes));
          if (data is Map && data['routeId'] == routeId) {
            for (final source in const [
              BusPositionSource.city,
              BusPositionSource.national,
              BusPositionSource.stop,
            ]) {
              final fresh = _parse(data['buses'], routeId, source: source);
              if (fresh.buses.isNotEmpty) return fresh;
            }
          }
        }
      } catch (_) {
        // Missing coverage, auth or transport must not break the old map.
      }
    }
    try {
      final legacy = await fallback(routeId)
          .timeout(const Duration(seconds: 8));
      // 대구 BIS realtime/pos는 차량 위치를 TM 좌표(body[].ngisXPos/ngisYPos)로만 준다.
      final tm = legacy == null ? const <BusPosition>[] : parseBusPositions(legacy);
      if (tm.isNotEmpty) {
        return BusPositionSnapshot([
          for (final bus in tm.take(120))
            BusMapPosition(
              bus.latitude,
              bus.longitude,
              bus.routeNo.isNotEmpty
                  ? bus.routeNo
                  : bus.vehicleNo.isNotEmpty
                      ? bus.vehicleNo
                      : routeId,
            ),
        ]);
      }
      return _parse(
        legacy?['buses'],
        routeId,
        source: BusPositionSource.legacy,
      );
    } catch (_) {
      return BusPositionSnapshot.empty;
    }
  }

  BusPositionSnapshot _parse(
    Object? records,
    String routeId, {
    required BusPositionSource source,
  }) {
    if (records is! List) return BusPositionSnapshot.empty;
    final seen = <String>{};
    final markers = <BusMapPosition>[];
    final time = now().toUtc();
    final city = source == BusPositionSource.city;
    final stop = source == BusPositionSource.stop;
    for (final row in records) {
      if (markers.length >= 120) break;
      if (row is! Map) continue;
      final lat = double.tryParse(row['latitude'].toString());
      final lng = double.tryParse(row['longitude'].toString());
      if (lat == null ||
          lng == null ||
          !(lat >= 32 && lat <= 39 && lng >= 124 && lng <= 132)) {
        continue;
      }
      final label = row['busNumber']?.toString().trim() ?? '';
      DateTime? observedAt;
      DateTime? expiry;
      if (source != BusPositionSource.legacy) {
        if (row['source'] != source.wire) continue;
        if ((city || stop) &&
            (!(lat >= 35.3 && lat <= 36.7 && lng >= 128 && lng <= 129.5) ||
                label.isEmpty ||
                label.length > 24 ||
                (routeId == '3000623002' && label != '623'))) {
          continue;
        }
        final raw = row[stop ? 'fetchedAt' : 'observedAt'];
        if (raw is! String) continue;
        final stamp = DateTime.tryParse(raw);
        if (stamp == null ||
            !stamp.isUtc ||
            time.difference(stamp) >= freshness ||
            stamp.isAfter(time.add(Duration(seconds: city || stop ? 0 : 10)))) {
          continue;
        }
        final key = city || stop
            ? '$lat,$lng'
            : row['vehicleId']?.toString().trim() ?? '';
        if (key.isEmpty || !seen.add(key)) continue;
        if (!stop) observedAt = stamp;
        expiry = stamp.add(freshness);
      }
      markers.add(
        BusMapPosition(
          lat,
          lng,
          label.isEmpty ? routeId : label,
          observedAt: observedAt,
          expiresAt: expiry,
        ),
      );
    }
    return markers.isEmpty
        ? BusPositionSnapshot.empty
        : BusPositionSnapshot(markers, source: source);
  }
}
