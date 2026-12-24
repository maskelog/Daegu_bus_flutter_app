import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/bus_route.dart';

/// 노선 즐겨찾기 저장소 (SharedPreferences, 노선마다 JSON 한 줄, 추가한 순서)
class FavoriteRouteStore {
  FavoriteRouteStore._();

  static const String _key = 'favorite_routes';

  static final ValueNotifier<int> _changes = ValueNotifier(0);

  /// 저장이 끝날 때마다 알린다. 검색 등 다른 화면에서 바꿔도 노선도 탭이 따라간다.
  static Listenable get changes => _changes;

  static Future<List<BusRoute>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final routes = <BusRoute>[];
    for (final entry in prefs.getStringList(_key) ?? const <String>[]) {
      try {
        final route = BusRoute.fromJson(
          jsonDecode(entry) as Map<String, dynamic>,
        );
        if (route.id.isNotEmpty && !routes.contains(route)) routes.add(route);
      } catch (_) {
        // 깨진 항목은 건너뛴다.
      }
    }
    return routes;
  }

  static Future<bool> contains(String routeId) async =>
      (await load()).any((route) => route.id == routeId);

  /// [index]를 주면 그 자리에 넣는다(지우기 되돌리기용).
  static Future<void> add(BusRoute route, {int? index}) async {
    if (route.id.isEmpty) return;
    final routes = await load()
      ..remove(route);
    routes.insert((index ?? routes.length).clamp(0, routes.length), route);
    await _write(routes);
  }

  static Future<void> remove(String routeId) async {
    final routes = await load()
      ..removeWhere((route) => route.id == routeId);
    await _write(routes);
  }

  static Future<void> _write(List<BusRoute> routes) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_key, [
      for (final route in routes) jsonEncode(route.toJson()),
    ]);
    _changes.value++;
  }
}
