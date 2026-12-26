/// 요일 상수 정의
class Weekday {
  static const int monday = 1;
  static const int tuesday = 2;
  static const int wednesday = 3;
  static const int thursday = 4;
  static const int friday = 5;
  static const int saturday = 6;
  static const int sunday = 7;

  /// 요일 이름 가져오기
  static String getName(int weekday) {
    switch (weekday) {
      case monday:
        return '\uc6d4';
      case tuesday:
        return '\ud654';
      case wednesday:
        return '\uc218';
      case thursday:
        return '\ubaa9';
      case friday:
        return '\uae08';
      case saturday:
        return '\ud1a0';
      case sunday:
        return '\uc77c';
      default:
        return '?';
    }
  }
}

/// 자동 알람 모델 - 정해진 시간/요일에 자동으로 실행되는 알람
class AutoAlarm {
  /// 알람 고유 ID
  final String id;

  /// 버스 노선 번호
  final String routeNo;

  /// 정류장 이름
  final String stationName;

  /// 정류장 ID
  final String stationId;

  /// 노선 ID
  final String routeId;

  /// 알람 시간 (시)
  final int hour;

  /// 알람 시간 (분)
  final int minute;

  /// 반복 요일 (1-7, 월-일)
  final List<int> repeatDays;

  /// 주말 제외 여부
  final bool excludeWeekends;

  /// 공휴일 제외 여부
  final bool excludeHolidays;

  /// 활성화 여부
  final bool isActive;

  /// TTS 사용 여부
  final bool useTTS;

  /// 무음 여부. true면 음성·알람음·진동 없이 알림만 표시한다([vibrate] 제외).
  final bool silent;

  /// 진동 알림 여부. silent와 함께 쓰며, 소리 없이 진동으로 알린다.
  final bool vibrate;
  final bool isCommuteAlarm;

  /// 생성자
  AutoAlarm({
    required this.id,
    required this.routeNo,
    required this.stationName,
    required this.stationId,
    required this.routeId,
    required this.hour,
    required this.minute,
    required this.repeatDays,
    this.excludeWeekends = false,
    this.excludeHolidays = false,
    this.isActive = true,
    this.useTTS = true,
    this.silent = false,
    this.vibrate = false,
    this.isCommuteAlarm = true,
  });

  /// JSON에서 객체 생성
  factory AutoAlarm.fromJson(Map<String, dynamic> json) {
    // repeatDays가 문자열인 경우 처리 (레거시 데이터 지원)
    List<int> parsedRepeatDays;
    if (json['repeatDays'] is String) {
      parsedRepeatDays = (json['repeatDays'] as String)
          .split(',')
          .map((day) => int.tryParse(day.trim()) ?? 0)
          .where((day) => day > 0 && day <= 7)
          .toList();
    } else if (json['repeatDays'] is List) {
      parsedRepeatDays = (json['repeatDays'] as List)
          .map((day) => day is int ? day : int.tryParse(day.toString()) ?? 0)
          .where((day) => day > 0 && day <= 7)
          .toList();
    } else {
      parsedRepeatDays = [];
    }

    DateTime? scheduledTime;
    if (json['scheduledTime'] != null) {
      if (json['scheduledTime'] is String) {
        scheduledTime = DateTime.parse(json['scheduledTime']);
      } else if (json['scheduledTime'] is DateTime) {
        scheduledTime = json['scheduledTime'];
      }
    }

    return AutoAlarm(
      id: json['id'] ?? DateTime.now().millisecondsSinceEpoch.toString(),
      routeNo: json['routeNo'] ?? '',
      stationName: json['stationName'] ?? '',
      stationId: json['stationId'] ?? '',
      routeId: json['routeId'] ?? '',
      hour: scheduledTime?.hour ?? json['hour'] ?? 8,
      minute: scheduledTime?.minute ?? json['minute'] ?? 0,
      repeatDays: parsedRepeatDays,
      excludeWeekends: json['excludeWeekends'] ?? false,
      excludeHolidays: json['excludeHolidays'] ?? false,
      isActive: json['isActive'] ?? true,
      useTTS: json['useTTS'] ?? true,
      silent: json['silent'] ?? false,
      vibrate: json['vibrate'] ?? false,
      isCommuteAlarm: json['isCommuteAlarm'] ?? true,
    );
  }

  /// JSON으로 변환
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'routeNo': routeNo,
      'stationName': stationName,
      'stationId': stationId,
      'routeId': routeId,
      'hour': hour,
      'minute': minute,
      'repeatDays': repeatDays,
      'excludeWeekends': excludeWeekends,
      'excludeHolidays': excludeHolidays,
      'isActive': isActive,
      'useTTS': useTTS,
      'silent': silent,
      'vibrate': vibrate,
      'isCommuteAlarm': isCommuteAlarm,
      'scheduledTime': getNextAlarmTime(holidays: null)?.toIso8601String(),
    };
  }

  /// 스케줄된 시간 [DateTime] 객체
  DateTime get scheduledTime {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day, hour, minute);
  }

  /// 시간 포맷 (HH:MM)
  String getFormattedTime() {
    return '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
  }

  /// 요일 문자열 (예: 월,화,금)
  String getFormattedWeekdays() {
    return repeatDays.map((day) => Weekday.getName(day)).join(',');
  }

  /// 알람 설명 문자열
  String getDescription() {
    return '${getFormattedTime()} [${getFormattedWeekdays()}] $routeNo번 버스, $stationName';
  }

  /// 다음 알람 시간 계산 (공휴일 목록을 선택적으로 받아 처리)
  DateTime? getNextAlarmTime({List<DateTime>? holidays}) {
    final now = DateTime.now();

    if (repeatDays.isEmpty) {
      DateTime candidate = DateTime(
        now.year,
        now.month,
        now.day,
        hour,
        minute,
      );

      if (!candidate.isAfter(now)) {
        candidate = candidate.add(const Duration(days: 1));
      }

      if (excludeWeekends || (excludeHolidays && holidays != null)) {
        for (int i = 0; i < 7; i++) {
          bool isValid = true;
          
          if (excludeWeekends && (candidate.weekday == 6 || candidate.weekday == 7)) {
            isValid = false;
          }
          
          if (excludeHolidays && holidays != null && isValid) {
            if (holidays.any((h) => h.year == candidate.year && h.month == candidate.month && h.day == candidate.day)) {
              isValid = false;
            }
          }

          if (isValid) {
            return candidate;
          }
          candidate = candidate.add(const Duration(days: 1));
        }
      }

      return candidate;
    }

    // 오늘 요일이 반복 요일에 포함되는지 확인
    if (repeatDays.contains(now.weekday)) {
      // 주말 제외 옵션 확인
      // 공휴일 제외 옵션 및 공휴일 여부 확인
      bool isHoliday = false;
      if (excludeHolidays && holidays != null) {
         isHoliday = holidays.any((h) => h.year == now.year && h.month == now.month && h.day == now.day);
      }

      // 주말이거나 공휴일이면 다음 평일/비휴일 찾기
      bool isWeekend = now.weekday == 6 || now.weekday == 7;
      if ((excludeWeekends && isWeekend) || (excludeHolidays && isHoliday)) {
        return _findNextValidDay(now, holidays: holidays);
      }

      // 오늘 알람 시간 생성
      final todayAlarm = DateTime(
        now.year,
        now.month,
        now.day,
        hour,
        minute,
      );

      // 아직 알람 시간이 지나지 않았으면 오늘 알람 반환
      if (todayAlarm.isAfter(now)) {
        return todayAlarm;
      }
    }

    return _findNextValidDay(now, holidays: holidays);
  }

  /// 다음 유효한 알람 요일 찾기
  DateTime? _findNextValidDay(DateTime now, {List<DateTime>? holidays}) {
    // 넉넉하게 30일 이내에서 다음 알람 찾기
    for (int i = 1; i <= 30; i++) {
      final nextDate = now.add(Duration(days: i));

      // 반복 요일이 지정되어 있으면 그 요일에 포함되는지 확인
      if (repeatDays.isNotEmpty && !repeatDays.contains(nextDate.weekday)) {
        continue;
      }

      // 주말 제외 옵션 확인
      if (excludeWeekends && (nextDate.weekday == 6 || nextDate.weekday == 7)) {
        continue;
      }

      // 공휴일 제외 옵션 확인
      if (excludeHolidays && holidays != null) {
        bool isHoliday = holidays.any((h) => h.year == nextDate.year && h.month == nextDate.month && h.day == nextDate.day);
        if (isHoliday) {
          continue;
        }
      }

      return DateTime(
        nextDate.year,
        nextDate.month,
        nextDate.day,
        hour,
        minute,
      );
    }

    // 반복 요일이 설정되어 있지 않은 경우
    return null;
  }

  /// 복사본 생성 with 일부 필드 변경
  AutoAlarm copyWith({
    String? id,
    String? routeNo,
    String? stationName,
    String? stationId,
    String? routeId,
    int? hour,
    int? minute,
    List<int>? repeatDays,
    bool? excludeWeekends,
    bool? excludeHolidays,
    bool? isActive,
    bool? useTTS,
    bool? silent,
    bool? vibrate,
    bool? isCommuteAlarm,
  }) {
    return AutoAlarm(
      id: id ?? this.id,
      routeNo: routeNo ?? this.routeNo,
      stationName: stationName ?? this.stationName,
      stationId: stationId ?? this.stationId,
      routeId: routeId ?? this.routeId,
      hour: hour ?? this.hour,
      minute: minute ?? this.minute,
      repeatDays: repeatDays ?? this.repeatDays,
      excludeWeekends: excludeWeekends ?? this.excludeWeekends,
      excludeHolidays: excludeHolidays ?? this.excludeHolidays,
      isActive: isActive ?? this.isActive,
      useTTS: useTTS ?? this.useTTS,
      silent: silent ?? this.silent,
      vibrate: vibrate ?? this.vibrate,
      isCommuteAlarm: isCommuteAlarm ?? this.isCommuteAlarm,
    );
  }

  @override
  String toString() {
    return 'AutoAlarm{id: $id, routeNo: $routeNo, stationName: $stationName, time: ${getFormattedTime()}, days: ${getFormattedWeekdays()}}';
  }
}
