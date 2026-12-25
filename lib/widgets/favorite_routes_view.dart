import 'dart:async';

import 'package:flutter/material.dart';

import '../models/bus_arrival.dart';
import '../models/bus_route.dart';
import '../models/route_station.dart';
import '../services/api_service.dart';
import '../services/location_service.dart';
import '../services/trip_search_service.dart';
import '../utils/favorite_route_store.dart';
import '../utils/route_directions.dart';
import 'route_number_badge.dart';
import 'unified_bus_detail_widget.dart';

typedef RouteLocator = Future<(double, double)?> Function({required bool ask});
typedef RouteStationsLoader = Future<List<RouteStation>> Function(String routeId);
typedef StopArrivalsLoader = Future<List<BusArrival>> Function(String stationId);

/// 노선도 탭의 노선 즐겨찾기.
///
/// 노선마다 방향별로 내 위치에서 가장 가까운 정류장과 그 정류장에 오는 버스를 보여 준다.
/// 방향 줄을 누르면 버스 상세(승차 알람), 노선 줄을 누르면 노선도가 열린다.
class FavoriteRoutesView extends StatefulWidget {
  /// 노선도를 연다. 돌아오면 목록을 다시 읽는다.
  final Future<void> Function(BusRoute route) onOpenRoute;
  final RouteLocator? locate;
  final RouteStationsLoader? loadStations;
  final StopArrivalsLoader? loadArrivals;

  /// 이보다 멀면 걸어갈 정류장으로 보지 않고 도착 정보를 조회하지 않는다.
  static const double nearMeters = 1000;

  const FavoriteRoutesView({
    super.key,
    required this.onOpenRoute,
    this.locate,
    this.loadStations,
    this.loadArrivals,
  });

  @override
  State<FavoriteRoutesView> createState() => _FavoriteRoutesViewState();
}

class _FavoriteRoutesViewState extends State<FavoriteRoutesView>
    with WidgetsBindingObserver {
  List<BusRoute>? _routes;
  final Map<String, List<RouteDirection>> _directions = {};

  /// 정류장 ID → 도착 정보. 조회에 실패한 정류장은 null.
  Map<String, List<BusArrival>?> _arrivals = const {};
  (double, double)? _position;
  bool _locating = true;
  bool _inBackground = false;
  int _generation = 0;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    FavoriteRouteStore.changes.addListener(_refresh);
    _refresh();
    _ticker = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted && !_inBackground && TickerMode.valuesOf(context).enabled) {
        _refresh();
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    FavoriteRouteStore.changes.removeListener(_refresh);
    _ticker?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final wasInBackground = _inBackground;
    _inBackground =
        state != AppLifecycleState.resumed &&
        state != AppLifecycleState.inactive;
    if (wasInBackground && !_inBackground) _refresh();
  }

  /// [ask]가 true일 때만 위치 권한을 묻는다. 탭을 여는 것만으로는 묻지 않는다.
  Future<void> _refresh({bool ask = false}) async {
    final generation = ++_generation;
    bool stale() => !mounted || generation != _generation;

    final routes = await FavoriteRouteStore.load();
    if (stale()) return;
    setState(() => _routes = routes);
    if (routes.isEmpty) return;

    final loadStations =
        widget.loadStations ?? TripSearchService.routeStations;
    final located = (widget.locate ?? LocationService.locateForStops)(ask: ask);
    await Future.wait([
      for (final route in routes)
        loadStations(route.id).then((stations) {
          if (stale()) return;
          setState(() => _directions[route.id] = splitRouteDirections(stations));
        }),
    ]);
    final position = await located;
    if (stale()) return;
    setState(() {
      _position = position ?? _position;
      _locating = false;
    });
    if (_position == null) return;

    // 여러 노선의 가까운 정류장이 같으면 한 번만 조회한다.
    final stopIds = {
      for (final route in routes)
        for (final (_, stop) in _nearestStops(route))
          if (stop.meters <= FavoriteRoutesView.nearMeters)
            stop.station.stationId,
    }.toList();
    final loadArrivals = widget.loadArrivals ?? ApiService.getStationInfo;
    final results = await Future.wait([
      for (final id in stopIds)
        loadArrivals(id).then<List<BusArrival>?>((value) => value)
            .catchError((Object _) => null),
    ]);
    if (stale()) return;
    setState(() => _arrivals = Map.fromIterables(stopIds, results));
  }

  /// 방향마다 내 위치에서 가장 가까운 정류장
  List<(RouteDirection, NearestRouteStop)> _nearestStops(BusRoute route) {
    final position = _position;
    if (position == null) return const [];
    return [
      for (final direction in _directions[route.id] ?? const <RouteDirection>[])
        if (direction.nearestTo(position.$1, position.$2) case final stop?)
          (direction, stop),
    ];
  }

  BusArrival? _arrivalOf(BusRoute route, String direction, String stationId) {
    for (final arrival in _arrivals[stationId] ?? const <BusArrival>[]) {
      if (arrival.routeId.trim() != route.id) continue;
      final moveDir = arrival.direction.trim();
      if (moveDir.isEmpty || direction.isEmpty || moveDir == direction) {
        return arrival;
      }
    }
    return null;
  }

  Future<void> _open(BusRoute route) async {
    await widget.onOpenRoute(route);
    if (mounted) _refresh();
  }

  Future<void> _remove(BusRoute route) async {
    final index = _routes?.indexOf(route) ?? 0;
    await FavoriteRouteStore.remove(route.id);
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text('${route.routeNo}번을 노선 즐겨찾기에서 뺐어요.'),
        action: SnackBarAction(
          label: '되돌리기',
          onPressed: () => FavoriteRouteStore.add(route, index: index),
        ),
        persist: false,
        duration: const Duration(seconds: 5),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final routes = _routes;
    if (routes == null) return const SizedBox.shrink();
    if (routes.isEmpty) return const _NoFavorites();
    final theme = Theme.of(context);

    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        // 아래쪽은 떠 있는 내비게이션 바와 광고 높이만큼 비운다.
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 140),
        children: [
          Text(
            '노선 즐겨찾기',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          if (_position == null && !_locating) ...[
            _LocationPrompt(onPressed: () => _refresh(ask: true)),
            const SizedBox(height: 12),
          ],
          for (final route in routes) ...[
            _buildCard(theme, route),
            const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }

  Widget _buildCard(ThemeData theme, BusRoute route) {
    final colorScheme = theme.colorScheme;
    final directions = _directions[route.id];
    final stops = _nearestStops(route);
    final near = [
      for (final item in stops)
        if (item.$2.meters <= FavoriteRoutesView.nearMeters) item,
    ];
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );

    String? note;
    if (directions == null) {
      note = '정류장을 불러오는 중…';
    } else if (directions.isEmpty) {
      note = '정류장 목록을 불러오지 못했어요.';
    } else if (_position == null) {
      note = _locating ? '내 위치를 확인하는 중…' : null;
    } else if (near.isEmpty && stops.isNotEmpty) {
      final closest = stops
          .map((item) => item.$2)
          .reduce((a, b) => a.meters <= b.meters ? a : b);
      note =
          '근처에 정류장이 없어요. 가장 가까운 곳은 '
          '${closest.station.stationName} · ${formatMeters(closest.meters)}';
    }

    return Material(
      color: colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => _open(route),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
              child: Row(
                children: [
                  RouteNumberBadge(routeNo: route.routeNo),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _corridor(route, directions),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '${route.routeNo}번 노선 즐겨찾기 해제',
                    onPressed: () => _remove(route),
                    icon: Icon(Icons.star_rounded, color: colorScheme.primary),
                  ),
                ],
              ),
            ),
          ),
          if (note != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: Text(note, style: muted),
            ),
          for (final (direction, stop) in near) ...[
            Divider(height: 1, color: colorScheme.outlineVariant),
            _DirectionRow(
              direction: direction,
              stop: stop,
              arrival: _arrivalOf(
                route,
                direction.code,
                stop.station.stationId,
              ),
              loaded: _arrivals.containsKey(stop.station.stationId),
              failed:
                  _arrivals.containsKey(stop.station.stationId) &&
                  _arrivals[stop.station.stationId] == null,
            ),
          ],
        ],
      ),
    );
  }

  String _corridor(BusRoute route, List<RouteDirection>? directions) {
    final start = route.startPoint.trim();
    final end = route.endPoint.trim();
    bool known(String value) => value.isNotEmpty && !value.contains('정보 없음');
    if (known(start) && known(end)) return '$start ⇄ $end';
    if (directions != null && directions.isNotEmpty) {
      final stations = directions.first.stations;
      return '${stations.first.stationName} ⇄ ${stations.last.stationName}';
    }
    return '${route.routeNo}번 노선도';
  }
}

/// 한 방향의 가까운 정류장과 다음 버스
class _DirectionRow extends StatelessWidget {
  final RouteDirection direction;
  final NearestRouteStop stop;
  final BusArrival? arrival;
  final bool loaded;
  final bool failed;

  const _DirectionRow({
    required this.direction,
    required this.stop,
    required this.arrival,
    required this.loaded,
    required this.failed,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final arrival = this.arrival;
    final bus = arrival?.firstBus;
    final running =
        bus != null && !bus.isOutOfService && bus.getRemainingMinutes() >= 0;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );
    final stops = RegExp(r'\d+').firstMatch(bus?.remainingStops ?? '')?.group(0);

    return InkWell(
      onTap: running
          ? () => showUnifiedBusDetailModal(
              context,
              arrival!,
              stop.station.stationId,
              stop.station.stationName,
            )
          : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(direction.label, style: muted),
                  const SizedBox(height: 2),
                  Text(
                    stop.station.stationName,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    stop.meters < 30
                        ? '바로 근처'
                        : '내 위치에서 ${formatMeters(stop.meters)}',
                    style: muted,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            if (!running)
              Text(
                !loaded
                    ? '확인 중…'
                    : failed
                    ? '도착 정보 확인 실패'
                    : '오는 버스 없음',
                style: muted,
              )
            else ...[
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    arrival!.getFirstArrivalTimeText(),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: colorScheme.primary,
                    ),
                  ),
                  if (stops != null) Text('$stops 개소전', style: muted),
                ],
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: colorScheme.onSurfaceVariant,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LocationPrompt extends StatelessWidget {
  final VoidCallback onPressed;

  const _LocationPrompt({required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.secondaryContainer,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '내 위치를 알면 가까운 정류장과 도착 시간을 보여 드려요.',
                style: TextStyle(color: colorScheme.onSecondaryContainer),
              ),
            ),
            TextButton(onPressed: onPressed, child: const Text('위치 확인')),
          ],
        ),
      ),
    );
  }
}

class _NoFavorites extends StatelessWidget {
  const _NoFavorites();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(32, 16, 32, 140),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.star_outline_rounded,
              size: 64,
              color: colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 16),
            Text(
              '자주 보는 노선을 모아 보세요',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '버스 번호를 검색해 별을 누르면\n가까운 정류장과 오는 버스가 여기 보여요.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
