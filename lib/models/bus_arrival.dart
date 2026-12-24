import 'bus_info.dart';

class BusArrival {
  final String routeNo;
  final String routeId;
  final List<BusInfo> busInfoList;
  final String direction;

  BusArrival({
    required this.routeNo,
    required this.routeId,
    required this.busInfoList,
    this.direction = '',
  });

  factory BusArrival.fromJson(Map<String, dynamic> json) {
    final List<dynamic> busList = json['busInfoList'] ?? [];

    return BusArrival(
      routeNo: (json['routeNo'] ?? '').toString(),
      routeId: (json['routeId'] ?? '').toString(),
      busInfoList: busList.map((info) => BusInfo.fromJson(info)).toList(),
      direction: (json['direction'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'routeNo': routeNo,
      'routeId': routeId,
      'busInfoList': busInfoList.map((info) => info.toJson()).toList(),
      'direction': direction,
    };
  }

  BusInfo? get firstBus => busInfoList.isNotEmpty ? busInfoList[0] : null;

  BusInfo? get secondBus => busInfoList.length > 1 ? busInfoList[1] : null;

  /// 화면에 쓸 방향. BIS의 내부 코드('0', '1')는 뜻이 없으므로 비운다.
  String get directionText =>
      RegExp(r'^\d*$').hasMatch(direction.trim()) ? '' : direction.trim();

  bool get hasArrival => busInfoList.isNotEmpty;

  bool get hasLowFloorBus => busInfoList.any((bus) => bus.isLowFloor);

  bool get hasArrivalInfo =>
      busInfoList.any((bus) => !bus.isOutOfService && bus.getRemainingMinutes() > 0);

  int getFirstArrivalMinutes() {
    return firstBus?.getRemainingMinutes() ?? 0;
  }

  static String _arrivalTimeText(BusInfo bus) {
    if (bus.isOutOfService) return '운행 종료';
    final minutes = bus.getRemainingMinutes();
    if (minutes < 0) return '운행 종료';
    if (minutes == 0) return '곧 도착';
    return '$minutes분';
  }

  String getFirstArrivalTimeText() {
    final first = firstBus;
    if (first == null) return '도착 정보 없음';
    return _arrivalTimeText(first);
  }

  String getSecondArrivalTimeText() {
    final second = secondBus;
    if (second == null) return '';
    return _arrivalTimeText(second);
  }

  String getSummaryText() {
    if (!hasArrival) {
      return '도착 예정 버스 없음';
    }

    final first = getFirstArrivalTimeText();
    final second = getSecondArrivalTimeText();

    if (second.isEmpty) {
      return first;
    }
    return '$first, $second';
  }

  BusArrival copyWith({
    String? routeNo,
    String? routeId,
    List<BusInfo>? busInfoList,
    String? direction,
  }) {
    return BusArrival(
      routeNo: routeNo ?? this.routeNo,
      routeId: routeId ?? this.routeId,
      busInfoList: busInfoList ?? this.busInfoList,
      direction: direction ?? this.direction,
    );
  }

  @override
  String toString() {
    return 'BusArrival{routeNo: $routeNo, routeId: $routeId, busCount: ${busInfoList.length}}';
  }
}
