import 'package:flutter/material.dart';

import '../models/alighting_alarm_status.dart';

/// 노선도 상단의 하차 알람 진행 카드.
///
/// 하차 정류장 앞 몇 정거장을 가로 노선으로 그리고, 지금 가장 가까운 정류장에
/// 버스 아이콘을 둔다. 도착 알림이 울린 뒤에는 "곧 하차해주세요" 안내로 바뀐다.
class AlightingProgressCard extends StatelessWidget {
  final AlightingAlarmStatus status;
  final VoidCallback onStop;

  /// 노선 위에 보여 줄 최대 정류장 수 (하차 정류장 포함)
  static const int maxVisibleStops = 4;

  const AlightingProgressCard({
    super.key,
    required this.status,
    required this.onStop,
  });

  String get _targetName =>
      (status.targetName?.isNotEmpty ?? false) ? status.targetName! : '하차 정류장';

  /// 노선 아래 한 줄 안내
  String statusLine() {
    final distance = status.distanceMeters;
    final remaining = status.remainingStops;
    final distanceText = distance == null
        ? null
        : AlightingAlarmStatus.formatDistance(distance);
    if (distance == null && remaining == null) return '내 위치를 찾고 있어요';
    if (remaining == 1) {
      return distanceText == null ? '다음 정류장이에요' : '다음 정류장이에요 · $distanceText';
    }
    if (remaining != null && remaining >= 2) {
      return distanceText == null
          ? '$remaining정거장 전'
          : '$remaining정거장 전 · $distanceText';
    }
    return distanceText == null ? '하차 정류장에 가까워졌어요' : '$distanceText 남았어요';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final routeNo = status.routeNo;

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '하차 알람',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: colorScheme.primary,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (routeNo != null && routeNo.isNotEmpty) ...[
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '$routeNo번',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '$_targetName에서 내려요',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.bold,
              color: colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 16),
          if (status.arrived)
            _ArrivedPill(targetName: _targetName)
          else ...[
            _RouteTrack(status: status),
            const SizedBox(height: 12),
            Text(
              statusLine(),
              style: theme.textTheme.titleMedium?.copyWith(
                color: colorScheme.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton.tonal(
              onPressed: onStop,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: const Text('알람 끄기'),
            ),
          ),
        ],
      ),
    );
  }
}

/// 도착 알림 뒤 보여 주는 어두운 안내 (알림의 "곧 하차해주세요"와 같은 문구)
class _ArrivedPill extends StatelessWidget {
  final String targetName;

  const _ArrivedPill({required this.targetName});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: colorScheme.inverseSurface,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.notifications_active_rounded,
              color: Color(0xFFFFB300),
              size: 28,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '곧 하차해주세요',
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: colorScheme.onInverseSurface,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$targetName 정류장에 거의 다 왔어요',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onInverseSurface,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 하차 정류장까지 마지막 몇 정거장을 가로 노선으로 그린다.
class _RouteTrack extends StatelessWidget {
  final AlightingAlarmStatus status;

  const _RouteTrack({required this.status});

  static const double _inset = 28;
  static const double _bubbleTop = 0;
  static const double _busTop = 28;
  static const double _lineY = 62;
  static const double _labelTop = 76;
  static const double _height = 100;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final all = status.stopNames.isNotEmpty
        ? status.stopNames
        : [status.targetName ?? '하차 정류장'];
    final visibleCount = all.length < AlightingProgressCard.maxVisibleStops
        ? all.length
        : AlightingProgressCard.maxVisibleStops;
    final windowStart = all.length - visibleCount;
    final names = all.sublist(windowStart);

    // 버스 위치: 창 안의 정류장 인덱스. 창보다 앞이면 첫 정류장 왼쪽 끝에 둔다.
    final current = status.currentStopIndex;
    final int? busIndex = current == null
        ? null
        : (current - windowStart).clamp(0, names.length - 1);
    final beforeWindow = current != null && current < windowStart;

    return Semantics(
      label: _semanticsLabel(names, busIndex),
      excludeSemantics: true,
      child: SizedBox(
        height: _height,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            double xOf(int i) {
              if (names.length == 1) return width / 2;
              return _inset + i * (width - 2 * _inset) / (names.length - 1);
            }

            // 이름 칸은 폭을 똑같이 나눈다. 점 간격으로 잡으면 양 끝 칸이 옆 칸을 덮는다.
            final slot = width / names.length;
            final gap = names.length == 1 ? 0.0 : 3.0;
            final busX = busIndex == null
                ? null
                : (beforeWindow ? _inset / 2 : xOf(busIndex));

            return Stack(
              clipBehavior: Clip.none,
              children: [
                // 노선 선
                Positioned(
                  left: xOf(0),
                  right: width - xOf(names.length - 1),
                  top: _lineY - 3,
                  height: 6,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
                // 지나온 구간
                if (busX != null && busX > xOf(0))
                  Positioned(
                    left: xOf(0),
                    width: busX - xOf(0),
                    top: _lineY - 3,
                    height: 6,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colorScheme.primary,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                // 정류장 점
                for (var i = 0; i < names.length; i++)
                  Positioned(
                    left: xOf(i) - 7,
                    top: _lineY - 7,
                    width: 14,
                    height: 14,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: i == names.length - 1
                            ? colorScheme.primary
                            : colorScheme.surface,
                        border: Border.all(
                          color: colorScheme.primary,
                          width: 3,
                        ),
                      ),
                    ),
                  ),
                // 정류장 이름
                for (var i = 0; i < names.length; i++)
                  Positioned(
                    left: i * slot + (i == 0 ? 0 : gap),
                    width: slot - (i == 0 || i == names.length - 1 ? 1 : 2) * gap,
                    top: _labelTop,
                    child: Text(
                      names[i],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: i == 0 && names.length > 1
                          ? TextAlign.left
                          : i == names.length - 1 && names.length > 1
                              ? TextAlign.right
                              : TextAlign.center,
                      style: i == names.length - 1
                          ? theme.textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onSurface,
                              fontWeight: FontWeight.bold,
                            )
                          : theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                    ),
                  ),
                // 버스와 말풍선
                if (busX != null) ...[
                  Positioned(
                    left: (busX - 14).clamp(0.0, width - 28),
                    top: _busTop,
                    width: 28,
                    height: 28,
                    child: Icon(
                      Icons.directions_bus_filled_rounded,
                      color: colorScheme.primary,
                      size: 28,
                    ),
                  ),
                  Positioned(
                    left: (busX - 40).clamp(0.0, width - 80),
                    top: _bubbleTop,
                    width: 80,
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: colorScheme.surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: colorScheme.outline),
                        ),
                        child: Text(
                          '내 위치',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colorScheme.onSurface,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  String _semanticsLabel(List<String> names, int? busIndex) {
    final route = names.join(', ');
    if (busIndex == null) return '노선 $route';
    return '노선 $route, 지금 ${names[busIndex]} 근처';
  }
}
