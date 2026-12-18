import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/bus_stop.dart';
import '../models/commute_trip.dart';
import '../screens/trip_planner_screen.dart';
import '../services/trip_search_service.dart';
import '../utils/commute_trip_store.dart';
import 'route_number_badge.dart';

/// 홈의 출근·퇴근 카드와 "출발 · 도착으로 버스 찾기" 버튼.
///
/// 저장한 길은 출발 정류장의 다음 버스(저장한 노선만)를 바로 보여 주고, 누르면
/// 출발·도착이 채워진 찾기 화면이 열려 승차·하차 알람을 한 번에 켤 수 있다.
/// 지금 시각에 맞는 칸(오전 출근, 오후 퇴근)을 앞에 두고 "지금" 표시를 단다.
class CommuteSection extends StatefulWidget {
  /// 찾기 화면에서 검색어 없이 보여 줄 정류장 (즐겨찾기·근처)
  final List<BusStop> suggestions;

  /// 새 길을 만들 때 출발로 미리 넣을 정류장 (가장 가까운 정류장)
  final BusStop? nearestStop;

  /// 값이 바뀌면 도착 정보를 다시 불러온다 (홈 새로고침과 맞춘다).
  final int refreshToken;

  const CommuteSection({
    super.key,
    this.suggestions = const [],
    this.nearestStop,
    this.refreshToken = 0,
  });

  @override
  State<CommuteSection> createState() => _CommuteSectionState();
}

class _CommuteSectionState extends State<CommuteSection> {
  Map<CommuteSlot, CommuteTrip> _trips = const {};
  final Map<CommuteSlot, List<CommuteArrival>> _arrivals = {};
  final Set<CommuteSlot> _loading = {};
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _load();
    // 홈 탭이 보일 때만 1분마다 다음 버스를 갱신한다 (IndexedStack이 숨기면 TickerMode가 꺼진다).
    _ticker = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted && TickerMode.valuesOf(context).enabled) _loadArrivals();
    });
  }

  @override
  void didUpdateWidget(CommuteSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshToken != widget.refreshToken) _load();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final trips = await CommuteTripStore.load();
    if (!mounted) return;
    setState(() {
      _trips = trips;
      _arrivals.removeWhere((slot, _) => !trips.containsKey(slot));
    });
    await _loadArrivals();
  }

  Future<void> _loadArrivals() async {
    await Future.wait([
      for (final trip in _trips.values) _loadArrivalsFor(trip),
    ]);
  }

  Future<void> _loadArrivalsFor(CommuteTrip trip) async {
    setState(() => _loading.add(trip.slot));
    final arrivals = await TripSearchService.upcomingArrivals(trip);
    if (!mounted) return;
    setState(() {
      _arrivals[trip.slot] = arrivals;
      _loading.remove(trip.slot);
    });
  }

  Future<void> _open({CommuteSlot? slot}) async {
    HapticFeedback.lightImpact();
    final trip = slot == null ? null : _trips[slot];
    final nearest = widget.nearestStop;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => TripPlannerScreen(
          slot: slot,
          initialOrigin:
              trip?.origin ??
              (nearest != null ? TripStop.fromBusStop(nearest) : null),
          initialDestination: trip?.destination,
          preferredRouteNo: trip?.preferredRouteNo,
          suggestions: widget.suggestions,
        ),
      ),
    );
    if (!mounted) return;
    if (saved == true || slot != null) _load();
  }

  Future<void> _showMenu(CommuteSlot slot) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: Text('${slot.label}길 바꾸기'),
              onTap: () => Navigator.pop(context, 'edit'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded),
              title: Text('${slot.label}길 지우기'),
              onTap: () => Navigator.pop(context, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'edit') {
      await _open(slot: slot);
      return;
    }
    final removed = _trips[slot];
    await CommuteTripStore.remove(slot);
    await _load();
    if (!mounted || removed == null) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text('${slot.label}길을 지웠어요.'),
        action: SnackBarAction(
          label: '되돌리기',
          onPressed: () async {
            await CommuteTripStore.save(removed);
            if (mounted) _load();
          },
        ),
        persist: false,
        duration: const Duration(seconds: 5),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final suggested = CommuteSlot.suggestedAt(DateTime.now());
    final slots = [
      suggested,
      ...CommuteSlot.values.where((slot) => slot != suggested),
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final slot in slots) ...[
                  if (slot != slots.first) const SizedBox(width: 10),
                  Expanded(
                    child: _CommuteCard(
                      slot: slot,
                      trip: _trips[slot],
                      arrivals: _arrivals[slot],
                      loading: _loading.contains(slot),
                      isNow: slot == suggested,
                      onTap: () => _open(slot: slot),
                      onMore: _trips[slot] == null
                          ? null
                          : () => _showMenu(slot),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          Material(
            color: colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => _open(),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                child: Row(
                  children: [
                    Icon(Icons.alt_route_rounded, color: colorScheme.primary),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        '출발 · 도착 정류장으로 버스 찾기',
                        style: Theme.of(context).textTheme.bodyLarge
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CommuteCard extends StatelessWidget {
  final CommuteSlot slot;
  final CommuteTrip? trip;
  final List<CommuteArrival>? arrivals;
  final bool loading;
  final bool isNow;
  final VoidCallback onTap;
  final VoidCallback? onMore;

  const _CommuteCard({
    required this.slot,
    required this.trip,
    required this.arrivals,
    required this.loading,
    required this.isNow,
    required this.onTap,
    required this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final trip = this.trip;
    final highlight = isNow && trip != null;

    final background = highlight
        ? colorScheme.primaryContainer
        : colorScheme.surfaceContainerLow;
    final foreground = highlight
        ? colorScheme.onPrimaryContainer
        : colorScheme.onSurface;
    final muted = highlight
        ? colorScheme.onPrimaryContainer.withAlpha(190)
        : colorScheme.onSurfaceVariant;

    final header = Row(
      children: [
        Icon(
          slot == CommuteSlot.work
              ? Icons.work_outline_rounded
              : Icons.home_outlined,
          size: 18,
          color: foreground,
        ),
        const SizedBox(width: 6),
        Text(
          slot.label,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w800,
            color: foreground,
          ),
        ),
        if (highlight) ...[
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(
              color: colorScheme.primary,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              '지금',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: colorScheme.onPrimary,
              ),
            ),
          ),
        ],
        const Spacer(),
        if (onMore != null)
          SizedBox(
            width: 32,
            height: 32,
            child: IconButton(
              tooltip: '${slot.label}길 메뉴',
              padding: EdgeInsets.zero,
              iconSize: 18,
              onPressed: onMore,
              icon: Icon(Icons.more_horiz_rounded, color: muted),
            ),
          ),
      ],
    );

    final Widget body;
    if (trip == null) {
      body = Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(
          children: [
            Icon(
              Icons.add_circle_outline_rounded,
              size: 18,
              color: colorScheme.primary,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                '${slot.label}길 등록',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 6),
          Text(
            trip.origin.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: foreground,
            ),
          ),
          Text(
            '→ ${trip.destination.name}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
          const SizedBox(height: 8),
          _NextBuses(
            trip: trip,
            arrivals: arrivals,
            loading: loading,
            textColor: foreground,
            mutedColor: muted,
          ),
        ],
      );
    }

    final summary = trip == null
        ? '${slot.label}길 등록'
        : '${slot.label}길, ${trip.origin.name}에서 ${trip.destination.name}';
    return Semantics(
      button: true,
      label: summary,
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          onLongPress: onMore,
          child: Container(
            constraints: const BoxConstraints(minHeight: 116),
            padding: const EdgeInsets.fromLTRB(14, 8, 6, 12),
            decoration: trip == null
                ? BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: colorScheme.outlineVariant),
                  )
                : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(height: 32, child: header),
                body,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 저장한 노선 중 곧 오는 버스 두 대 (자주 타는 버스가 있으면 먼저)
class _NextBuses extends StatelessWidget {
  final CommuteTrip trip;
  final List<CommuteArrival>? arrivals;
  final bool loading;
  final Color textColor;
  final Color mutedColor;

  const _NextBuses({
    required this.trip,
    required this.arrivals,
    required this.loading,
    required this.textColor,
    required this.mutedColor,
  });

  @override
  Widget build(BuildContext context) {
    final arrivals = this.arrivals;
    final style = Theme.of(context).textTheme.bodySmall;
    if (arrivals == null) {
      return Text(
        loading ? '도착 정보 확인 중…' : '',
        style: style?.copyWith(color: mutedColor),
      );
    }

    final upcoming = <({String routeNo, int minutes, TripStop stop})>[];
    for (final item in arrivals) {
      final arrival = item.arrival;
      final bus = arrival.firstBus;
      if (bus == null || bus.isOutOfService) continue;
      final minutes = bus.getRemainingMinutes();
      if (minutes < 0) continue;
      upcoming.add((
        routeNo: arrival.routeNo.trim(),
        minutes: minutes,
        stop: item.stop,
      ));
    }
    final preferred = trip.preferredRouteNo;
    upcoming.sort((a, b) {
      if (preferred != null &&
          (a.routeNo == preferred) != (b.routeNo == preferred)) {
        return a.routeNo == preferred ? -1 : 1;
      }
      return a.minutes.compareTo(b.minutes);
    });

    if (upcoming.isEmpty) {
      return Text('지금 오는 버스 없음', style: style?.copyWith(color: mutedColor));
    }
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        for (final bus in upcoming.take(2))
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  RouteNumberBadge(routeNo: bus.routeNo, compact: true),
                  const SizedBox(width: 4),
                  Text(
                    bus.minutes == 0 ? '곧 도착' : '${bus.minutes}분',
                    style: style?.copyWith(
                      color: textColor,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              if (!bus.stop.sameAs(trip.origin))
                Text(
                  '${bus.stop.name}에서 승차',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: style?.copyWith(color: mutedColor),
                ),
            ],
          ),
      ],
    );
  }
}
