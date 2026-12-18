import 'package:flutter/material.dart';

import '../utils/precision_bus_placement.dart';

/// Draws a vehicle on the stop timeline; text wraps rather than hiding its age.
class PrecisionBusRow extends StatelessWidget {
  final PrecisionBusPlacement placement;
  final int? ageSeconds;
  final bool selectedArrival;
  final VoidCallback? onTap;

  const PrecisionBusRow({
    super.key,
    required this.placement,
    this.ageSeconds,
    this.selectedArrival = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final bus = placement.bus;
    final fix = bus.fix;
    final vehicle = bus.vehicleNo.isEmpty ? '버스' : '차량 ${bus.vehicleNo}';
    final motion = fix.speedKmh > 2 ? '${fix.speedKmh} km/h' : '정차 중';
    final age = ageSeconds;
    final observed = age != null && age >= 0 ? '$age초 전' : '시각 확인 중';
    final meters = placement.metersToNext;
    final distance = meters == null
        ? null
        : '다음 정류장까지 직선 약 ${_distance(meters)}';
    final subtitle = [
      if (selectedArrival) '선택한 도착 차량',
      if (distance != null) distance,
      observed,
    ].join(' · ');
    return Semantics(
      label: '$vehicle, $motion, $subtitle',
      button: onTap != null,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Stack(
          alignment: Alignment.centerLeft,
          children: [
            Positioned(
              left: 13,
              top: 0,
              bottom: 0,
              child: Container(width: 2, color: colors.outlineVariant),
            ),
            Row(
              children: [
                SizedBox(
                  width: 28,
                  child: Center(
                    child: CircleAvatar(
                      radius: 12,
                      backgroundColor: colors.primary,
                      child: Icon(
                        Icons.directions_bus_rounded,
                        size: 15,
                        color: colors.onPrimary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.secondaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '$vehicle · $motion',
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: colors.onSecondaryContainer,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              subtitle,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onSecondaryContainer,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static String _distance(double meters) => meters >= 1000
      ? '${(meters / 1000).toStringAsFixed(1)} km'
      : '${meters.round()} m';
}
