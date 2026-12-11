import 'package:flutter/material.dart';

import '../models/route_station.dart';

/// 노선도 정류장 목록의 한 줄.
///
/// 왼쪽은 순번 원을 세로선으로 이은 노선 타임라인, 오른쪽은 하차 알람 버튼이다.
/// 줄을 누르면 도착 정보 시트([onTap]), 버튼을 누르면 하차 알람을 켜거나 끈다
/// ([onAlightingPressed]). 켜진 정류장은 버튼이 채워지고 "내릴 곳" 태그가 붙는다
/// (색만으로 구분하지 않도록 태그와 접근성 라벨을 함께 둔다).
class RouteStationRow extends StatelessWidget {
  final int index;
  final RouteStation station;
  final bool isFirst;
  final bool isLast;
  final bool isAlightingTarget;
  final bool alightingBusy;

  /// 하차 알람을 지원하지 않는 플랫폼이면 버튼 대신 화살표를 보인다.
  final bool showAlightingButton;
  final VoidCallback onTap;
  final VoidCallback onAlightingPressed;

  static const double _railWidth = 28;
  static const double _dotSize = 24;

  const RouteStationRow({
    super.key,
    required this.index,
    required this.station,
    required this.isFirst,
    required this.isLast,
    required this.isAlightingTarget,
    required this.onTap,
    required this.onAlightingPressed,
    this.alightingBusy = false,
    this.showAlightingButton = true,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Rail(
                index: index,
                type: station.stationType,
                isFirst: isFirst,
                isLast: isLast,
                isTarget: isAlightingTarget,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      station.stationName,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurface,
                        fontWeight: isAlightingTarget
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ),
              if (isAlightingTarget)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: _Tag(
                      label: '내릴 곳',
                      background: colorScheme.primaryContainer,
                      foreground: colorScheme.onPrimaryContainer,
                    ),
                  ),
                ),
              if (station.stationType == StationType.start)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: _Tag(
                      label: '기점',
                      background: colorScheme.secondaryContainer,
                      foreground: colorScheme.onSecondaryContainer,
                    ),
                  ),
                )
              else if (station.stationType == StationType.end)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: _Tag(
                      label: '종점',
                      background: colorScheme.errorContainer,
                      foreground: colorScheme.onErrorContainer,
                    ),
                  ),
                ),
              const SizedBox(width: 4),
              Center(
                child: showAlightingButton
                    ? _AlightingButton(
                        stationName: station.stationName,
                        active: isAlightingTarget,
                        busy: alightingBusy,
                        onPressed: onAlightingPressed,
                      )
                    : Icon(
                        Icons.chevron_right,
                        size: 18,
                        color: colorScheme.onSurfaceVariant,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 순번 원과 위·아래 이음선
class _Rail extends StatelessWidget {
  final int index;
  final StationType type;
  final bool isFirst;
  final bool isLast;
  final bool isTarget;

  const _Rail({
    required this.index,
    required this.type,
    required this.isFirst,
    required this.isLast,
    required this.isTarget,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final lineColor = colorScheme.outlineVariant;
    final Color dotColor;
    final Color numberColor;
    if (isTarget) {
      dotColor = colorScheme.primary;
      numberColor = colorScheme.onPrimary;
    } else if (type == StationType.start) {
      dotColor = colorScheme.primary;
      numberColor = colorScheme.onPrimary;
    } else if (type == StationType.end) {
      dotColor = colorScheme.error;
      numberColor = colorScheme.onError;
    } else {
      dotColor = colorScheme.secondary;
      numberColor = colorScheme.onSecondary;
    }

    return SizedBox(
      width: RouteStationRow._railWidth,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Column(
            children: [
              Expanded(
                child: Container(
                  width: 2,
                  color: isFirst ? Colors.transparent : lineColor,
                ),
              ),
              Expanded(
                child: Container(
                  width: 2,
                  color: isLast ? Colors.transparent : lineColor,
                ),
              ),
            ],
          ),
          Container(
            width: RouteStationRow._dotSize,
            height: RouteStationRow._dotSize,
            decoration: BoxDecoration(
              color: dotColor,
              shape: BoxShape.circle,
              border: isTarget
                  ? Border.all(color: colorScheme.primaryContainer, width: 3)
                  : null,
            ),
            alignment: Alignment.center,
            child: Text(
              '${index + 1}',
              maxLines: 1,
              style: TextStyle(
                color: numberColor,
                fontSize: 11,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 하차 알람 토글 버튼. 꺼짐은 외곽선, 켜짐은 채운 primary.
class _AlightingButton extends StatelessWidget {
  final String stationName;
  final bool active;
  final bool busy;
  final VoidCallback onPressed;

  const _AlightingButton({
    required this.stationName,
    required this.active,
    required this.busy,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final label = active ? '$stationName 하차 알람 끄기' : '$stationName에서 내릴 때 알려주기';

    // container: 줄 전체 InkWell의 의미 노드에 합쳐지지 않고 따로 초점이 가도록 한다.
    return Semantics(
      container: true,
      button: true,
      toggled: active,
      label: label,
      excludeSemantics: true,
      child: Tooltip(
        message: active ? '하차 알람 끄기' : '여기서 내릴 때 알려주기',
        child: SizedBox(
          width: 48,
          height: 48,
          child: Center(
            child: Material(
              color: active ? colorScheme.primary : colorScheme.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: active
                    ? BorderSide.none
                    : BorderSide(color: colorScheme.outlineVariant),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: busy ? null : onPressed,
                child: SizedBox(
                  width: 40,
                  height: 40,
                  child: Center(
                    child: busy
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: active
                                  ? colorScheme.onPrimary
                                  : colorScheme.primary,
                            ),
                          )
                        : Icon(
                            active
                                ? Icons.notifications_active_rounded
                                : Icons.notifications_none_rounded,
                            size: 22,
                            color: active
                                ? colorScheme.onPrimary
                                : colorScheme.onSurfaceVariant,
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  final String label;
  final Color background;
  final Color foreground;

  const _Tag({
    required this.label,
    required this.background,
    required this.foreground,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: foreground,
          fontSize: 10,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}
