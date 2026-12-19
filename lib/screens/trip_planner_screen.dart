import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/auto_alarm.dart';
import '../models/bus_stop.dart';
import '../models/commute_trip.dart';
import '../models/favorite_bus.dart';
import '../services/alarm/alarm_repository.dart';
import '../services/alarm_service.dart';
import '../services/alighting_alarm_service.dart';
import '../services/api_service.dart';
import '../services/trip_search_service.dart';
import '../utils/alighting_alarm_plan.dart';
import '../utils/boarding_alarm_actions.dart';
import '../utils/commute_trip_store.dart';
import '../widgets/alighting_alarm_dialog.dart';
import '../widgets/route_number_badge.dart';
import 'auto_alarm_edit_screen.dart';

enum _Endpoint { origin, destination }

/// 출발·도착 정류장을 골라 그 사이를 다니는 버스를 바로 찾는 화면.
///
/// 정류장 이름을 치면 로컬 DB에서 즉시 찾고, 두 곳이 정해지면 함께 지나는 버스와
/// 다음 도착 시간, 정거장 수를 보여 준다. 버스마다 승차·하차 알람을 바로 켤 수 있고
/// 출근·퇴근 즐겨찾기로 저장할 수 있다. 저장하면 true로 닫힌다.
class TripPlannerScreen extends StatefulWidget {
  final TripStop? initialOrigin;
  final TripStop? initialDestination;

  /// 출근·퇴근 카드에서 열었을 때의 칸. 저장 버튼이 그 칸 하나가 된다.
  final CommuteSlot? slot;
  final String? preferredRouteNo;

  /// 검색어가 없을 때 보여 줄 정류장 (즐겨찾기·근처)
  final List<BusStop> suggestions;

  const TripPlannerScreen({
    super.key,
    this.initialOrigin,
    this.initialDestination,
    this.slot,
    this.preferredRouteNo,
    this.suggestions = const [],
  });

  @override
  State<TripPlannerScreen> createState() => _TripPlannerScreenState();
}

class _TripPlannerScreenState extends State<TripPlannerScreen> {
  TripStop? _origin;
  TripStop? _destination;
  String? _preferredRouteNo;

  _Endpoint? _editing;
  final TextEditingController _query = TextEditingController();
  Timer? _searchDebounce;
  List<BusStop> _stopResults = const [];
  bool _searchingStops = false;
  int _stopSearchSeq = 0;

  TripSearchResult? _result;
  bool _searchingBuses = false;
  int _busSearchSeq = 0;
  AlightingAlarmStatus _alighting = AlightingAlarmStatus.inactive;
  final Set<String> _busyRouteIds = {};
  bool _editingSchedule = false;

  @override
  void initState() {
    super.initState();
    _origin = widget.initialOrigin;
    _destination = widget.initialDestination;
    _preferredRouteNo = widget.preferredRouteNo;
    if (_origin == null) {
      _editing = _Endpoint.origin;
    } else if (_destination == null) {
      _editing = _Endpoint.destination;
    } else {
      _findBuses();
    }
    _refreshAlighting();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------- 정류장 고르기

  void _startEditing(_Endpoint endpoint) {
    setState(() {
      _editing = endpoint;
      _query.clear();
      _stopResults = const [];
    });
  }

  void _onQueryChanged(String text) {
    _searchDebounce?.cancel();
    final query = text.trim();
    if (query.isEmpty) {
      setState(() {
        _stopResults = const [];
        _searchingStops = false;
      });
      return;
    }
    setState(() => _searchingStops = true);
    _searchDebounce = Timer(const Duration(milliseconds: 180), () async {
      final seq = ++_stopSearchSeq;
      final stops = await ApiService.searchStationsLocal(query);
      if (!mounted || seq != _stopSearchSeq) return;
      setState(() {
        _stopResults = stops;
        _searchingStops = false;
      });
    });
  }

  void _pickStop(BusStop stop) {
    HapticFeedback.selectionClick();
    final picked = TripStop.fromBusStop(stop);
    setState(() {
      if (_editing == _Endpoint.destination) {
        _destination = picked;
      } else {
        _origin = picked;
      }
      _query.clear();
      _stopResults = const [];
      // 비어 있는 다른 칸이 있으면 이어서 고르게 한다.
      if (_origin == null) {
        _editing = _Endpoint.origin;
      } else if (_destination == null) {
        _editing = _Endpoint.destination;
      } else {
        _editing = null;
      }
    });
    if (_editing == null) _findBuses();
  }

  void _swap() {
    HapticFeedback.selectionClick();
    setState(() {
      final origin = _origin;
      _origin = _destination;
      _destination = origin;
      _editing = null;
    });
    if (_origin != null && _destination != null) {
      _findBuses();
    } else {
      setState(() {
        _editing = _origin == null ? _Endpoint.origin : _Endpoint.destination;
      });
    }
  }

  // ---------------------------------------------------------------- 버스 찾기

  Future<void> _findBuses() async {
    final origin = _origin;
    final destination = _destination;
    if (origin == null || destination == null) return;
    if (origin.sameAs(destination)) {
      setState(() {
        _result = const TripSearchResult(options: []);
        _searchingBuses = false;
      });
      return;
    }
    final seq = ++_busSearchSeq;
    setState(() => _searchingBuses = true);
    final result = await TripSearchService.search(origin, destination);
    if (!mounted || seq != _busSearchSeq) return;
    final options = List.of(result.options);
    TripSearchService.sortOptions(options, preferredRouteNo: _preferredRouteNo);
    setState(() {
      _result = TripSearchResult(
        options: options,
        oppositeRouteNos: result.oppositeRouteNos,
        noCommonRoute: result.noCommonRoute,
      );
      _searchingBuses = false;
    });
  }

  Future<void> _refreshAlighting() async {
    final status = await AlightingAlarmService.status();
    if (mounted) setState(() => _alighting = status);
  }

  // ---------------------------------------------------------------- 알람

  Future<void> _toggleBoarding(TripRouteOption option, bool hasAlarm) async {
    final stop = option.boardingStop;
    await BoardingAlarmActions.toggle(
      context,
      alarmService: Provider.of<AlarmService>(context, listen: false),
      busNo: option.routeNo,
      stationName: stop.name,
      routeId: option.routeId,
      stationId: stop.stationId,
      bus: option.arrival?.firstBus,
      hasAlarm: hasAlarm,
    );
  }

  void _feedback(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openRecurringAlarm(TripRouteOption option) async {
    final slot = widget.slot;
    if (slot == null || _editingSchedule) return;
    setState(() => _editingSchedule = true);
    final alarmService = context.read<AlarmService>();
    final repository = AlarmRepository();
    try {
      final stop = option.boardingStop;
      final validStationId = RegExp(r'^7\d{9}$');
      final stationId = validStationId.hasMatch(stop.stationId)
          ? stop.stationId
          : await ApiService.getStationIdFromBsId(stop.id);
      if (!mounted) return;
      if (stationId == null || !validStationId.hasMatch(stationId)) {
        _feedback('승차 정류장 정보를 확인하지 못했어요. 잠시 후 다시 시도해 주세요.');
        return;
      }
      final matches = (await repository.loadAutoAlarms())
          .where(
            (alarm) =>
                alarm.routeId == option.routeId &&
                (alarm.stationId == stationId ||
                    stop.ids.contains(alarm.stationId)) &&
                alarm.isCommuteAlarm == (slot == CommuteSlot.work),
          )
          .toList();
      if (!mounted) return;
      AutoAlarm? existing;
      if (matches.length == 1) {
        existing = matches.single;
      } else if (matches.length > 1) {
        existing = await showDialog<AutoAlarm>(
          context: context,
          builder: (context) => SimpleDialog(
            title: const Text('편집할 반복 알람'),
            children: [
              for (final alarm in matches)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(context, alarm),
                  child: Text(
                    '${TimeOfDay(hour: alarm.hour, minute: alarm.minute).format(context)}'
                    ' · ${alarm.isActive ? '켜짐' : '꺼짐'}',
                  ),
                ),
            ],
          ),
        );
        if (!mounted || existing == null) return;
      }

      final result = await Navigator.of(context).push<AutoAlarm>(
        MaterialPageRoute(
          builder: (_) => AutoAlarmEditScreen(
            autoAlarm: existing,
            selectedFavoriteBus: FavoriteBus(
              stationId: stationId,
              stationName: stop.name,
              routeId: option.routeId,
              routeNo: option.routeNo,
            ),
            lockRoute: true,
            initialExcludeHolidays: true,
            initialIsCommuteAlarm: slot == CommuteSlot.work,
          ),
        ),
      );
      if (result == null) return;
      if (!await repository.upsertAutoAlarm(result)) {
        _feedback('반복 알람을 저장하지 못했어요. 다시 시도해 주세요.');
        return;
      }
      await alarmService.updateAutoAlarms(await repository.loadAutoAlarms());
      _feedback('${stop.name} · ${option.routeNo}번 반복 알람을 저장했어요.');
    } catch (_) {
      _feedback('반복 알람을 저장하지 못했어요. 다시 시도해 주세요.');
    } finally {
      if (mounted) setState(() => _editingSchedule = false);
    }
  }

  String? get _alightingPreferencesKey {
    final slot = widget.slot;
    return slot == null ? null : 'commute_alighting_${slot.name}';
  }

  Future<AlightingAlarmOptions?> _readAlightingOptions() async {
    final key = _alightingPreferencesKey;
    if (key == null) return null;
    final prefs = await SharedPreferences.getInstance();
    final radius = prefs.getInt('${key}_radius');
    if (radius == null || !AlightingAlarmPlan.radiusOptions.contains(radius)) {
      return null;
    }
    return AlightingAlarmOptions(
      radiusMeters: radius,
      alarmSound: prefs.getBool('${key}_sound') ?? false,
    );
  }

  Future<void> _rememberAlightingOptions(AlightingAlarmOptions options) async {
    final key = _alightingPreferencesKey;
    if (key == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('${key}_sound', options.alarmSound);
    await prefs.setInt('${key}_radius', options.radiusMeters);
  }

  bool _isAlightingFor(TripRouteOption option) =>
      _alighting.active &&
      _alighting.targetStationId == option.leg.destination.stationId &&
      (_alighting.routeNo == null ||
          _alighting.routeNo!.isEmpty ||
          _alighting.routeNo == option.routeNo);

  Future<void> _toggleAlighting(
    TripRouteOption option, {
    bool configure = false,
  }) async {
    if (_busyRouteIds.isNotEmpty) return;
    setState(() => _busyRouteIds.add(option.routeId));
    try {
      await _refreshAlighting();
      if (!mounted) return;
      if (configure) {
        final initial = await _readAlightingOptions();
        if (!mounted) return;
        final chosen = await showAlightingAlarmDialog(
          context,
          stationName: option.leg.destination.stationName,
          routeNo: option.routeNo,
          initialOptions: initial,
          confirmLabel: '저장',
        );
        if (chosen != null) {
          await _rememberAlightingOptions(chosen);
          _feedback('다음 탑승부터 새 하차 설정을 사용할게요.');
        }
        return;
      }
      if (_isAlightingFor(option)) {
        await AlightingAlarmService.stop();
        await _refreshAlighting();
        _feedback(
          _alighting.active ? '하차 알람을 끄지 못했어요. 다시 시도해 주세요.' : '하차 알람을 껐어요.',
        );
        return;
      }

      final destination = option.leg.destination;
      if (_alighting.active) {
        final replace = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('하차 알람 바꾸기'),
            content: Text('현재 하차 알람을 ${destination.stationName} 알람으로 바꿀까요?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('유지'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('바꾸기'),
              ),
            ],
          ),
        );
        if (!mounted || replace != true) return;
      }
      var options = await _readAlightingOptions();
      if (!mounted) return;
      options ??= await showAlightingAlarmDialog(
        context,
        stationName: destination.stationName,
        routeNo: option.routeNo,
      );
      if (options == null || !mounted) return;
      final result = await AlightingAlarmService.start(
        target: destination,
        routeStations: option.leg.stations,
        routeNo: option.routeNo,
        radiusMeters: options.radiusMeters,
        alarmSound: options.alarmSound,
      );
      if (isAlightingStarted(result)) await _rememberAlightingOptions(options);
      await _refreshAlighting();
      if (!mounted) return;
      showAlightingStartResult(
        context,
        result: result,
        stationName: destination.stationName,
        radiusMeters: options.radiusMeters,
        onCancelled: _refreshAlighting,
      );
    } catch (_) {
      _feedback('하차 알람을 처리하지 못했어요. 잠시 후 다시 시도해 주세요.');
    } finally {
      if (mounted) setState(() => _busyRouteIds.remove(option.routeId));
    }
  }

  // ---------------------------------------------------------------- 저장

  Future<void> _save(CommuteSlot slot) async {
    final origin = _origin;
    final destination = _destination;
    if (origin == null || destination == null) return;
    final previous = (await CommuteTripStore.load())[slot];
    final trip = CommuteTrip(
      slot: slot,
      origin: origin,
      destination: destination,
      routeNos: _result?.routeNos ?? const [],
      preferredRouteNo: _preferredRouteNo,
      boardingStops: _result?.boardingStops ?? const [],
      boardingRoutes: [
        for (final option in _result?.options ?? const <TripRouteOption>[])
          CommuteBoardingRoute(
            routeId: option.routeId,
            stop: option.boardingStop,
          ),
      ],
    );
    await CommuteTripStore.save(trip);
    if (!mounted) return;
    HapticFeedback.lightImpact();
    final messenger = ScaffoldMessenger.maybeOf(context);
    Navigator.of(context).pop(true);
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          previous == null ? '${slot.label}길로 저장했어요.' : '${slot.label}길을 바꿨어요.',
        ),
        action: previous == null
            ? null
            : SnackBarAction(
                label: '되돌리기',
                onPressed: () => CommuteTripStore.save(previous),
              ),
        persist: false,
        duration: const Duration(seconds: 5),
      ),
    );
  }

  // ---------------------------------------------------------------- 화면

  @override
  Widget build(BuildContext context) {
    final slot = widget.slot;
    final canSave = _origin != null && _destination != null && _editing == null;
    return Scaffold(
      appBar: AppBar(
        title: Text(slot != null ? '${slot.label}길 설정' : '출발 · 도착으로 찾기'),
      ),
      body: Column(
        children: [
          _EndpointsCard(
            origin: _origin,
            destination: _destination,
            editing: _editing,
            query: _query,
            onQueryChanged: _onQueryChanged,
            onEdit: _startEditing,
            onSwap: _swap,
            onCancelEdit: _origin != null && _destination != null
                ? () => setState(() => _editing = null)
                : null,
          ),
          Expanded(
            child: _editing != null ? _buildStopPicker() : _buildResults(),
          ),
        ],
      ),
      bottomNavigationBar: canSave ? _buildSaveBar(slot) : null,
    );
  }

  Widget _buildStopPicker() {
    final theme = Theme.of(context);
    final hasQuery = _query.text.trim().isNotEmpty;
    final List<BusStop> stops;
    if (hasQuery) {
      stops = _stopResults;
    } else {
      final seen = <String>{};
      stops = [
        for (final stop in widget.suggestions)
          if (seen.add(stop.id)) stop,
      ];
    }

    if (hasQuery && _searchingStops && stops.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (stops.isEmpty) {
      return _Message(
        icon: Icons.search_rounded,
        text: hasQuery ? '"${_query.text.trim()}" 정류장이 없어요.' : '정류장 이름을 입력하세요.',
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: stops.length + (hasQuery ? 0 : 1),
      separatorBuilder: (_, __) => const Divider(height: 1, indent: 56),
      itemBuilder: (context, index) {
        if (!hasQuery && index == 0) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              '즐겨찾기 · 근처 정류장',
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          );
        }
        final stop = stops[hasQuery ? index : index - 1];
        return ListTile(
          leading: Icon(
            stop.isFavorite ? Icons.bookmark_rounded : Icons.signpost_outlined,
            color: stop.isFavorite
                ? Colors.amber
                : theme.colorScheme.onSurfaceVariant,
          ),
          title: Text(stop.name),
          subtitle: Text(
            [
              if (stop.distance != null) '${stop.distance!.round()}m',
              stop.id,
            ].join(' · '),
          ),
          onTap: () => _pickStop(stop),
        );
      },
    );
  }

  Widget _buildResults() {
    final result = _result;
    if (_searchingBuses) {
      return const _Message(
        icon: Icons.directions_bus_rounded,
        text: '두 정류장 사이 버스를 찾고 있어요…',
        busy: true,
      );
    }
    if (result == null) return const SizedBox.shrink();

    final Widget body;
    if (_origin != null &&
        _destination != null &&
        _origin!.sameAs(_destination!)) {
      body = const _Message(
        icon: Icons.sync_alt_rounded,
        text: '출발과 도착이 같은 정류장이에요.',
      );
    } else if (result.options.isEmpty) {
      body = _Message(
        icon: Icons.alt_route_rounded,
        text: result.oppositeDirectionCount > 0
            ? '${result.oppositeRouteNos.take(3).join(', ')}번은 두 곳을 지나지만\n이 방향으로는 가지 않아요. 갈아타야 하는 구간일 수 있어요.'
            : result.noCommonRoute
            ? '두 정류장 근처를 함께 지나는 버스가 없어요.\n갈아타야 하는 구간일 수 있어요.'
            : '버스 정보를 불러오지 못했어요.\n아래로 당겨 다시 시도해 주세요.',
      );
    } else {
      final alarmService = Provider.of<AlarmService>(context);
      body = ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        itemCount: result.options.length,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          final option = result.options[index];
          final hasBoarding = alarmService.hasAlarm(
            option.routeNo,
            option.boardingStop.name,
            option.routeId,
          );
          return _RouteOptionCard(
            option: option,
            preferred: option.routeNo == _preferredRouteNo,
            boardingOn: hasBoarding,
            alightingOn: _isAlightingFor(option),
            alightingBusy: _busyRouteIds.contains(option.routeId),
            onTogglePreferred: () => setState(() {
              _preferredRouteNo = _preferredRouteNo == option.routeNo
                  ? null
                  : option.routeNo;
            }),
            onBoarding: () => _toggleBoarding(option, hasBoarding),
            onAlighting: () => _toggleAlighting(option),
            onRecurring: widget.slot == null || _editingSchedule
                ? null
                : () => _openRecurringAlarm(option),
            onAlightingSettings:
                widget.slot == null ||
                    !AlightingAlarmService.isSupported ||
                    _busyRouteIds.isNotEmpty
                ? null
                : () => _toggleAlighting(option, configure: true),
            commuteSlot: widget.slot,
          );
        },
      );
    }

    return RefreshIndicator(
      onRefresh: _findBuses,
      child: body is ListView
          ? body
          : LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: SizedBox(height: constraints.maxHeight, child: body),
              ),
            ),
    );
  }

  Widget _buildSaveBar(CommuteSlot? slot) {
    final colorScheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        decoration: BoxDecoration(
          color: colorScheme.surface,
          border: Border(top: BorderSide(color: colorScheme.outlineVariant)),
        ),
        child: slot != null
            ? FilledButton.icon(
                onPressed: () => _save(slot),
                icon: const Icon(Icons.bookmark_add_rounded),
                label: Text('${slot.label}길로 저장'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
              )
            : Row(
                children: [
                  for (final s in CommuteSlot.values) ...[
                    if (s != CommuteSlot.values.first)
                      const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _save(s),
                        icon: Icon(_slotIcon(s), size: 20),
                        label: Text('${s.label}으로 저장'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
      ),
    );
  }
}

IconData _slotIcon(CommuteSlot slot) => switch (slot) {
  CommuteSlot.work => Icons.work_outline_rounded,
  CommuteSlot.home => Icons.home_outlined,
};

/// 출발·도착 두 줄과 바꾸기 버튼. 고르는 중인 줄은 입력창이 된다.
class _EndpointsCard extends StatelessWidget {
  final TripStop? origin;
  final TripStop? destination;
  final _Endpoint? editing;
  final TextEditingController query;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<_Endpoint> onEdit;
  final VoidCallback onSwap;
  final VoidCallback? onCancelEdit;

  const _EndpointsCard({
    required this.origin,
    required this.destination,
    required this.editing,
    required this.query,
    required this.onQueryChanged,
    required this.onEdit,
    required this.onSwap,
    required this.onCancelEdit,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Container(
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(20),
        ),
        padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
        child: Row(
          children: [
            Expanded(
              child: Column(
                children: [
                  _row(context, _Endpoint.origin, origin, colorScheme.primary),
                  Padding(
                    padding: const EdgeInsets.only(left: 44),
                    child: Divider(
                      height: 1,
                      color: colorScheme.outlineVariant,
                    ),
                  ),
                  _row(
                    context,
                    _Endpoint.destination,
                    destination,
                    colorScheme.error,
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: '출발·도착 바꾸기',
              onPressed: origin == null && destination == null ? null : onSwap,
              icon: const Icon(Icons.swap_vert_rounded),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(
    BuildContext context,
    _Endpoint endpoint,
    TripStop? stop,
    Color dotColor,
  ) {
    final theme = Theme.of(context);
    final label = endpoint == _Endpoint.origin ? '출발' : '도착';
    final active = editing == endpoint;

    final dot = Container(
      width: 28,
      alignment: Alignment.center,
      child: Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
      ),
    );

    if (active) {
      return SizedBox(
        height: 56,
        child: Row(
          children: [
            const SizedBox(width: 8),
            dot,
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: query,
                autofocus: true,
                onChanged: onQueryChanged,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: '$label 정류장 이름',
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                ),
                style: theme.textTheme.titleMedium,
              ),
            ),
            if (onCancelEdit != null)
              IconButton(
                tooltip: '그대로 두기',
                onPressed: onCancelEdit,
                icon: const Icon(Icons.close_rounded),
              ),
          ],
        ),
      );
    }

    return Semantics(
      button: true,
      label: stop == null ? '$label 정류장 고르기' : '$label ${stop.name}, 바꾸기',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => onEdit(endpoint),
        child: SizedBox(
          height: 56,
          child: Row(
            children: [
              const SizedBox(width: 8),
              dot,
              const SizedBox(width: 8),
              Text(
                label,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  stop?.name ?? '$label 정류장',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: stop == null
                        ? FontWeight.w400
                        : FontWeight.w700,
                    color: stop == null
                        ? theme.colorScheme.onSurfaceVariant
                        : theme.colorScheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 버스 한 대: 노선 배지, 정거장 수, 다음 도착, 승차·하차 알람
class _RouteOptionCard extends StatelessWidget {
  final TripRouteOption option;
  final bool preferred;
  final bool boardingOn;
  final bool alightingOn;
  final bool alightingBusy;
  final VoidCallback onTogglePreferred;
  final VoidCallback onBoarding;
  final VoidCallback onAlighting;
  final VoidCallback? onRecurring;
  final VoidCallback? onAlightingSettings;
  final CommuteSlot? commuteSlot;

  const _RouteOptionCard({
    required this.option,
    required this.preferred,
    required this.boardingOn,
    required this.alightingOn,
    required this.alightingBusy,
    required this.onTogglePreferred,
    required this.onBoarding,
    required this.onAlighting,
    required this.onRecurring,
    required this.onAlightingSettings,
    required this.commuteSlot,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final minutes = option.nextMinutes;
    final bus = option.arrival?.firstBus;

    final String arrivalText;
    Color arrivalColor = colorScheme.onSurfaceVariant;
    if (minutes == null) {
      arrivalText = option.arrival == null ? '지금 운행 정보 없음' : '운행 종료';
    } else if (minutes == 0) {
      arrivalText = '곧 도착';
      arrivalColor = colorScheme.error;
    } else {
      arrivalText = '$minutes분 후 도착';
      arrivalColor = minutes <= 3 ? colorScheme.error : colorScheme.primary;
    }
    final where = bus != null && minutes != null
        ? [
            if (bus.remainingStops.trim().isNotEmpty)
              '${bus.remainingStops.replaceAll(RegExp(r'[^0-9]'), '')}정거장 전',
            if (bus.currentStation.trim().isNotEmpty) bus.currentStation.trim(),
          ].where((s) => s != '정거장 전').join(' · ')
        : '';

    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: preferred ? colorScheme.primary : colorScheme.outlineVariant,
          width: preferred ? 1.5 : 1,
        ),
      ),
      padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RouteNumberBadge(routeNo: option.routeNo),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      arrivalText,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: arrivalColor,
                      ),
                    ),
                    if (where.isNotEmpty)
                      Text(
                        where,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    const SizedBox(height: 4),
                    if (option.boardsElsewhere)
                      _WalkNote(
                        text:
                            '${option.walkMeters.round()}m 옆 ${option.boardingStop.name}에서 승차',
                      ),
                    Text(
                      '${option.leg.stopCount}정거장 이동 · ${option.leg.destination.stationName} 하차',
                      style: theme.textTheme.bodyMedium,
                    ),
                    if (option.alightsElsewhere)
                      _WalkNote(
                        text: '내려서 ${option.alightWalkMeters.round()}m 걷기',
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: preferred ? '자주 타는 버스 해제' : '자주 타는 버스로 표시',
                onPressed: onTogglePreferred,
                icon: Icon(
                  preferred ? Icons.star_rounded : Icons.star_outline_rounded,
                  color: preferred
                      ? Colors.amber
                      : colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Row(
              children: [
                Expanded(
                  child: _AlarmButton(
                    label: boardingOn
                        ? '승차 알람 끄기'
                        : (commuteSlot == null ? '승차 알람' : '이번 버스 알람'),
                    icon: Icons.notifications_active_outlined,
                    on: boardingOn,
                    onPressed: onBoarding,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _AlarmButton(
                    label: alightingOn
                        ? '하차 알람 끄기'
                        : (commuteSlot == null ? '하차 알람' : '탑승 · 하차 알람'),
                    icon: Icons.directions_walk_rounded,
                    on: alightingOn,
                    busy: alightingBusy,
                    onPressed: AlightingAlarmService.isSupported
                        ? onAlighting
                        : null,
                  ),
                ),
              ],
            ),
          ),
          if (commuteSlot != null) ...[
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              children: [
                TextButton.icon(
                  onPressed: onRecurring,
                  icon: const Icon(Icons.event_repeat),
                  label: Text('${commuteSlot!.label}길 반복 알람'),
                ),
                if (onAlightingSettings != null)
                  TextButton(
                    onPressed: onAlightingSettings,
                    child: const Text('하차 설정'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// 근처 정류장에서 타거나 내릴 때의 걷기 안내
class _WalkNote extends StatelessWidget {
  final String text;

  const _WalkNote({required this.text});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.tertiary;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(Icons.directions_walk_rounded, size: 16, color: color),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: color,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AlarmButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool on;
  final bool busy;
  final VoidCallback? onPressed;

  const _AlarmButton({
    required this.label,
    required this.icon,
    required this.on,
    required this.onPressed,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) {
    final iconWidget = busy
        ? const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Icon(on ? Icons.check_rounded : icon, size: 18);
    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size.fromHeight(44)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 8),
      ),
    );
    final text = Text(label, maxLines: 1, overflow: TextOverflow.ellipsis);
    return on
        ? FilledButton.icon(
            onPressed: busy ? null : onPressed,
            icon: iconWidget,
            label: text,
            style: style,
          )
        : OutlinedButton.icon(
            onPressed: busy ? null : onPressed,
            icon: iconWidget,
            label: text,
            style: style,
          );
  }
}

class _Message extends StatelessWidget {
  final IconData icon;
  final String text;
  final bool busy;

  const _Message({required this.icon, required this.text, this.busy = false});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (busy)
              const SizedBox(
                width: 28,
                height: 28,
                child: CircularProgressIndicator(strokeWidth: 3),
              )
            else
              Icon(icon, size: 40, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(height: 14),
            Text(
              text,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
