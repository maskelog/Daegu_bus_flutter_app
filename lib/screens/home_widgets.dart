import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/bus_arrival.dart';
import '../models/bus_route.dart';
import '../models/precision_stop_focus.dart';
import '../models/bus_stop.dart';
import '../models/favorite_bus.dart';
import '../services/alarm_service.dart';
import '../services/precision_bus_positions.dart';
import '../utils/route_branding.dart';
import '../widgets/daegu_sample_button.dart';
import '../widgets/unified_bus_detail_widget.dart';
import 'map_screen.dart';
import 'route_map_screen.dart';

typedef BusColorResolver = Color Function(
  BuildContext context,
  BusArrival arrival,
  bool isLowFloor,
);

typedef FavoriteBusPredicate = bool Function(FavoriteBus bus);

typedef FavoriteToggleHandler = Future<void> Function(
  BusStop stop,
  BusArrival arrival,
);

typedef AlarmTapHandler = Future<void> Function(
  BusArrival arrival,
  String stationId,
  String stationName,
  bool hasAlarm,
);

class HomeSectionHeader extends StatelessWidget {
  const HomeSectionHeader({
    super.key,
    required this.title,
    required this.icon,
    required this.iconColor,
  });

  final String title;
  final IconData icon;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: iconColor.withAlpha(26),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 20, color: iconColor),
          ),
          const SizedBox(width: 12),
          Text(
            title,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              color: theme.colorScheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}

class HomeNearbyStopsRow extends StatelessWidget {
  const HomeNearbyStopsRow({
    super.key,
    required this.nearbyStops,
    required this.maxItems,
    required this.selectedStop,
    required this.stationArrivals,
    required this.onStopSelected,
  });

  final List<BusStop> nearbyStops;
  final int maxItems;
  final BusStop? selectedStop;
  final Map<String, List<BusArrival>> stationArrivals;
  final ValueChanged<BusStop> onStopSelected;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final visibleStops = nearbyStops.take(maxItems).toList();

    if (visibleStops.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHighest.withAlpha(128),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: colorScheme.outlineVariant.withAlpha(77),
              strokeAlign: BorderSide.strokeAlignInside,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.location_searching_rounded,
                size: 20,
                color: colorScheme.onSurfaceVariant.withAlpha(153),
              ),
              const SizedBox(width: 10),
              Text(
                '주변 정류장을 찾는 중...',
                style: TextStyle(
                  fontSize: 13,
                  color: colorScheme.onSurfaceVariant.withAlpha(204),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return SizedBox(
      height: 72,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: visibleStops.length,
        itemBuilder: (context, index) {
          final stop = visibleStops[index];
          final isSelected = selectedStop?.id == stop.id;
          final arrivals = stationArrivals[stop.id] ?? [];
          final topBus = arrivals.isNotEmpty ? arrivals.first : null;

          return Padding(
            padding: const EdgeInsets.only(right: 10),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () => onStopSelected(stop),
                borderRadius: BorderRadius.circular(16),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? colorScheme.primaryContainer
                        : colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: isSelected
                          ? colorScheme.primary.withAlpha(128)
                          : colorScheme.outlineVariant.withAlpha(77),
                      width: isSelected ? 1.5 : 1,
                    ),
                    boxShadow: isSelected
                        ? [
                            BoxShadow(
                              color: colorScheme.primary.withAlpha(38),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ]
                        : null,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        stop.name,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: isSelected
                              ? colorScheme.onPrimaryContainer
                              : colorScheme.onSurface,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      if (topBus != null)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? colorScheme.primary.withAlpha(51)
                                    : colorScheme.primary.withAlpha(26),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                topBus.routeNo,
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: colorScheme.primary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              topBus.getFirstArrivalTimeText(),
                              style: TextStyle(
                                fontSize: 11,
                                color: isSelected
                                    ? colorScheme.onPrimaryContainer
                                        .withAlpha(204)
                                    : colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        )
                      else
                        Text(
                          '도착 정보 없음',
                          style: TextStyle(
                            fontSize: 11,
                            color: colorScheme.onSurfaceVariant.withAlpha(153),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// 즐겨찾기 정류장을 작은 칩 형태로 표시하고,
/// 클릭하면 해당 정류장을 선택, "전체 보기"로 모달 표시
class HomeFavoriteStopsRow extends StatelessWidget {
  const HomeFavoriteStopsRow({
    super.key,
    required this.favoriteStops,
    required this.maxItems,
    required this.selectedStop,
    required this.stationArrivals,
    required this.onStopSelected,
    required this.onRemoveFavorite,
  });

  final List<BusStop> favoriteStops;
  final int maxItems;
  final BusStop? selectedStop;
  final Map<String, List<BusArrival>> stationArrivals;
  final ValueChanged<BusStop> onStopSelected;
  final ValueChanged<BusStop> onRemoveFavorite;

  void _showAllFavoriteStops(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.7,
          ),
          decoration: BoxDecoration(
            color: colorScheme.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Handle bar
              Container(
                margin: const EdgeInsets.only(top: 12),
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              // Header
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.amber.withAlpha(26),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.bookmark_rounded,
                        color: Colors.amber,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '즐겨찾기 정류장',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: colorScheme.onSurface,
                            ),
                          ),
                          Text(
                            '${favoriteStops.length}개의 정류장',
                            style: TextStyle(
                              fontSize: 12,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: Icon(
                        Icons.close_rounded,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              // List
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: favoriteStops.length,
                  itemBuilder: (context, index) {
                    final stop = favoriteStops[index];
                    final isSelected = selectedStop?.id == stop.id;
                    final arrivals = stationArrivals[stop.id] ?? [];
                    final topBus = arrivals.isNotEmpty ? arrivals.first : null;

                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 4,
                      ),
                      leading: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: isSelected
                              ? colorScheme.primaryContainer
                              : colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          Icons.directions_bus_rounded,
                          color: isSelected
                              ? colorScheme.primary
                              : colorScheme.onSurfaceVariant,
                          size: 22,
                        ),
                      ),
                      title: Text(
                        stop.name,
                        style: TextStyle(
                          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                          color: isSelected
                              ? colorScheme.primary
                              : colorScheme.onSurface,
                        ),
                      ),
                      subtitle: topBus != null
                          ? Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colorScheme.primary.withAlpha(26),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    topBus.routeNo,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: colorScheme.primary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  topBus.getFirstArrivalTimeText(),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            )
                          : Text(
                              '도착 정보 없음',
                              style: TextStyle(
                                fontSize: 12,
                                color: colorScheme.onSurfaceVariant.withAlpha(153),
                              ),
                            ),
                      trailing: IconButton(
                        icon: Icon(
                          Icons.bookmark_remove_outlined,
                          color: colorScheme.error.withAlpha(179),
                          size: 22,
                        ),
                        onPressed: () {
                          onRemoveFavorite(stop);
                          Navigator.pop(context);
                        },
                      ),
                      onTap: () {
                        onStopSelected(stop);
                        Navigator.pop(context);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final favoriteAccent = Colors.amber.shade700;
    final favoriteForeground = isDark ? Colors.brown.shade900 : Colors.amber.shade900;
    final favoriteBackground =
        isDark ? Colors.amber.shade100 : Colors.amber.shade50;
    final favoriteBorder =
        isDark ? Colors.amber.shade600 : Colors.amber.shade400;
    final selectedBackground =
        isDark ? Colors.amber.shade300 : colorScheme.primaryContainer;
    final selectedForeground =
        isDark ? Colors.brown.shade900 : colorScheme.onPrimaryContainer;

    if (favoriteStops.isEmpty) {
      return const SizedBox.shrink();
    }

    final visibleStops = favoriteStops.take(maxItems).toList();
    final hasMore = favoriteStops.length > maxItems;

    return SizedBox(
      height: 40,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: visibleStops.length + (hasMore ? 1 : 0),
        itemBuilder: (context, index) {
          // "더 보기" 버튼
          if (index == visibleStops.length) {
            return Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ActionChip(
                avatar: Icon(
                  Icons.expand_more_rounded,
                  size: 18,
                  color: favoriteForeground,
                ),
                label: Text(
                  '+${favoriteStops.length - maxItems}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: favoriteForeground,
                  ),
                ),
                backgroundColor: favoriteBackground,
                side: BorderSide(color: favoriteBorder),
                onPressed: () => _showAllFavoriteStops(context),
              ),
            );
          }

          final stop = visibleStops[index];
          final isSelected = selectedStop?.id == stop.id;

          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilterChip(
              avatar: Icon(
                Icons.bookmark_rounded,
                size: 16,
                color: isSelected ? selectedForeground : favoriteForeground,
              ),
              label: Text(
                stop.name.length > 10 ? '${stop.name.substring(0, 10)}...' : stop.name,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected
                      ? selectedForeground
                      : favoriteForeground,
                ),
              ),
              selected: isSelected,
              selectedColor: selectedBackground,
              backgroundColor: favoriteBackground,
              checkmarkColor: selectedForeground,
              showCheckmark: false,
              side: BorderSide(
                color: isSelected
                    ? favoriteAccent
                    : favoriteBorder,
              ),
              onSelected: (_) => onStopSelected(stop),
              onDeleted: favoriteStops.length <= 1
                  ? null  // 마지막 하나는 삭제 불가
                  : () => _showAllFavoriteStops(context),
              deleteIcon: favoriteStops.length > 1
                  ? Icon(
                      Icons.more_horiz,
                      size: 16,
                      color: isSelected
                          ? selectedForeground.withAlpha(179)
                          : colorScheme.onSurfaceVariant,
                    )
                  : null,
            ),
          );
        },
      ),
    );
  }
}

class HomeFavoriteBusList extends StatelessWidget {
  const HomeFavoriteBusList({
    super.key,
    required this.favoriteBuses,
    required this.stationArrivals,
    required this.getBusColor,
    required this.isFavoriteBus,
    required this.onToggleFavorite,
    required this.onAlarmTap,
  });

  final List<FavoriteBus> favoriteBuses;
  final Map<String, List<BusArrival>> stationArrivals;
  final BusColorResolver getBusColor;
  final FavoriteBusPredicate isFavoriteBus;
  final FavoriteToggleHandler onToggleFavorite;
  final AlarmTapHandler onAlarmTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    if (favoriteBuses.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 5, sigmaY: 5),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 24),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    colorScheme.primaryContainer.withAlpha(102),
                    colorScheme.secondaryContainer.withAlpha(51),
                  ],
                ),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: colorScheme.primary.withAlpha(51),
                ),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.star_outline_rounded,
                        size: 20,
                        color: colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '자주 타는 버스를 추가해 보세요',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      children: favoriteBuses.asMap().entries.map((entry) {
        final index = entry.key;
        final favorite = entry.value;
        final arrivals =
            stationArrivals[favorite.stationId] ?? const <BusArrival>[];
        final arrival = arrivals.firstWhere(
          (item) => item.routeId == favorite.routeId,
          orElse: () => BusArrival(
            routeId: favorite.routeId,
            routeNo: favorite.routeNo,
            direction: '',
            busInfoList: const [],
          ),
        );

        return TweenAnimationBuilder<double>(
          key: ValueKey(favorite.key),
          tween: Tween(begin: 0.0, end: 1.0),
          duration: Duration(milliseconds: 300 + (index * 80)),
          curve: Curves.easeOutCubic,
          builder: (context, value, child) {
            return Transform.translate(
              offset: Offset(0, 30 * (1 - value)),
              child: Opacity(opacity: value, child: child),
            );
          },
          child: HomeRouteItem(
            arrival: arrival,
            stationId: favorite.stationId,
            stationName: favorite.stationName,
            getBusColor: getBusColor,
            isFavoriteBus: isFavoriteBus,
            onToggleFavorite: onToggleFavorite,
            onAlarmTap: onAlarmTap,
          ),
        );
      }).toList(),
    );
  }
}

class HomeMainStationCard extends StatelessWidget {
  const HomeMainStationCard({
    super.key,
    required this.selectedStop,
    this.precisionPositions,
    required this.isLoading,
    required this.errorMessage,
    required this.busArrivals,
    required this.onClearSelectedStop,
    required this.isFavoriteStop,
    required this.onToggleFavoriteStop,
    required this.getBusColor,
    required this.isFavoriteBus,
    required this.onToggleFavorite,
    required this.onAlarmTap,
  });

  final BusStop? selectedStop;
  final PrecisionBusPositions? precisionPositions;
  final bool isLoading;
  final String? errorMessage;
  final List<BusArrival> busArrivals;
  final VoidCallback onClearSelectedStop;
  final bool isFavoriteStop;
  final VoidCallback onToggleFavoriteStop;
  final BusColorResolver getBusColor;
  final FavoriteBusPredicate isFavoriteBus;
  final FavoriteToggleHandler onToggleFavorite;
  final AlarmTapHandler onAlarmTap;

  @override
  Widget build(BuildContext context) {
    if (selectedStop == null) return const SizedBox.shrink();
    final positions = precisionPositions ?? PrecisionBusPositions();
    final offered = <String>{};
    final diagnostics = <String>{};
    final colorScheme = Theme.of(context).colorScheme;

    return Card(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      elevation: 3,
      color: colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    selectedStop!.name,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: colorScheme.onSurface,
                    ),
                  ),
                ),
                IconButton(
                  icon: Icon(
                    isFavoriteStop
                        ? Icons.star_rounded
                        : Icons.star_outline_rounded,
                    color: isFavoriteStop
                        ? Colors.amber
                        : colorScheme.onSurfaceVariant,
                  ),
                  onPressed: onToggleFavoriteStop,
                  tooltip: isFavoriteStop ? '즐겨찾기 해제' : '즐겨찾기 추가',
                ),
                IconButton(
                  icon: Icon(
                    Icons.close_rounded,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  onPressed: onClearSelectedStop,
                  tooltip: 'Close',
                ),
              ],
            ),
            Divider(height: 24, color: colorScheme.outlineVariant),
            if (isLoading)
              const Center(child: CircularProgressIndicator())
            else if (errorMessage != null)
              Text(errorMessage!, style: TextStyle(color: colorScheme.error))
            else if (busArrivals.isEmpty)
              const Text('해당 정류장에 도착하는 버스가 없습니다.')
            else
              Column(
                children: busArrivals.map((arrival) {
                  // Browsing arrivals makes no precision requests. Open only the
                  // tapped route, using the selected stop's stable identity.
                  final id = arrival.routeId.trim();
                  // 운행 종료면 보여 줄 차량이 없으니 버튼을 두지 않는다.
                  final canShowPosition = arrival.firstBus != null &&
                      !arrival.firstBus!.isOutOfService &&
                      id.isNotEmpty &&
                      offered.add('$id:${arrival.direction}');
                  final stop = selectedStop!;
                  final row = HomeRouteItem(
                    arrival: arrival,
                    stationId: selectedStop?.stationId ?? selectedStop?.id ?? '',
                    stationName: selectedStop?.name ?? '',
                    getBusColor: getBusColor,
                    isFavoriteBus: isFavoriteBus,
                    onToggleFavorite: onToggleFavorite,
                    onAlarmTap: onAlarmTap,
                    showStationName: false,
                    positionButtonKey: canShowPosition
                        ? ValueKey('live-${stop.id}-$id-${arrival.direction}')
                        : null,
                    onShowPosition: canShowPosition
                        ? () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => RouteMapScreen(
                                  initialRoute: BusRoute(id: id, routeNo: arrival.routeNo,
                                      routeTp: '', startPoint: '', endPoint: ''),
                                  stopFocus: PrecisionStopFocus.fromArrival(stop, arrival),
                                ),
                              ),
                            )
                        : null,
                  );
                  if (!canShowPosition ||
                      !(arrival.routeNo.trim() == '623' && positions.canSample(id) && diagnostics.add(id))) {
                    return row;
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      row,
                      DaeguSampleButton(
                        key: ValueKey('sample-${stop.id}-$id'),
                        compact: true,
                        positions: positions,
                        routeId: id,
                        onSample: (sample) {
                          if (!context.mounted ||
                              ModalRoute.of(context)?.isCurrent == false) {
                            return;
                          }
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => MapScreen(
                                routeId: id,
                                initialDaeguSample: sample,
                                sampleClock: positions.now,
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  );
                }).toList(),
              ),
          ],
        ),
      ),
    );
  }
}

class HomeRouteItem extends StatelessWidget {
  const HomeRouteItem({
    super.key,
    required this.arrival,
    required this.stationId,
    required this.stationName,
    required this.getBusColor,
    required this.isFavoriteBus,
    required this.onToggleFavorite,
    required this.onAlarmTap,
    this.onShowPosition,
    this.positionButtonKey,
    this.showStationName = true,
  });

  final BusArrival arrival;
  /// 정류장 카드 안에서는 제목에 이름이 있으니 행마다 다시 쓰지 않는다(false).
  /// 즐겨찾기처럼 여러 정류장이 섞인 목록에서는 보여 준다.
  final bool showStationName;
  /// 선택 정류장 기준으로 이 노선 버스 위치(노선도·초정밀)를 연다. null이면 버튼을 숨긴다.
  final VoidCallback? onShowPosition;
  final Key? positionButtonKey;
  final String stationId;
  final String stationName;
  final BusColorResolver getBusColor;
  final FavoriteBusPredicate isFavoriteBus;
  final FavoriteToggleHandler onToggleFavorite;
  final AlarmTapHandler onAlarmTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final bus = arrival.firstBus;
    if (bus == null) return const SizedBox.shrink();

    final isLowFloor = bus.isLowFloor;
    final routeBrand = resolveRouteBranding(routeNo: arrival.routeNo);
    final routeBadgeColor = routeBrand?.backgroundColor ?? getBusColor(context, arrival, isLowFloor);
    final routeBadgeTextColor = routeBrand?.foregroundColor ??
        (ThemeData.estimateBrightnessForColor(routeBadgeColor) == Brightness.light
            ? Colors.black
            : Colors.white);
    final routeBadgeBorderColor = routeBrand?.borderColor ?? routeBadgeColor;
    final routeBadgeBorderWidth = routeBrand?.borderWidth ?? 0;

    final minutes = bus.getRemainingMinutes();
    final isOutOfService = bus.isOutOfService;

    // 1st Bus
    String timeText1 = '운행 종료';
    Color timeColor1 = colorScheme.onSurfaceVariant;

    if (!isOutOfService && minutes >= 0) {
      if (minutes == 0) {
        timeText1 = '곧 도착';
        timeColor1 = colorScheme.error;
      } else {
        timeText1 = '$minutes분';
        timeColor1 = minutes <= 3 ? colorScheme.error : colorScheme.onSurface;
      }
    } else if (minutes < 0) {
      timeText1 = '운행 종료';
    }

    String stopsText1 = '';
    if (!isOutOfService && bus.remainingStops.isNotEmpty) {
      final match = RegExp(r'\d+').firstMatch(bus.remainingStops);
      if (match != null) {
        stopsText1 = '${match.group(0)} 개소전';
      } else {
        stopsText1 = bus.remainingStops;
      }
    }

    // 2nd Bus
    String timeText2 = '';
    String stopsText2 = '';
    if (arrival.busInfoList.length > 1) {
      final bus2 = arrival.busInfoList[1];
      if (!bus2.isOutOfService) {
        final min2 = bus2.getRemainingMinutes();
        if (min2 >= 0) {
          timeText2 = min2 == 0 ? '곧 도착' : '$min2분';
          final match = RegExp(r'\d+').firstMatch(bus2.remainingStops);
          if (match != null) {
            stopsText2 = '${match.group(0)} 개소전';
          } else {
            stopsText2 = bus2.remainingStops;
          }
        }
      }
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 0, vertical: 2),
      child: InkWell(
        onTap: () {
          HapticFeedback.lightImpact();
          showUnifiedBusDetailModal(context, arrival, stationId, stationName);
        },
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHighest.withAlpha(77),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: colorScheme.outlineVariant.withAlpha(77),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 50,
                height: 28,
                decoration: BoxDecoration(
                  color: routeBadgeColor,
                  borderRadius: BorderRadius.circular(6),
                  border: routeBadgeBorderWidth > 0
                      ? Border.all(color: routeBadgeBorderColor, width: routeBadgeBorderWidth)
                      : null,
                ),
                child: Center(
                  child: Text(
                    arrival.routeNo,
                    style: TextStyle(
                      color: routeBadgeTextColor,
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (showStationName) ...[
                            Text(
                              stationName,
                              style: TextStyle(
                                color: colorScheme.onSurfaceVariant,
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                          ],
                          Text(
                            timeText1,
                            style: TextStyle(
                              color: timeColor1,
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                          // '운행 종료'로 보이는 행은 위치 링크를 두지 않는다.
                          if (onShowPosition != null && !isOutOfService && minutes >= 0)
                            _PositionLink(
                              key: positionButtonKey,
                              routeNo: arrival.routeNo,
                              text: stopsText1.isNotEmpty ? stopsText1 : '버스 위치',
                              onPressed: onShowPosition!,
                            )
                          else if (stopsText1.isNotEmpty)
                            Text(
                              stopsText1,
                              style: TextStyle(
                                color: colorScheme.onSurfaceVariant,
                                fontSize: 11,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (timeText2.isNotEmpty)
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              timeText2,
                              style: TextStyle(
                                color: colorScheme.onSurface,
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                            if (stopsText2.isNotEmpty)
                              Text(
                                stopsText2,
                                style: TextStyle(
                                  color: colorScheme.onSurfaceVariant,
                                  fontSize: 11,
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isLowFloor)
                    Icon(
                      Icons.accessible,
                      size: 16,
                      color: colorScheme.primary,
                    ),
                  const SizedBox(width: 4),
                  IconButton(
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    icon: Icon(
                      isFavoriteBus(FavoriteBus(
                        stationId: stationId,
                        stationName: stationName,
                        routeId: arrival.routeId,
                        routeNo: arrival.routeNo,
                      ))
                          ? Icons.star
                          : Icons.star_border,
                      color: colorScheme.primary,
                      size: 20,
                    ),
                    onPressed: () {
                      final stop = BusStop(
                        id: stationId,
                        stationId: stationId,
                        name: stationName,
                        isFavorite: false,
                      );
                      onToggleFavorite(stop, arrival);
                    },
                  ),
                  Selector<AlarmService, bool>(
                    selector: (context, alarmService) => alarmService.hasAlarm(
                      arrival.routeNo,
                      stationName,
                      arrival.routeId,
                    ),
                    builder: (context, hasAlarm, child) {
                      return IconButton(
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        icon: Icon(
                          hasAlarm
                              ? Icons.notifications_active
                              : Icons.notifications_none_outlined,
                          color: hasAlarm
                              ? colorScheme.primary
                              : colorScheme.onSurfaceVariant,
                          size: 20,
                        ),
                        onPressed: () {
                          onAlarmTap(
                            arrival,
                            stationId,
                            stationName,
                            hasAlarm,
                          );
                        },
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 첫 버스의 "N 개소전"을 누르면 그 버스 위치(노선도)를 연다.
/// 버튼을 따로 두지 않고, 버스가 어디 있는지 알려 주는 글자를 링크처럼 보이게 한다.
class _PositionLink extends StatelessWidget {
  const _PositionLink({
    super.key,
    required this.routeNo,
    required this.text,
    required this.onPressed,
  });

  final String routeNo;
  final String text;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return Tooltip(
      message: '$routeNo번 버스 위치 보기',
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () {
          HapticFeedback.lightImpact();
          onPressed();
        },
        child: Padding(
          // 글자는 작아도 누르기 쉽게 위아래 여백을 둔다.
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.my_location_rounded, size: 12, color: color),
              const SizedBox(width: 3),
              Flexible(
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Icon(Icons.chevron_right_rounded, size: 14, color: color),
            ],
          ),
        ),
      ),
    );
  }
}
