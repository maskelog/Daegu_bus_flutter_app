import 'dart:async';

import 'package:flutter/material.dart';

import '../models/bus_arrival.dart';
import '../models/bus_route.dart';
import '../models/bus_stop.dart';
import '../models/precision_stop_focus.dart';
import '../models/route_station.dart';
import '../services/accubus_service.dart';
import '../services/alighting_alarm_service.dart';
import '../services/api_service.dart';
import '../widgets/alighting_alarm_dialog.dart';
import '../widgets/alighting_progress_card.dart';
import '../widgets/favorite_routes_view.dart';
import '../widgets/home_search_bar.dart';
import '../widgets/precision_bus_row.dart';
import '../widgets/precision_status.dart';
import '../widgets/route_station_row.dart';
import '../widgets/unified_bus_detail_widget.dart';
import '../utils/favorite_route_store.dart';
import '../utils/precision_bus_placement.dart';
import '../utils/route_branding.dart';
import '../utils/route_directions.dart';
import 'map_screen.dart';

class RouteMapScreen extends StatefulWidget {
  final BusRoute? initialRoute;
  final PrecisionStopFocus? stopFocus;
  final PrecisionBusTracker Function(String routeId)? trackerFactory;
  final bool showHeader;

  /// 홈 탭에 임베드된 경우 정류장을 홈에서 보여주기 위한 콜백.
  /// null이면 (검색에서 push된 경우) BusStop을 결과로 pop한다.
  final ValueChanged<BusStop>? onShowStationOnHome;

  const RouteMapScreen({
    super.key,
    this.initialRoute,
    this.stopFocus,
    this.trackerFactory,
    this.showHeader = true,
    this.onShowStationOnHome,
  });

  @override
  State<RouteMapScreen> createState() => _RouteMapScreenState();
}

class _RouteMapScreenState extends State<RouteMapScreen>
    with WidgetsBindingObserver {
  bool _isLoading = false;
  String? _errorMessage;
  BusRoute? _selectedRoute;
  List<RouteStation> _routeStations = [];
  List<RouteDirection> _directions = const [];

  /// 목록에 보여 주는 방향([RouteDirection.code])
  String _visibleDirection = '';
  bool _isFavoriteRoute = false;

  /// 켜져 있는 하차 알람 (노선 목록 표시와 상단 진행 카드용)
  AlightingAlarmStatus _alightingStatus = AlightingAlarmStatus.inactive;

  /// 하차 알람이 켜져 있는 동안 진행 카드를 갱신하는 타이머
  Timer? _alightingPoller;

  /// 노선 상세 스크롤. 진행 카드가 생기거나 사라질 때 보던 위치를 유지하는 데 쓴다.
  final ScrollController _detailsScroll = ScrollController();
  final GlobalKey _progressCardKey = GlobalKey();
  final GlobalKey _focusStopKey = GlobalKey();
  int? _focusedStopIndex;

  /// 선택한 노선의 초정밀 차량 위치 (대구시 버스정보 웹의 "초정밀 버스")
  PrecisionBusTracker? _precision;
  bool _precisionEnabled = true;
  bool _appVisible = true;
  bool _tabVisible = true;
  bool _coveredByMap = false;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _precision?.dispose();
    _alightingPoller?.cancel();
    _detailsScroll.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appVisible = state == AppLifecycleState.resumed;
    // HOME, lock and interruptions end the session until deliberate reactivation.
    if (!_appVisible) {
      _precision?.removeListener(_onPrecisionChanged);
      _precision?.dispose();
      _precision = null;
      if (_precisionEnabled && mounted) setState(() => _precisionEnabled = false);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 홈 탭(IndexedStack)에 임베드되면 다른 탭이 보일 때 TickerMode가 꺼진다.
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible != _tabVisible) {
      _tabVisible = visible;
      _syncPrecisionRunning();
    }
  }

  void _resetPrecision(String routeId) {
    final old = _precision;
    if (old != null && old.routeId == routeId) return;
    if (!_appVisible || !_precisionEnabled) return;
    old?.removeListener(_onPrecisionChanged);
    old?.dispose();
    _precision = (widget.trackerFactory?.call(routeId) ?? PrecisionBusTracker(routeId))
      ..addListener(_onPrecisionChanged);
    _syncPrecisionRunning();
  }

  void _onPrecisionChanged() {
    if (mounted) setState(() {});
  }

  /// 화면이 보이고, 켜져 있고, 지도 화면에 가려지지 않았을 때만 조회한다.
  void _syncPrecisionRunning() {
    final tracker = _precision;
    if (tracker == null) return;
    final shouldRun =
        _precisionEnabled && _appVisible && _tabVisible && !_coveredByMap;
    if (shouldRun) {
      tracker.start();
    } else {
      tracker.stop();
    }
  }

  void _togglePrecision(bool enabled) {
    // 사용자가 스위치를 눌렀다면 화면은 보이는 중이다. 수명 주기 값이 resumed로
    // 돌아오지 않은 채 남아 있어도(S25·Android 17에서 확인) 켤 수 있어야 한다.
    _appVisible = true;
    setState(() => _precisionEnabled = enabled);
    if (enabled && _selectedRoute != null) _resetPrecision(_selectedRoute!.id);
    _syncPrecisionRunning();
  }

  /// 진행 카드가 목록 위에서 차지하는 높이(아래 간격 포함). 없으면 0.
  double _progressCardExtent() {
    if (!_alightingStatus.active) return 0;
    final box =
        _progressCardKey.currentContext?.findRenderObject() as RenderBox?;
    return box == null || !box.hasSize ? 0 : box.size.height + 16;
  }

  /// 하차 알람 상태를 바꾼다. 목록 중간을 보고 있을 때 진행 카드가 생기거나
  /// 높이가 바뀌어도 정류장 줄이 밀려나지 않도록 그만큼 스크롤을 보정한다.
  void _setAlightingStatus(AlightingAlarmStatus status) {
    final before = _progressCardExtent();
    setState(() => _alightingStatus = status);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_detailsScroll.hasClients) return;
      final delta = _progressCardExtent() - before;
      final position = _detailsScroll.position;
      if (delta == 0 || position.pixels <= 0) return;
      _detailsScroll.jumpTo(
        (position.pixels + delta).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        ),
      );
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _appVisible = state == null || state == AppLifecycleState.resumed;
    _precisionEnabled = _appVisible;
    _refreshAlightingStatus();
    if (widget.initialRoute != null) {
      _selectedRoute = widget.initialRoute;
      _isLoading = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _selectRoute(widget.initialRoute!);
      });
    }
  }

  Future<void> _selectRoute(BusRoute route) async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _selectedRoute = route;
      _routeStations = [];
      _directions = const [];
      _focusedStopIndex = null;
      _isFavoriteRoute = false;
    });
    _resetPrecision(route.id);
    FavoriteRouteStore.contains(route.id).then((favorite) {
      if (!mounted || _selectedRoute?.id != route.id) return;
      setState(() => _isFavoriteRoute = favorite);
    });

    // 정류장 목록과 상세 정보를 병렬 요청하되, 먼저 도착하는 쪽부터 UI 반영
    final stationsFuture = ApiService.getRouteStations(route.id)
        .then((data) {
          if (!mounted || _selectedRoute?.id != route.id) return;
          final stations = data.map((s) => RouteStation.fromJson(s)).toList()
            ..sort(RouteStation.compareInRoute);
          setState(() {
            _routeStations = stations;
            _directions = splitRouteDirections(stations);
            _focusedStopIndex = widget.stopFocus?.indexIn(stations);
            _visibleDirection = _initialDirection(stations);
          });
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final anchor = _focusStopKey.currentContext;
            if (anchor != null && mounted && _selectedRoute?.id == route.id) {
              Scrollable.ensureVisible(anchor, alignment: 0.68);
            }
          });
        })
        .catchError((e) {
          if (!mounted || _selectedRoute?.id != route.id) return;
          setState(() {
            _errorMessage = '정류장 목록을 불러오지 못했습니다: $e';
          });
        });

    final detailsFuture = ApiService.getBusRouteDetails(route.id)
        .then((detailed) {
          if (!mounted || _selectedRoute?.id != route.id || detailed == null) return;
          setState(() {
            _selectedRoute = _mergeRoute(route, detailed);
          });
        })
        .catchError((_) {
          /* 상세 정보는 실패해도 초기 route 유지 */
        });

    await Future.wait([stationsFuture, detailsFuture]);
    if (!mounted || _selectedRoute?.id != route.id) return;
    setState(() {
      _isLoading = false;
    });
  }

  List<RouteStation> get _visibleStations => [
    for (final station in _routeStations)
      if (station.direction == _visibleDirection) station,
  ];

  /// 처음 보여 줄 방향: 선택한 정류장 → 하차 알람 정류장 → 도착 정보의 방향 → 첫 방향
  String _initialDirection(List<RouteStation> stations) {
    final focused = _focusedStopIndex;
    if (focused != null) return stations[focused].direction;
    for (final station in stations) {
      if (_isAlightingTarget(station)) return station.direction;
    }
    final wanted = widget.stopFocus?.direction;
    if (_directions.any((d) => d.code == wanted)) return wanted!;
    return _directions.isEmpty ? '' : _directions.first.code;
  }

  Future<void> _toggleFavoriteRoute() async {
    final route = _selectedRoute!;
    final favorite = !_isFavoriteRoute;
    setState(() => _isFavoriteRoute = favorite);
    if (favorite) {
      await FavoriteRouteStore.add(route);
    } else {
      await FavoriteRouteStore.remove(route.id);
    }
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            favorite
                ? '${route.routeNo}번을 노선 즐겨찾기에 넣었어요. 노선도 탭에서 볼 수 있어요.'
                : '${route.routeNo}번을 노선 즐겨찾기에서 뺐어요.',
          ),
        ),
      );
  }

  Future<void> _openFavoriteRoute(BusRoute route) async {
    final result = await Navigator.of(context).push<Object?>(
      MaterialPageRoute(builder: (_) => RouteMapScreen(initialRoute: route)),
    );
    if (result is BusStop && mounted) _showStationOnHome(result);
  }

  BusRoute _mergeRoute(BusRoute base, BusRoute detailed) {
    return base.copyWith(
      routeNo: detailed.routeNo.isNotEmpty ? detailed.routeNo : base.routeNo,
      routeTp: detailed.routeTp.isNotEmpty ? detailed.routeTp : base.routeTp,
      startPoint: detailed.startPoint.isNotEmpty
          ? detailed.startPoint
          : base.startPoint,
      endPoint: detailed.endPoint.isNotEmpty
          ? detailed.endPoint
          : base.endPoint,
      routeDescription: (detailed.routeDescription?.isNotEmpty ?? false)
          ? detailed.routeDescription
          : base.routeDescription,
    );
  }

  Future<void> _refreshAlightingStatus() async {
    final status = await AlightingAlarmService.status();
    if (!mounted) return;
    _setAlightingStatus(status);
    if (status.active) {
      _alightingPoller ??= Timer.periodic(
        const Duration(seconds: 3),
        (_) => _refreshAlightingStatus(),
      );
    } else {
      _alightingPoller?.cancel();
      _alightingPoller = null;
    }
  }

  /// 시작 요청 직후에는 네이티브 서비스가 아직 상태를 채우지 않았을 수 있어 잠깐 다시 조회한다.
  Future<void> _refreshAlightingStatusUntilActive() async {
    for (var i = 0; i < 6 && mounted; i++) {
      await _refreshAlightingStatus();
      if (_alightingStatus.active) return;
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
  }

  Future<void> _stopAlightingFromBanner() async {
    await AlightingAlarmService.stop();
    if (!mounted) return;
    _setAlightingStatus(AlightingAlarmStatus.inactive);
    _alightingPoller?.cancel();
    _alightingPoller = null;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(const SnackBar(content: Text('하차 알람을 껐어요.')));
  }

  /// 목록의 하차 알람 버튼을 처리 중인 정류장 (중복 탭 방지·스피너 표시)
  String? _alightingBusyStationId;

  bool _isAlightingTarget(RouteStation station) =>
      _alightingStatus.active &&
      station.stationId == _alightingStatus.targetStationId;

  /// 노선 목록의 하차 알람 버튼: 켜진 정류장이면 끄고, 아니면 설정 다이얼로그 후 켠다.
  Future<void> _toggleAlightingFromList(RouteStation station) async {
    if (_alightingBusyStationId != null) return;
    if (_isAlightingTarget(station)) {
      setState(() => _alightingBusyStationId = station.stationId);
      await _stopAlightingFromBanner();
      if (mounted) setState(() => _alightingBusyStationId = null);
      return;
    }

    final options = await showAlightingAlarmDialog(
      context,
      stationName: station.stationName,
      routeNo: _selectedRoute?.routeNo,
    );
    if (options == null || !mounted) return;

    setState(() => _alightingBusyStationId = station.stationId);
    Future<AlightingAlarmStartResult> start([String? effectiveId]) =>
        AlightingAlarmService.start(
          target: station,
          effectiveStationId: effectiveId,
          routeStations: _routeStations,
          routeNo: _selectedRoute?.routeNo,
          radiusMeters: options.radiusMeters,
          alarmSound: options.alarmSound,
        );
    var result = await start();
    // 정류장 시트처럼 bsId만 DB에 있는 경우를 위해 변환 ID로 한 번 더 시도한다.
    if (result == AlightingAlarmStartResult.noCoordinates) {
      final converted = await ApiService.getStationIdFromBsId(station.stationId)
          .catchError((_) => null);
      if (converted != null &&
          converted.isNotEmpty &&
          converted != station.stationId) {
        result = await start(converted);
      }
    }
    if (!mounted) return;
    if (isAlightingStarted(result)) {
      await _refreshAlightingStatusUntilActive();
    }
    if (!mounted) return;
    setState(() => _alightingBusyStationId = null);
    showAlightingStartResult(
      context,
      result: result,
      stationName: station.stationName,
      radiusMeters: options.radiusMeters,
      onCancelled: _refreshAlightingStatus,
    );
  }

  Future<void> _showStationArrivals(RouteStation station) async {
    final colorScheme = Theme.of(context).colorScheme;
    await showModalBottomSheet(
      context: context,
      backgroundColor: colorScheme.surface,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _StationArrivalsSheet(
        parentContext: context,
        station: station,
        currentRouteNo: _selectedRoute?.routeNo,
        routeStations: _routeStations,
        onShowOnHome: _showStationOnHome,
        onAlightingCancelled: _refreshAlightingStatus,
      ),
    );
    _refreshAlightingStatusUntilActive();
  }

  void _showStationOnHome(BusStop stop) {
    final callback = widget.onShowStationOnHome;
    if (callback != null) {
      callback(stop);
    } else {
      Navigator.of(context).pop(stop);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      backgroundColor: colorScheme.surface,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            if (widget.showHeader)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Row(
                  children: [
                    HeaderCircleButton(
                      icon: Icons.arrow_back_rounded,
                      semanticLabel: '뒤로가기',
                      semanticHint: '이전 화면으로 이동',
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: HeaderTitlePill(
                        // 좁은 화면에서는 장식 아이콘보다 노선 번호가 먼저다.
                        leadingIcon: MediaQuery.sizeOf(context).width < 400
                            ? null
                            : Icons.directions_bus_rounded,
                        title: _selectedRoute != null
                            ? '${_selectedRoute!.routeNo}번 버스'
                            : '버스 노선',
                      ),
                    ),
                    if (_selectedRoute != null) ...[
                      const SizedBox(width: 10),
                      HeaderCircleButton(
                        icon: _isFavoriteRoute
                            ? Icons.star_rounded
                            : Icons.star_outline_rounded,
                        iconColor:
                            _isFavoriteRoute ? colorScheme.primary : null,
                        semanticLabel: _isFavoriteRoute
                            ? '노선 즐겨찾기 해제'
                            : '노선 즐겨찾기 추가',
                        onPressed: _toggleFavoriteRoute,
                      ),
                    ],
                    if (_selectedRoute != null &&
                        _routeStations.isNotEmpty) ...[
                      const SizedBox(width: 10),
                      HeaderCircleButton(
                        icon: Icons.map_rounded,
                        semanticLabel: '지도',
                        semanticHint: '지도에서 보기',
                        onPressed: () async {
                          // 지도 화면이 같은 노선을 따로 조회하므로 그동안 멈춘다.
                          _coveredByMap = true;
                          _syncPrecisionRunning();
                          final result = await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => MapScreen(
                                routeId: _selectedRoute!.id,
                                // 보고 있는 방향의 정류장만 핀으로 찍는다.
                                routeStations: _visibleStations,
                                precisionEnabled: _precisionEnabled,
                                stopFocus: widget.stopFocus,
                                trackerFactory: widget.trackerFactory,
                              ),
                            ),
                          );
                          _coveredByMap = false;
                          _syncPrecisionRunning();
                          // 지도에서 '홈에서 보기' 선택 시 홈까지 전달
                          if (result is BusStop && mounted) {
                            _showStationOnHome(result);
                          }
                        },
                      ),
                    ],
                  ],
                ),
              ),
            if (_isLoading && _selectedRoute == null)
              const LinearProgressIndicator(minHeight: 2),
            if (_errorMessage != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16.0),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline, color: colorScheme.error),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _errorMessage!,
                          style: TextStyle(color: colorScheme.onErrorContainer),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            Expanded(
              child: _selectedRoute != null
                  ? _buildRouteDetails()
                  : FavoriteRoutesView(onOpenRoute: _openFavoriteRoute),
            ),
          ],
        ),
      ),
    );
  }

  /// 정류장 순번 → 그 정류장과 다음 정류장 사이를 달리는 초정밀 차량들
  Map<int, List<PrecisionBusPlacement>> _groupPlacements(List<PrecisionBus> buses) {
    if (buses.isEmpty || _routeStations.isEmpty) {
      return const {};
    }
    final grouped = <int, List<PrecisionBusPlacement>>{};
    for (final placement in placePrecisionBuses(
      _routeStations,
      buses,
    )) {
      (grouped[placement.afterIndex] ??= []).add(placement);
    }
    return grouped;
  }

  Widget _buildPrecisionToggle(ThemeData theme, int located, int placed) {
    final tracker = _precision;
    final colors = theme.colorScheme;
    final status = precisionStatus(
      enabled: _precisionEnabled, loaded: tracker?.loaded ?? false,
      failed: tracker?.failed ?? false, listed: tracker?.listedVehicleCount ?? 0,
      located: located, placed: placed,
    );
    return Material(
      color: _precisionEnabled ? colors.secondaryContainer : colors.surface,
      borderRadius: BorderRadius.circular(12),
      child: SwitchListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Text('초정밀 버스 위치', style: theme.textTheme.titleSmall),
        subtitle: Text(status),
        value: _precisionEnabled, onChanged: _togglePrecision,
      ),
    );
  }

  Widget _buildDirectionSelector() {
    final colorScheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: double.infinity,
      child: SegmentedButton<String>(
        showSelectedIcon: false,
        style: SegmentedButton.styleFrom(
          selectedBackgroundColor: colorScheme.primary,
          selectedForegroundColor: colorScheme.onPrimary,
          foregroundColor: colorScheme.onSurfaceVariant,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        ),
        segments: [
          for (final direction in _directions)
            ButtonSegment(
              value: direction.code,
              label: Semantics(
                label: direction.label,
                excludeSemantics: true,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      direction.terminal,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const Text('방향', style: TextStyle(fontSize: 11)),
                  ],
                ),
              ),
            ),
        ],
        selected: {_visibleDirection},
        onSelectionChanged: (selection) =>
            setState(() => _visibleDirection = selection.single),
      ),
    );
  }

  Widget _buildRouteDetails() {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final route = _selectedRoute!;
    final buses = _precisionEnabled ? _precision?.buses ?? const <PrecisionBus>[] : const <PrecisionBus>[];
    final grouped = _groupPlacements(buses);
    final placed = grouped.values.fold<int>(0, (n, rows) => n + rows.length);
    final now = DateTime.now();

    return SingleChildScrollView(
      controller: _detailsScroll,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildRouteHeaderCard(route, theme, colorScheme),
          const SizedBox(height: 16),
          if (_alightingStatus.active) ...[
            AlightingProgressCard(
              key: _progressCardKey,
              status: _alightingStatus,
              onStop: _stopAlightingFromBanner,
            ),
            const SizedBox(height: 16),
          ],
          Card(
            color: colorScheme.surfaceContainerHighest,
            elevation: 2,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.location_on, color: colorScheme.primary),
                      const SizedBox(width: 8),
                      Text(
                        '정류장 목록 (${_visibleStations.length}개)',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _buildPrecisionToggle(theme, buses.length, placed),
                  if (widget.stopFocus != null && !_isLoading && _focusedStopIndex == null)
                    Text('선택한 정류장의 구간을 특정할 수 없어 전체 노선을 표시해요.',
                        style: theme.textTheme.bodySmall),
                  if (_directions.length > 1) ...[
                    const SizedBox(height: 12),
                    _buildDirectionSelector(),
                  ],
                  const SizedBox(height: 8),
                  if (_routeStations.isNotEmpty)
                    ..._routeStations.asMap().entries.expand((entry) {
                      final index = entry.key;
                      final station = entry.value;
                      if (station.direction != _visibleDirection) {
                        return const <Widget>[];
                      }
                      bool sameDirection(int i) =>
                          i >= 0 &&
                          i < _routeStations.length &&
                          _routeStations[i].direction == station.direction;
                      return [
                        if (index == _focusedStopIndex)
                          Align(
                            key: _focusStopKey,
                            alignment: Alignment.centerLeft,
                            // 앱 칩 테마의 글자색이 밝은 테마에서 배경과 겹쳐 안 보였다.
                            child: Chip(
                              backgroundColor: theme.colorScheme.secondaryContainer,
                              side: BorderSide.none,
                              avatar: Icon(Icons.place_outlined, size: 18,
                                  color: theme.colorScheme.onSecondaryContainer),
                              label: Text('선택한 정류장 · ${station.stationName}',
                                  style: TextStyle(
                                      color: theme.colorScheme.onSecondaryContainer)),
                            ),
                          ),
                        RouteStationRow(
                          index: station.sequenceNo - 1,
                          station: station,
                          isFirst: !sameDirection(index - 1),
                          isLast: !sameDirection(index + 1),
                          isAlightingTarget: _isAlightingTarget(station),
                          alightingBusy:
                              _alightingBusyStationId == station.stationId,
                          showAlightingButton:
                              AlightingAlarmService.isSupported,
                          onTap: () => _showStationArrivals(station),
                          onAlightingPressed: () =>
                              _toggleAlightingFromList(station),
                        ),
                        for (final placement
                            in grouped[index] ??
                                const <PrecisionBusPlacement>[])
                          PrecisionBusRow(
                            placement: placement,
                            selectedArrival: widget.stopFocus?.matches(
                              route.id, placement.bus.moveDir, placement.bus.crfId,
                            ) ?? false,
                            ageSeconds: placement.bus.fix.ageSeconds(
                              now,
                            ),
                          ),
                      ];
                    })
                  else if (_isLoading)
                    Text(
                      '정류장 정보를 불러오는 중입니다...',
                      style: TextStyle(color: colorScheme.onSurfaceVariant),
                    )
                  else
                    Text(
                      '정류장 정보가 없습니다.',
                      style: TextStyle(color: colorScheme.onSurfaceVariant),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }

  Widget _buildRouteHeaderCard(
    BusRoute route,
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
    final brandLabel =
        resolveRouteBrandingForRoute(route)?.label ?? route.getRouteTypeName();
    final typeName =
        '대구 $brandLabel'
        '버스';
    final hasStart =
        route.startPoint.trim().isNotEmpty && route.startPoint != '출발지 정보 없음';
    final hasEnd =
        route.endPoint.trim().isNotEmpty && route.endPoint != '도착지 정보 없음';
    final corridor = (hasStart && hasEnd)
        ? '${route.startPoint} ↔ ${route.endPoint}'
        : null;

    final desc = _parseDescription(route.routeDescription);
    final firstLast = (desc.firstTm != null && desc.lastTm != null)
        ? '${desc.firstTm} ~ ${desc.lastTm}'
        : null;
    final intervalLabel = desc.interval != null
        ? '배차간격 ${desc.interval}'
        : null;
    final tripLabel = desc.tripCount != null ? '${desc.tripCount}회' : null;

    final line1 = [typeName, if (corridor != null) corridor].join(' | ');
    final line2Parts = [
      if (firstLast != null) firstLast,
      if (intervalLabel != null) intervalLabel,
      if (tripLabel != null) tripLabel,
    ];
    final line2 = line2Parts.join(' | ');

    return Card(
      color: colorScheme.surfaceContainerHighest,
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              line1,
              style: theme.textTheme.titleMedium?.copyWith(
                color: colorScheme.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (line2.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                line2,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            if (desc.company != null) ...[
              const SizedBox(height: 4),
              Text(
                desc.company!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  _RouteDescription _parseDescription(String? raw) {
    if (raw == null || raw.isEmpty) return const _RouteDescription();
    // 우선 " | " 구분자로 파싱 시도 (avgTm/comNm 내부의 쉼표 보존)
    List<String> parts = raw.contains(' | ')
        ? raw.split(' | ')
        : raw.split(', ');
    String? interval;
    String? company;
    String? firstTm;
    String? lastTm;
    String? tripCount;

    String? pending; // 이전 필드 이어 붙이기 (쉼표 분리된 경우 보정)
    String? pendingKey;
    void flush() {
      if (pending == null || pendingKey == null) return;
      final v = pending!.trim();
      if (v.isNotEmpty && v != '정보 없음') {
        switch (pendingKey) {
          case 'interval':
            interval = v;
            break;
          case 'company':
            company = v;
            break;
          case 'first':
            firstTm = v;
            break;
          case 'last':
            lastTm = v;
            break;
          case 'trip':
            tripCount = v;
            break;
        }
      }
      pending = null;
      pendingKey = null;
    }

    for (final part in parts) {
      final p = part.trim();
      String? key;
      String? value;
      if (p.startsWith('배차간격:')) {
        key = 'interval';
        value = p.substring(5).trim();
      } else if (p.startsWith('업체:')) {
        key = 'company';
        value = p.substring(3).trim();
      } else if (p.startsWith('첫차:')) {
        key = 'first';
        value = p.substring(3).trim();
      } else if (p.startsWith('막차:')) {
        key = 'last';
        value = p.substring(3).trim();
      } else if (p.startsWith('운행횟수:')) {
        key = 'trip';
        value = p.substring(5).trim();
      }

      if (key != null) {
        flush();
        pending = value;
        pendingKey = key;
      } else if (pending != null) {
        // 쉼표로 잘린 값의 연결 (구형 포맷 호환)
        pending = '$pending, $p';
      }
    }
    flush();

    return _RouteDescription(
      interval: interval,
      company: company,
      firstTm: firstTm,
      lastTm: lastTm,
      tripCount: tripCount,
    );
  }
}

class _RouteDescription {
  final String? interval;
  final String? company;
  final String? firstTm;
  final String? lastTm;
  final String? tripCount;

  const _RouteDescription({
    this.interval,
    this.company,
    this.firstTm,
    this.lastTm,
    this.tripCount,
  });
}

class _StationArrivalsSheet extends StatefulWidget {
  final BuildContext parentContext;
  final RouteStation station;
  final String? currentRouteNo;
  final List<RouteStation> routeStations;
  final ValueChanged<BusStop> onShowOnHome;

  /// 시트가 닫힌 뒤 스낵바의 "끄기"로 알람을 껐을 때 노선도 상태를 갱신한다.
  final VoidCallback? onAlightingCancelled;

  const _StationArrivalsSheet({
    required this.parentContext,
    required this.station,
    this.currentRouteNo,
    this.routeStations = const [],
    required this.onShowOnHome,
    this.onAlightingCancelled,
  });

  @override
  State<_StationArrivalsSheet> createState() => _StationArrivalsSheetState();
}

class _StationArrivalsSheetState extends State<_StationArrivalsSheet> {
  bool _isLoading = true;
  String? _errorMessage;
  List<BusArrival> _arrivals = [];
  late String _effectiveStationId;
  AlightingAlarmStatus _alightingStatus = AlightingAlarmStatus.inactive;
  bool _alightingBusy = false;

  bool get _isAlightingTarget =>
      _alightingStatus.active &&
      _alightingStatus.targetStationId == widget.station.stationId;

  @override
  void initState() {
    super.initState();
    _effectiveStationId = widget.station.stationId;
    _load();
    _loadAlightingStatus();
  }

  Future<void> _loadAlightingStatus() async {
    final status = await AlightingAlarmService.status();
    if (!mounted) return;
    setState(() => _alightingStatus = status);
  }

  Future<void> _load() async {
    try {
      var arrivals = await ApiService.getStationInfo(widget.station.stationId);
      if (arrivals.isEmpty) {
        final converted = await ApiService.getStationIdFromBsId(
          widget.station.stationId,
        );
        if (converted != null && converted.isNotEmpty) {
          _effectiveStationId = converted;
          arrivals = await ApiService.getStationInfo(converted);
        }
      }
      if (!mounted) return;
      setState(() {
        _arrivals = arrivals;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = '도착 정보를 불러오지 못했습니다.';
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final sorted = [..._arrivals]
      ..sort((a, b) {
        if (widget.currentRouteNo != null) {
          if (a.routeNo == widget.currentRouteNo) return -1;
          if (b.routeNo == widget.currentRouteNo) return 1;
        }
        return a.routeNo.compareTo(b.routeNo);
      });

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.station.stationName,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '도착 예정 버스',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            if (_isLoading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_errorMessage != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  _errorMessage!,
                  style: TextStyle(color: colorScheme.error),
                ),
              )
            else if (sorted.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  '도착 예정 버스가 없습니다.',
                  style: TextStyle(color: colorScheme.onSurfaceVariant),
                ),
              )
            else
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(context).size.height * 0.5,
                ),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: sorted.length,
                  separatorBuilder: (_, __) =>
                      Divider(height: 1, color: colorScheme.outlineVariant),
                  itemBuilder: (_, i) {
                    final a = sorted[i];
                    final isCurrent = a.routeNo == widget.currentRouteNo;
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      onTap: () {
                        Navigator.of(context).pop();
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (!widget.parentContext.mounted) return;
                          showUnifiedBusDetailModal(
                            widget.parentContext,
                            a,
                            _effectiveStationId,
                            widget.station.stationName,
                          );
                        });
                      },
                      title: Text(
                        '${a.routeNo}번',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: isCurrent
                              ? colorScheme.primary
                              : colorScheme.onSurface,
                        ),
                      ),
                      subtitle: a.directionText.isNotEmpty
                          ? Text(
                              a.directionText,
                              style: TextStyle(
                                color: colorScheme.onSurfaceVariant,
                                fontSize: 12,
                              ),
                            )
                          : null,
                      trailing: Text(
                        a.getFirstArrivalTimeText(),
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: isCurrent
                              ? colorScheme.primary
                              : colorScheme.onSurface,
                        ),
                      ),
                    );
                  },
                ),
              ),
            const SizedBox(height: 12),
            if (widget.currentRouteNo != null &&
                AlightingAlarmService.isSupported) ...[
              SizedBox(
                width: double.infinity,
                child: _isAlightingTarget
                    ? FilledButton.tonalIcon(
                        onPressed: _alightingBusy ? null : _stopAlightingAlarm,
                        icon: _alightingBusy
                            ? const _ButtonSpinner()
                            : const Icon(
                                Icons.notifications_off_rounded,
                                size: 18,
                              ),
                        label: const Text('하차 알람 끄기'),
                      )
                    : FilledButton.icon(
                        onPressed: _alightingBusy ? null : _startAlightingAlarm,
                        icon: _alightingBusy
                            ? const _ButtonSpinner()
                            : const Icon(
                                Icons.notifications_active_rounded,
                                size: 18,
                              ),
                        label: Text(
                          _alightingBusy ? '하차 알람 준비 중…' : '여기서 내릴 때 알려주기',
                        ),
                      ),
              ),
              if (_alightingStatus.active && !_isAlightingTarget)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    '켜져 있는 ${_alightingStatus.targetName ?? '하차'} 알람은 이 정류장으로 바뀌어요.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              const SizedBox(height: 8),
            ],
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _isLoading ? null : _openOnHome,
                icon: const Icon(Icons.home_rounded, size: 18),
                label: const Text('홈에서 이 정류장 보기'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _startAlightingAlarm() async {
    final options = await showAlightingAlarmDialog(
      context,
      stationName: widget.station.stationName,
      routeNo: widget.currentRouteNo,
    );
    if (options == null || !mounted) return;

    setState(() => _alightingBusy = true);
    final result = await AlightingAlarmService.start(
      target: widget.station,
      effectiveStationId: _effectiveStationId,
      routeStations: widget.routeStations,
      routeNo: widget.currentRouteNo,
      radiusMeters: options.radiusMeters,
      alarmSound: options.alarmSound,
    );
    if (!mounted) return;
    setState(() => _alightingBusy = false);

    if (isAlightingStarted(result)) {
      Navigator.of(context).pop();
    }
    if (!widget.parentContext.mounted) return;
    showAlightingStartResult(
      widget.parentContext,
      result: result,
      stationName: widget.station.stationName,
      radiusMeters: options.radiusMeters,
      onCancelled: widget.onAlightingCancelled,
    );
  }

  Future<void> _stopAlightingAlarm() async {
    setState(() => _alightingBusy = true);
    await AlightingAlarmService.stop();
    if (!mounted) return;
    setState(() {
      _alightingBusy = false;
      _alightingStatus = AlightingAlarmStatus.inactive;
    });
    if (!widget.parentContext.mounted) return;
    ScaffoldMessenger.maybeOf(widget.parentContext)
        ?.showSnackBar(const SnackBar(content: Text('하차 알람을 껐어요.')));
  }

  void _openOnHome() {
    final stop = BusStop(
      id: widget.station.stationId,
      name: widget.station.stationName,
      stationId: _effectiveStationId,
      latitude: widget.station.latitude,
      longitude: widget.station.longitude,
    );
    Navigator.of(context).pop();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!widget.parentContext.mounted) return;
      widget.onShowOnHome(stop);
    });
  }
}

class _ButtonSpinner extends StatelessWidget {
  const _ButtonSpinner();

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      width: 18,
      height: 18,
      child: CircularProgressIndicator(strokeWidth: 2),
    );
  }
}
