import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import '../models/bus_arrival.dart';
import '../models/bus_route.dart';
import '../models/bus_stop.dart';
import '../models/route_station.dart';
import '../services/alighting_alarm_service.dart';
import '../services/api_service.dart';
import '../utils/alighting_alarm_plan.dart';
import '../widgets/home_search_bar.dart';
import '../widgets/unified_bus_detail_widget.dart';
import '../utils/route_branding.dart';
import 'map_screen.dart';

class RouteMapScreen extends StatefulWidget {
  final BusRoute? initialRoute;
  final bool showHeader;

  /// 홈 탭에 임베드된 경우 정류장을 홈에서 보여주기 위한 콜백.
  /// null이면 (검색에서 push된 경우) BusStop을 결과로 pop한다.
  final ValueChanged<BusStop>? onShowStationOnHome;

  const RouteMapScreen({
    super.key,
    this.initialRoute,
    this.showHeader = true,
    this.onShowStationOnHome,
  });

  @override
  State<RouteMapScreen> createState() => _RouteMapScreenState();
}

class _RouteMapScreenState extends State<RouteMapScreen> {
  bool _isLoading = false;
  String? _errorMessage;
  BusRoute? _selectedRoute;
  List<RouteStation> _routeStations = [];

  /// 켜져 있는 하차 알람 (노선 목록 표시와 상단 배너용)
  AlightingAlarmStatus _alightingStatus = AlightingAlarmStatus.inactive;

  @override
  void initState() {
    super.initState();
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
    });

    // 정류장 목록과 상세 정보를 병렬 요청하되, 먼저 도착하는 쪽부터 UI 반영
    final stationsFuture = ApiService.getRouteStations(route.id).then((data) {
      if (!mounted) return;
      final stations = data.map((s) => RouteStation.fromJson(s)).toList()
        ..sort((a, b) => a.sequenceNo.compareTo(b.sequenceNo));
      setState(() {
        _routeStations = stations;
      });
    }).catchError((e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = '정류장 목록을 불러오지 못했습니다: $e';
      });
    });

    final detailsFuture =
        ApiService.getBusRouteDetails(route.id).then((detailed) {
      if (!mounted || detailed == null) return;
      setState(() {
        _selectedRoute = _mergeRoute(route, detailed);
      });
    }).catchError((_) {/* 상세 정보는 실패해도 초기 route 유지 */});

    await Future.wait([stationsFuture, detailsFuture]);
    if (!mounted) return;
    setState(() {
      _isLoading = false;
    });
  }

  BusRoute _mergeRoute(BusRoute base, BusRoute detailed) {
    return base.copyWith(
      routeNo: detailed.routeNo.isNotEmpty ? detailed.routeNo : base.routeNo,
      routeTp: detailed.routeTp.isNotEmpty ? detailed.routeTp : base.routeTp,
      startPoint: detailed.startPoint.isNotEmpty
          ? detailed.startPoint
          : base.startPoint,
      endPoint:
          detailed.endPoint.isNotEmpty ? detailed.endPoint : base.endPoint,
      routeDescription: (detailed.routeDescription?.isNotEmpty ?? false)
          ? detailed.routeDescription
          : base.routeDescription,
    );
  }

  Future<void> _refreshAlightingStatus() async {
    final status = await AlightingAlarmService.status();
    if (!mounted) return;
    setState(() {
      _alightingStatus = status;
    });
  }

  Future<void> _stopAlightingFromBanner() async {
    await AlightingAlarmService.stop();
    if (!mounted) return;
    setState(() => _alightingStatus = AlightingAlarmStatus.inactive);
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(content: Text('하차 알람을 껐어요.')),
    );
  }

  Widget _buildAlightingBanner(ThemeData theme, ColorScheme colorScheme) {
    final status = _alightingStatus;
    final routeLabel = (status.routeNo?.isNotEmpty ?? false)
        ? '${status.routeNo}번 · '
        : '';
    return Semantics(
      container: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        decoration: BoxDecoration(
          color: colorScheme.tertiaryContainer,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Icon(Icons.notifications_active_rounded,
                color: colorScheme.onTertiaryContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${status.targetName ?? '하차 정류장'}에서 알려드려요',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: colorScheme.onTertiaryContainer,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    '$routeLabel하차 알람 켜짐',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onTertiaryContainer,
                    ),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: _stopAlightingFromBanner,
              style: TextButton.styleFrom(
                foregroundColor: colorScheme.onTertiaryContainer,
                minimumSize: const Size(48, 48),
              ),
              child: const Text('끄기'),
            ),
          ],
        ),
      ),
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
    _refreshAlightingStatus();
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
                        leadingIcon: Icons.directions_bus_rounded,
                        title: _selectedRoute != null
                            ? '${_selectedRoute!.routeNo}번 버스'
                            : '버스 노선',
                      ),
                    ),
                    if (_selectedRoute != null &&
                        _routeStations.isNotEmpty) ...[
                      const SizedBox(width: 10),
                      HeaderCircleButton(
                        icon: Icons.map_rounded,
                        semanticLabel: '지도',
                        semanticHint: '지도에서 보기',
                        onPressed: () async {
                          final result = await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => MapScreen(
                                routeId: _selectedRoute!.id,
                                routeStations: _routeStations,
                              ),
                            ),
                          );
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
                  : const _EmptyState(
                      icon: Icons.route,
                      title: '버스 노선 검색',
                      subtitle: '상단 검색창에서 버스 번호를 입력하세요',
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRouteDetails() {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final route = _selectedRoute!;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildRouteHeaderCard(route, theme, colorScheme),
          const SizedBox(height: 16),
          if (_alightingStatus.active) ...[
            _buildAlightingBanner(theme, colorScheme),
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
                        '정류장 목록 (${_routeStations.length}개)',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (_routeStations.isNotEmpty)
                    ..._routeStations.asMap().entries.map((entry) {
                      final index = entry.key;
                      final station = entry.value;
                      return InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: () => _showStationArrivals(station),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              vertical: 6, horizontal: 4),
                          child: Row(
                            children: [
                              Container(
                                width: 24,
                                height: 24,
                                decoration: BoxDecoration(
                                  color: station.stationType ==
                                          StationType.start
                                      ? colorScheme.primary
                                      : station.stationType == StationType.end
                                          ? colorScheme.error
                                          : colorScheme.secondary,
                                  shape: BoxShape.circle,
                                ),
                                child: Center(
                                  child: Text(
                                    '${index + 1}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  station.stationName,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: colorScheme.onSurface,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                              if (_alightingStatus.active &&
                                  station.stationId ==
                                      _alightingStatus.targetStationId)
                                Padding(
                                  padding: const EdgeInsets.only(right: 4),
                                  child: Semantics(
                                    label: '하차 알람 켜짐',
                                    child: _stationTag(
                                      '내릴 곳',
                                      colorScheme.tertiaryContainer,
                                      colorScheme.onTertiaryContainer,
                                    ),
                                  ),
                                ),
                              if (station.stationType == StationType.start)
                                _stationTag('기점', colorScheme.primaryContainer,
                                    colorScheme.onPrimaryContainer)
                              else if (station.stationType == StationType.end)
                                _stationTag('종점', colorScheme.errorContainer,
                                    colorScheme.onErrorContainer),
                              const SizedBox(width: 4),
                              Icon(
                                Icons.chevron_right,
                                size: 18,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ],
                          ),
                        ),
                      );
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
      BusRoute route, ThemeData theme, ColorScheme colorScheme) {
    final brandLabel = resolveRouteBrandingForRoute(route)?.label ?? route.getRouteTypeName();
    final typeName = '대구 $brandLabel' '버스';
    final hasStart =
        route.startPoint.trim().isNotEmpty && route.startPoint != '출발지 정보 없음';
    final hasEnd =
        route.endPoint.trim().isNotEmpty && route.endPoint != '도착지 정보 없음';
    final corridor =
        (hasStart && hasEnd) ? '${route.startPoint} ↔ ${route.endPoint}' : null;

    final desc = _parseDescription(route.routeDescription);
    final firstLast = (desc.firstTm != null && desc.lastTm != null)
        ? '${desc.firstTm} ~ ${desc.lastTm}'
        : null;
    final intervalLabel =
        desc.interval != null ? '배차간격 ${desc.interval}' : null;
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
    List<String> parts =
        raw.contains(' | ') ? raw.split(' | ') : raw.split(', ');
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

  Widget _stationTag(String label, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: fg,
          fontSize: 10,
          fontWeight: FontWeight.bold,
        ),
      ),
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

class _EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const _EmptyState({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 64, color: colorScheme.onSurfaceVariant),
          const SizedBox(height: 16),
          Text(
            title,
            style: theme.textTheme.titleMedium?.copyWith(
              color: colorScheme.onSurface,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            subtitle,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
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
        final converted =
            await ApiService.getStationIdFromBsId(widget.station.stationId);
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
    final sorted = [..._arrivals]..sort((a, b) {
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
                  separatorBuilder: (_, __) => Divider(
                    height: 1,
                    color: colorScheme.outlineVariant,
                  ),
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
                      subtitle: a.direction.isNotEmpty
                          ? Text(a.direction,
                              style: TextStyle(
                                color: colorScheme.onSurfaceVariant,
                                fontSize: 12,
                              ))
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
                            : const Icon(Icons.notifications_off_rounded,
                                size: 18),
                        label: const Text('하차 알람 끄기'),
                      )
                    : FilledButton.icon(
                        onPressed:
                            _alightingBusy ? null : _startAlightingAlarm,
                        icon: _alightingBusy
                            ? const _ButtonSpinner()
                            : const Icon(Icons.notifications_active_rounded,
                                size: 18),
                        label: Text(_alightingBusy
                            ? '하차 알람 준비 중…'
                            : '여기서 내릴 때 알려주기'),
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
    final options = await showDialog<_AlightingAlarmOptions>(
      context: context,
      builder: (_) => _AlightingAlarmDialog(
        stationName: widget.station.stationName,
        routeNo: widget.currentRouteNo,
      ),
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

    final name = widget.station.stationName;
    final message = switch (result) {
      AlightingAlarmStartResult.started =>
        '$name ${options.radiusMeters}m 앞에서 알려드릴게요.',
      AlightingAlarmStartResult.startedWithoutNotification =>
        '알림 권한이 없어 진동과 음성으로만 알려드려요.',
      AlightingAlarmStartResult.locationDenied =>
        '위치 권한을 허용해야 하차 알람을 쓸 수 있어요.',
      AlightingAlarmStartResult.locationPermanentlyDenied =>
        '설정에서 위치 권한을 허용해 주세요.',
      AlightingAlarmStartResult.locationServiceOff => '휴대폰 위치(GPS)를 켜 주세요.',
      AlightingAlarmStartResult.noCoordinates =>
        '이 정류장의 위치 정보가 없어 하차 알람을 켤 수 없어요.',
      AlightingAlarmStartResult.unsupported => '하차 알람은 Android에서만 지원해요.',
      AlightingAlarmStartResult.failed =>
        '하차 알람을 시작하지 못했어요. 잠시 후 다시 시도해 주세요.',
    };
    final started = result == AlightingAlarmStartResult.started ||
        result == AlightingAlarmStartResult.startedWithoutNotification;
    final SnackBarAction? action;
    if (result == AlightingAlarmStartResult.locationPermanentlyDenied) {
      action = SnackBarAction(label: '설정', onPressed: () => openAppSettings());
    } else if (result == AlightingAlarmStartResult.locationServiceOff) {
      action = SnackBarAction(
        label: '위치 설정',
        onPressed: () => Geolocator.openLocationSettings(),
      );
    } else if (started) {
      final onCancel = widget.onAlightingCancelled;
      action = SnackBarAction(
        label: '끄기',
        onPressed: () async {
          await AlightingAlarmService.stop();
          onCancel?.call();
        },
      );
    } else {
      action = null;
    }
    if (started) {
      Navigator.of(context).pop();
    }
    if (!widget.parentContext.mounted) return;
    ScaffoldMessenger.maybeOf(widget.parentContext)?.showSnackBar(
      SnackBar(content: Text(message), action: action),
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
    ScaffoldMessenger.maybeOf(widget.parentContext)?.showSnackBar(
      const SnackBar(content: Text('하차 알람을 껐어요.')),
    );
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

class _AlightingAlarmOptions {
  final int radiusMeters;
  final bool alarmSound;

  const _AlightingAlarmOptions({
    required this.radiusMeters,
    required this.alarmSound,
  });
}

/// 하차 알람 설정 다이얼로그: 알림 거리와 알람음 여부
class _AlightingAlarmDialog extends StatefulWidget {
  final String stationName;
  final String? routeNo;

  const _AlightingAlarmDialog({required this.stationName, this.routeNo});

  @override
  State<_AlightingAlarmDialog> createState() => _AlightingAlarmDialogState();
}

class _AlightingAlarmDialogState extends State<_AlightingAlarmDialog> {
  int _radius = AlightingAlarmPlan.defaultRadiusMeters;
  bool _alarmSound = false;

  static String _radiusHint(int radius) {
    if (radius <= 200) return '도착 직전에 알려요. 정류장 간격이 짧은 곳에 맞아요.';
    if (radius >= 500) return '일찍 알려요. 내릴 준비 시간이 넉넉해요.';
    return '추천 거리예요. 대부분의 구간에 맞아요.';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final routeLabel =
        (widget.routeNo?.isNotEmpty ?? false) ? '${widget.routeNo}번 · ' : '';

    return AlertDialog(
      icon: const Icon(Icons.notifications_active_rounded),
      title: const Text('하차 알람'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.stationName,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$routeLabel버스에 탄 뒤 켜 주세요',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Text('얼마나 앞에서 알릴까요?', style: theme.textTheme.labelLarge),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<int>(
                segments: [
                  for (final r in AlightingAlarmPlan.radiusOptions)
                    ButtonSegment(value: r, label: Text('${r}m')),
                ],
                selected: {_radius},
                showSelectedIcon: false,
                onSelectionChanged: (v) => setState(() => _radius = v.first),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _radiusHint(_radius),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('알람음도 울리기'),
              subtitle: const Text('졸고 있어도 깰 수 있게 소리를 내요'),
              value: _alarmSound,
              onChanged: (v) => setState(() => _alarmSound = v),
            ),
            const SizedBox(height: 4),
            Text(
              '진동은 항상 울려요. 음성 안내는 설정의 음성 출력 방식을 따라요.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(
            _AlightingAlarmOptions(
              radiusMeters: _radius,
              alarmSound: _alarmSound,
            ),
          ),
          child: const Text('알람 켜기'),
        ),
      ],
    );
  }
}
