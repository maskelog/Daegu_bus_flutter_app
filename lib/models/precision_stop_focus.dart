import 'bus_arrival.dart';
import 'bus_stop.dart';
import 'route_station.dart';

/// Arrival identities captured when the user opens this stop. Never use the
/// displayed plate suffix or a stop's name as a vehicle identity.
class PrecisionStopFocus {
  final BusStop stop;
  final String routeId;
  final String direction;
  final Set<String> vehicleIds;

  PrecisionStopFocus.fromArrival(this.stop, BusArrival arrival)
    : routeId = arrival.routeId.trim(),
      direction = arrival.direction.trim(),
      vehicleIds = Set.unmodifiable(
        arrival.busInfoList
            .where((bus) => !bus.isOutOfService)
            .map((bus) => bus.crfId?.trim() ?? '')
            .where((id) => id.isNotEmpty),
      );

  int? indexIn(List<RouteStation> stations) {
    final id = stop.getEffectiveStationId();
    if (id.isEmpty) return null;
    final matches = [
      for (var i = 0; i < stations.length; i++)
        if (stations[i].stationId == id) i,
    ];
    if (matches.length == 1) return matches.single;
    final directed = matches.where(
      (i) =>
          (direction == '0' || direction == '1') &&
          stations[i].direction == direction,
    );
    return directed.length == 1 ? directed.single : null;
  }

  /// A native route may contain 0,0. Use a real coordinate pair from the selected stop.
  (double, double)? pointIn(List<RouteStation> stations) {
    final index = indexIn(stations);
    final station = index == null ? null : stations[index];
    for (final pair in [
      (stop.latitude, stop.longitude),
      (station?.latitude, station?.longitude),
    ]) {
      final (lat, lng) = pair;
      if (validStopPoint(lat, lng)) return (lat!, lng!);
    }
    return null;
  }

  static bool validStopPoint(double? lat, double? lng) =>
      lat != null &&
      lng != null &&
      lat.isFinite &&
      lng.isFinite &&
      lat > 32 &&
      lat < 39 &&
      lng > 124 &&
      lng < 133;

  bool matches(String route, String moveDir, String vehicleId) =>
      routeId == route &&
      (direction == '0' || direction == '1') &&
      direction == moveDir &&
      vehicleIds.contains(vehicleId);
}
