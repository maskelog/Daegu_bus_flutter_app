import '../models/bus_stop.dart';
import '../models/route_station.dart';

/// A marker's stable BIS id, never its display name or its draw order, picks the
/// stop shown on the home card and used for the arrival request.
BusStop? resolveMapStationId(
  String id, {
  required Iterable<RouteStation> route,
  required Iterable<BusStop> nearby,
}) {
  if (id.isEmpty) return null;
  for (final stop in nearby) {
    if (stop.getEffectiveStationId() == id) return stop;
  }
  for (final stop in route) {
    if (stop.stationId == id) {
      return BusStop(
        id: id,
        stationId: id,
        name: stop.stationName,
        latitude: stop.latitude,
        longitude: stop.longitude,
      );
    }
  }
  return null;
}
