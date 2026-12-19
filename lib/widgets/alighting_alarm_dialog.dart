import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';

import '../services/alighting_alarm_service.dart';
import '../utils/alighting_alarm_plan.dart';

/// 하차 알람 설정 다이얼로그(알림 거리·알람음)를 띄운다. 취소하면 null.
Future<AlightingAlarmOptions?> showAlightingAlarmDialog(
  BuildContext context, {
  required String stationName,
  String? routeNo,
  AlightingAlarmOptions? initialOptions,
  String confirmLabel = '알람 켜기',
}) {
  return showDialog<AlightingAlarmOptions>(
    context: context,
    builder: (_) => _AlightingAlarmDialog(
      stationName: stationName,
      routeNo: routeNo,
      initialOptions: initialOptions,
      confirmLabel: confirmLabel,
    ),
  );
}

bool isAlightingStarted(AlightingAlarmStartResult result) =>
    result == AlightingAlarmStartResult.started ||
    result == AlightingAlarmStartResult.startedWithoutNotification;

/// 하차 알람 시작 결과를 스낵바로 알린다 (노선 목록과 정류장 시트가 함께 쓴다).
void showAlightingStartResult(
  BuildContext context, {
  required AlightingAlarmStartResult result,
  required String stationName,
  required int radiusMeters,
  VoidCallback? onCancelled,
}) {
  final message = switch (result) {
    AlightingAlarmStartResult.started =>
      '$stationName ${radiusMeters}m 앞에서 알려드릴게요.',
    AlightingAlarmStartResult.startedWithoutNotification =>
      '알림 권한이 없어 진동과 음성으로만 알려드려요.',
    AlightingAlarmStartResult.locationDenied => '위치 권한을 허용해야 하차 알람을 쓸 수 있어요.',
    AlightingAlarmStartResult.locationPermanentlyDenied =>
      '설정에서 위치 권한을 허용해 주세요.',
    AlightingAlarmStartResult.locationServiceOff => '휴대폰 위치(GPS)를 켜 주세요.',
    AlightingAlarmStartResult.noCoordinates =>
      '이 정류장의 위치 정보가 없어 하차 알람을 켤 수 없어요.',
    AlightingAlarmStartResult.unsupported => '하차 알람은 Android에서만 지원해요.',
    AlightingAlarmStartResult.failed => '하차 알람을 시작하지 못했어요. 잠시 후 다시 시도해 주세요.',
  };
  final SnackBarAction? action;
  if (result == AlightingAlarmStartResult.locationPermanentlyDenied) {
    action = SnackBarAction(label: '설정', onPressed: () => openAppSettings());
  } else if (result == AlightingAlarmStartResult.locationServiceOff) {
    action = SnackBarAction(
      label: '위치 설정',
      onPressed: () => Geolocator.openLocationSettings(),
    );
  } else if (isAlightingStarted(result)) {
    action = SnackBarAction(
      label: '끄기',
      onPressed: () async {
        await AlightingAlarmService.stop();
        onCancelled?.call();
      },
    );
  } else {
    action = null;
  }
  // Flutter 3.47부터 action이 있는 SnackBar는 기본으로 계속 떠 있으므로(persist)
  // 노선도 하단을 가리지 않게 일정 시간 뒤 닫히도록 한다.
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(
      content: Text(message),
      action: action,
      persist: false,
      duration: const Duration(seconds: 6),
    ),
  );
}

class AlightingAlarmOptions {
  final int radiusMeters;
  final bool alarmSound;

  const AlightingAlarmOptions({
    required this.radiusMeters,
    required this.alarmSound,
  });
}

/// 하차 알람 설정 다이얼로그: 알림 거리와 알람음 여부
class _AlightingAlarmDialog extends StatefulWidget {
  final String stationName;
  final String? routeNo;

  final AlightingAlarmOptions? initialOptions;
  final String confirmLabel;

  const _AlightingAlarmDialog({
    required this.stationName,
    this.routeNo,
    this.initialOptions,
    required this.confirmLabel,
  });

  @override
  State<_AlightingAlarmDialog> createState() => _AlightingAlarmDialogState();
}

class _AlightingAlarmDialogState extends State<_AlightingAlarmDialog> {
  late int _radius =
      widget.initialOptions?.radiusMeters ??
      AlightingAlarmPlan.defaultRadiusMeters;
  late bool _alarmSound = widget.initialOptions?.alarmSound ?? false;

  static String _radiusHint(int radius) {
    if (radius <= 200) return '도착 직전에 알려요. 정류장 간격이 짧은 곳에 맞아요.';
    if (radius >= 500) return '일찍 알려요. 내릴 준비 시간이 넉넉해요.';
    return '추천 거리예요. 대부분의 구간에 맞아요.';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final routeLabel = (widget.routeNo?.isNotEmpty ?? false)
        ? '${widget.routeNo}번 · '
        : '';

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
            AlightingAlarmOptions(
              radiusMeters: _radius,
              alarmSound: _alarmSound,
            ),
          ),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
