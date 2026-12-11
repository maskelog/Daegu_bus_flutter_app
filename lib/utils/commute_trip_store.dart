import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/commute_trip.dart';

/// 출근·퇴근 즐겨찾기 저장소 (SharedPreferences, 칸마다 JSON 한 줄)
class CommuteTripStore {
  CommuteTripStore._();

  static const String _key = 'commute_trips';

  static Future<Map<CommuteSlot, CommuteTrip>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final trips = <CommuteSlot, CommuteTrip>{};
    for (final entry in prefs.getStringList(_key) ?? const <String>[]) {
      try {
        final trip = CommuteTrip.fromJson(
          jsonDecode(entry) as Map<String, dynamic>,
        );
        if (trip != null) trips[trip.slot] = trip;
      } catch (_) {
        // 깨진 항목은 건너뛴다.
      }
    }
    return trips;
  }

  static Future<void> save(CommuteTrip trip) async {
    final trips = await load();
    trips[trip.slot] = trip;
    await _write(trips);
  }

  static Future<void> remove(CommuteSlot slot) async {
    final trips = await load();
    trips.remove(slot);
    await _write(trips);
  }

  static Future<void> _write(Map<CommuteSlot, CommuteTrip> trips) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _key,
      [
        for (final slot in CommuteSlot.values)
          if (trips[slot] != null) jsonEncode(trips[slot]!.toJson()),
      ],
    );
  }
}
