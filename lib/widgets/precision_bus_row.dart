import 'package:flutter/material.dart';

import '../utils/precision_bus_placement.dart';

/// 노선도 정류장 줄 사이에 끼우는 초정밀 차량 줄.
///
/// 왼쪽 레일은 정류장 줄과 이어지고, 가운데에 버스 아이콘을 둔다.
/// "차량번호 · 속도 · 다음 정류장까지 남은 거리 · 몇 초 전"을 보여 준다.
class PrecisionBusRow extends StatelessWidget {
  final PrecisionBusPlacement placement;
  final int? ageSeconds;
  final VoidCallback? onTap;

  static const double _railWidth = 28;

  const PrecisionBusRow({
    super.key,
    required this.placement,
    this.ageSeconds,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final bus = placement.bus;
    final fix = bus.fix;
    const accent = Color(0xFF5146BC);

    final parts = <String>[
      if (fix.speedKmh > 2) '${fix.speedKmh}km/h' else '정차 중',
      if (placement.metersToNext != null)
        '다음 정류장까지 ${_distance(placement.metersToNext!)}',
      if (ageSeconds != null && ageSeconds! >= 0) '${ageSeconds!}초 전',
    ];
    final vehicle = bus.vehicleNo.isEmpty ? '버스' : bus.vehicleNo;

    return Semantics(
      label: '$vehicle 차량, ${parts.join(', ')}',
      button: onTap != null,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: _railWidth,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Container(width: 2, color: colorScheme.outlineVariant),
                    Container(
                      width: 22,
                      height: 22,
                      decoration: const BoxDecoration(
                        color: accent,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.directions_bus_rounded,
                        size: 14,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: vehicle,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                color: accent,
                              ),
                            ),
                            TextSpan(
                              text: '  ${parts.join(' · ')}',
                              style: TextStyle(color: colorScheme.onSurface),
                            ),
                          ],
                        ),
                        style: theme.textTheme.bodySmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _distance(double meters) => meters >= 1000
      ? '${(meters / 1000).toStringAsFixed(1)}km'
      : '${meters.round()}m';
}
