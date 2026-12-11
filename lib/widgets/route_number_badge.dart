import 'package:flutter/material.dart';

import '../utils/route_branding.dart';

/// 노선 번호 배지 (대구 버스 노선 분류 색). 분류를 모르면 테마 primary.
class RouteNumberBadge extends StatelessWidget {
  final String routeNo;
  final bool compact;

  const RouteNumberBadge({
    super.key,
    required this.routeNo,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final brand = resolveRouteBranding(routeNo: routeNo);
    final background = brand?.backgroundColor ?? colorScheme.primary;
    final foreground = brand?.foregroundColor ?? colorScheme.onPrimary;
    final borderWidth = brand?.borderWidth ?? 0;

    return Container(
      constraints: BoxConstraints(minWidth: compact ? 36 : 52),
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 3 : 6,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(compact ? 8 : 10),
        border: borderWidth > 0
            ? Border.all(color: brand!.borderColor, width: borderWidth)
            : null,
      ),
      child: Text(
        routeNo,
        textAlign: TextAlign.center,
        maxLines: 1,
        style: TextStyle(
          color: foreground,
          fontSize: compact ? 12 : 15,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.2,
        ),
      ),
    );
  }
}
