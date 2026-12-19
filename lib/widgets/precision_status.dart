/// Only a successful empty operator roster means there are no listed vehicles.
/// A map fix can be valid even when its route segment cannot be identified.
String precisionStatus({
  required bool enabled,
  required bool loaded,
  required bool failed,
  required int listed,
  required int located,
  int? placed,
}) {
  if (!enabled) return '위치 조회 꺼짐';
  if (failed) {
    return located > 0 ? '위치 $located대 표시 · 일부 갱신 실패' : '초정밀 위치를 갱신하지 못했어요';
  }
  if (!loaded) return '차량 위치 확인 중';
  if (listed == 0) return '현재 운행 차량 없음';
  if (located == 0) return '운행 $listed대 · 표시할 최신 위치 없음';
  if (placed != null && placed < located) {
    return '목록 $placed대 · 지도 $located대';
  }
  return listed > located
      ? '초정밀 위치 $located/$listed대 확인'
      : '초정밀 $located대 · 실시간';
}

/// A healthy empty direct roster is a result, not a reason to poll another feed.
bool needsStandardPositionFallback({
  required bool precisionEnabled,
  required bool loaded,
  required bool failed,
  required int listed,
  required int located,
}) => !precisionEnabled || (loaded && located == 0 && (failed || listed > 0));
