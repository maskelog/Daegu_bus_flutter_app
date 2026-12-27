# 대구 버스 앱 개발 일지 (아카이브)

> 2026-07-03: AGENTS.md와 GEMINI.md에 쌓여 있던 개발 기록을 이 파일로 이전.
> 2026-07-05: 두 기록에 중복 수록되어 있던 2026-01-28 1~4차 섹션(구 AGENTS.md 쪽)을 제거.
> 폐기된 접근 방식의 엔트리에는 `⚠️ 폐기됨` 표시를 추가.
>
> 이 파일은 시간순 append-only 로그다. "지금 무엇이 참인가"는 [docs/topics/](topics/)의
> 주제별 문서를 먼저 볼 것 (목록: [docs/index.md](index.md)).

---

<!-- ===== 이하: 구 GEMINI.md 전문 ===== -->

# 대구 버스 앱 개발 기록


## 2026-01-28: Android 16 Live Update 알림 구현

> ⚠️ **폐기됨 (2026-02-16)**: 이 엔트리의 Reflection + `Notification.Builder` 접근은
> `NotificationCompat.Builder` 전환으로 전면 교체됨. 현행 구현은
> [topics/live-update-notification.md](topics/live-update-notification.md) 참조.

### 목표
Android 16의 Live Updates 기능을 사용하여 버스 알림에 실시간 업데이트 표시 (버스 아이콘이 Live Update 영역에 표시되도록)

### 참고 자료
- https://github.com/android/platform-samples/tree/main/samples/user-interface/live-updates/src/main

### 수정된 파일

#### 1. `android/app/build.gradle`
- `compileSdk`: `flutter.compileSdkVersion` → `36` (Android 16 지원)
- `targetSdk`: `flutter.targetSdkVersion` → `36` (Android 16 지원)
- `androidx.core:core-ktx`: `1.9.0` → `1.15.0` (최신 버전)

#### 2. `android/app/src/main/kotlin/com/example/daegu_bus_app/utils/NotificationHandler.kt`

##### Live Update 핵심 API 추가 (Reflection 사용)
Android 16 API가 아직 SDK에 공개되지 않아 Reflection으로 호출:

```kotlin
// setRequestPromotedOngoing(true) - Live Update 활성화 핵심
try {
    val setRequestPromotedOngoingMethod = nativeBuilder.javaClass.getMethod(
        "setRequestPromotedOngoing", Boolean::class.javaPrimitiveType
    )
    setRequestPromotedOngoingMethod.invoke(nativeBuilder, true)
    Log.d(TAG, "✅ setRequestPromotedOngoing(true) 호출 성공")
} catch (e: NoSuchMethodException) {
    Log.w(TAG, "⚠️ setRequestPromotedOngoing 메서드 없음 (Android 16 미만)")
} catch (e: Exception) {
    Log.e(TAG, "❌ setRequestPromotedOngoing 호출 실패: ${e.message}")
}

// setShortCriticalText(chipText) - 상태 칩 텍스트
try {
    val setShortCriticalTextMethod = nativeBuilder.javaClass.getMethod(
        "setShortCriticalText", CharSequence::class.java
    )
    setShortCriticalTextMethod.invoke(nativeBuilder, chipText)
    Log.d(TAG, "✅ setShortCriticalText('$chipText') 호출 성공")
} catch (e: NoSuchMethodException) {
    Log.w(TAG, "⚠️ setShortCriticalText 메서드 없음 (Android 16 미만)")
} catch (e: Exception) {
    Log.e(TAG, "❌ setShortCriticalText 호출 실패: ${e.message}")
}
```

##### 알림 카테고리 추가
```kotlin
.setCategory(Notification.CATEGORY_PROGRESS)
```

##### 아이콘 생성 함수 개선 (`createColoredBusIcon`)
Live Update 영역에 아이콘이 잘 보이도록 최적화:
- 아이콘 크기: 48x48dp (Live Update 권장 크기)
- 원형 배경 + 흰색 아이콘으로 변경
- `ic_bus_large.png` 우선 사용

```kotlin
private fun createColoredBusIcon(context: Context, color: Int, busNo: String): android.graphics.Bitmap? {
    try {
        val density = context.resources.displayMetrics.density
        val iconSizePx = (48 * density).toInt()

        val drawable = ContextCompat.getDrawable(context, R.drawable.ic_bus_large)
            ?: ContextCompat.getDrawable(context, R.drawable.ic_bus_notification)
            ?: return null

        val bitmap = android.graphics.Bitmap.createBitmap(
            iconSizePx, iconSizePx, android.graphics.Bitmap.Config.ARGB_8888
        )
        val canvas = android.graphics.Canvas(bitmap)

        // 원형 배경 그리기
        val paint = android.graphics.Paint().apply {
            this.color = color
            isAntiAlias = true
            style = android.graphics.Paint.Style.FILL
        }
        canvas.drawCircle(iconSizePx / 2f, iconSizePx / 2f, iconSizePx / 2f - 2 * density, paint)

        // 아이콘 그리기 (흰색)
        val iconPadding = (8 * density).toInt()
        drawable.setBounds(iconPadding, iconPadding, iconSizePx - iconPadding, iconSizePx - iconPadding)
        drawable.setTint(android.graphics.Color.WHITE)
        drawable.draw(canvas)

        return bitmap
    } catch (e: Exception) {
        Log.e(TAG, "버스 아이콘 생성 실패: ${e.message}")
        return null
    }
}
```

##### 플래그 설정 방식 수정 (Kotlin 컴파일 오류 해결)
```kotlin
// 수정 전 (컴파일 오류)
builtNotification.flags = builtNotification.flags or
    Notification.FLAG_ONGOING_EVENT or ...

// 수정 후
val liveUpdateFlags = Notification.FLAG_ONGOING_EVENT or
    Notification.FLAG_NO_CLEAR or
    Notification.FLAG_FOREGROUND_SERVICE or
    0x00000080 // FLAG_PROMOTED_ONGOING (Android 16+)
builtNotification.flags = builtNotification.flags or liveUpdateFlags
```

### Live Update 작동 조건 (Android 16+)
1. `setOngoing(true)` - 진행 중인 알림
2. `setRequestPromotedOngoing(true)` - Live Update 승격 요청
3. `setShortCriticalText()` - 상태 칩 텍스트 (예: "5분")
4. `setProgress()` - 진행 바
5. `setLargeIcon()` - 아이콘
6. `setCategory(Notification.CATEGORY_PROGRESS)` - 카테고리

---

## 2026-01-28 (2차): ProgressStyle로 버스 아이콘 진행 바 이동 구현

> ⚠️ **폐기됨 (2026-02-16)**: Reflection 기반 네이티브 `Notification.ProgressStyle`은
> `NotificationCompat.ProgressStyle` 직접 호출로 교체됨.
> [topics/live-update-notification.md](topics/live-update-notification.md) 참조.

### 문제
- 버스 아이콘이 오른쪽 Large Icon 위치에만 표시됨
- 진행 바 위에서 버스 아이콘이 이동하지 않음

### 해결: `Notification.ProgressStyle` 사용

#### 핵심 변경 사항

##### 1. `InboxStyle` 제거 → `ProgressStyle` 사용
```kotlin
// 기존: InboxStyle (여러 줄 텍스트)
.setStyle(Notification.InboxStyle()...)

// 변경: ProgressStyle (진행 바 + 트래커 아이콘)
val progressStyleClass = Class.forName("android.app.Notification\$ProgressStyle")
val progressStyle = progressStyleClass.getConstructor().newInstance()
```

##### 2. `setProgressTrackerIcon()` - 버스 아이콘이 진행 바 위에서 이동!
```kotlin
val busIcon = android.graphics.drawable.Icon.createWithResource(context, R.drawable.ic_bus_large)
val setProgressTrackerIconMethod = progressStyleClass.getMethod(
    "setProgressTrackerIcon", android.graphics.drawable.Icon::class.java
)
setProgressTrackerIconMethod.invoke(progressStyle, busIcon)
```

##### 3. `setProgressSegments()` - 구간별 색상 표시
```kotlin
val segmentClass = Class.forName("android.app.Notification\$ProgressStyle\$Segment")
val segmentConstructor = segmentClass.getConstructor(Int::class.javaPrimitiveType)
val setColorMethod = segmentClass.getMethod("setColor", Int::class.javaPrimitiveType)

// 진행된 구간 (버스 색상)
val segment1 = segmentConstructor.newInstance(progress)
setColorMethod.invoke(segment1, busTypeColor)

// 남은 구간 (회색)
val segment2 = segmentConstructor.newInstance(maxMinutes - progress)
setColorMethod.invoke(segment2, 0xFFE0E0E0.toInt())

val segments = listOf(segment1, segment2)
progressStyleClass.getMethod("setProgressSegments", List::class.java)
    .invoke(progressStyle, segments)
```

##### 4. `setProgressPoints()` - 출발/도착 지점 표시
```kotlin
val pointClass = Class.forName("android.app.Notification\$ProgressStyle\$Point")
val pointConstructor = pointClass.getConstructor(Int::class.javaPrimitiveType)

// 시작점 (초록)
val startPoint = pointConstructor.newInstance(0)
pointClass.getMethod("setColor", Int::class.javaPrimitiveType)
    .invoke(startPoint, 0xFF4CAF50.toInt())

// 도착점 (주황)
val endPoint = pointConstructor.newInstance(maxMinutes)
pointClass.getMethod("setColor", Int::class.javaPrimitiveType)
    .invoke(endPoint, 0xFFFF5722.toInt())

progressStyleClass.getMethod("setProgressPoints", List::class.java)
    .invoke(progressStyle, listOf(startPoint, endPoint))
```

##### 5. 여러 버스 추적 시 subText에 요약 표시
```kotlin
val summaryText = if (activeTrackings.size > 1) {
    activeTrackings.values.drop(1).take(3).joinToString(" | ") { info ->
        "${info.busNo}: ${timeStr}"
    }
} else null
nativeBuilder.setSubText(summaryText)
```

### 참고 자료
- [Progress-centric notifications | Android Developers](https://developer.android.com/about/versions/16/features/progress-centric-notifications)
- [Create a progress-centric notification | Android Developers](https://developer.android.com/develop/ui/views/notifications/progress-centric)

### 예상 결과
```
┌─────────────────────────────────────────┐
│ 🚌  버스 알람 추적 중 (13:45:30)        │
│ 410번 (대구삼성창조캠퍼스4): 14분       │
│                                         │
│ ●━━━━━━━━━🚌━━━━━━━━━●                  │
│ 출발        ↑         도착             │
│       버스 아이콘 이동                   │
└─────────────────────────────────────────┘
```

### 로그 확인
```
✅ ProgressStyle.setProgress(16) 호출 성공
✅ ProgressStyle.setProgressTrackerIcon() 호출 성공 - 버스 아이콘 설정됨
✅ ProgressStyle.setProgressSegments() 호출 성공
✅ ProgressStyle.setProgressPoints() 호출 성공
✅ nativeBuilder.setStyle(ProgressStyle) 호출 성공
🎯 Live Update 설정 완료:
   - ProgressStyle: 사용됨
   - setProgressTrackerIcon: 버스 아이콘 (진행 바 위 이동)
   - setProgress: 16/30
   - setShortCriticalText: '14분'
   - SDK Version: 36
```

---

## 2026-01-28 (3차): 버스 트래커 아이콘 및 알람 재시작 개선

### 1. 버스 트래커 아이콘 추가

#### 새 파일: `android/app/src/main/res/drawable/ic_bus_tracker.xml`
- 72dp 크기의 파란색 버스 Vector Drawable
- Live Update 진행 바에서 이동하는 트래커 아이콘으로 사용
- 회색 상단 + 파란색 하단 + 검은색 창문 + 노란색 라이트

```xml
<vector android:width="72dp" android:height="72dp" ...>
    <!-- 버스 상단 (회색) -->
    <path android:fillColor="#D1D3D3" ... />
    <!-- 버스 하단 (파란색) -->
    <path android:fillColor="#000FE6" ... />
    <!-- 창문들 -->
    <path android:fillColor="#333E48" ... />
    <!-- 라이트 -->
    <path android:fillColor="#FFB819" ... />
</vector>
```

#### NotificationHandler.kt 수정
```kotlin
// 단일 흰색 버스 아이콘 사용
val busIcon = android.graphics.drawable.Icon.createWithResource(context, R.drawable.ic_bus_tracker)
```

### 2. 알람 재시작 방지 시간 단축

#### 문제
- 알람 해제 후 다른 버스 클릭 시 바로 알람이 생성되지 않음
- 30초간 재시작 방지 로직이 너무 김

#### 수정: `BusAlertService.kt` (라인 144)
```kotlin
// 이전: 30초간 재시작 방지
private val RESTART_PREVENTION_DURATION = 30000L

// 수정: 3초로 단축
private val RESTART_PREVENTION_DURATION = 3000L
```

#### 결과
- 알람 해제 후 3초 후에 바로 다른 버스 알람 시작 가능

---

## 2026-01-28 (4차): 홈 화면 및 즐겨찾기 화면 UI 개선

### 목표
Material 3 디자인 원칙에 따라 홈 화면과 즐겨찾기 화면의 UI를 개선하여 더 직관적이고 시각적으로 풍부한 사용자 경험 제공

### 수정된 파일

#### 1. `lib/screens/home_screen.dart`

##### 섹션 헤더 개선
아이콘과 함께 섹션 제목 표시:
```dart
Widget _buildSectionHeader({
  required String title,
  required IconData icon,
  required Color iconColor,
}) {
  return Row(
    children: [
      Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: iconColor.withOpacity(0.12),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(icon, size: 16, color: iconColor),
      ),
      const SizedBox(width: 10),
      Text(title, style: TextStyle(fontWeight: FontWeight.w700)),
    ],
  );
}
```

##### 근처 정류장 카드 개선
- 빈 상태: 로딩 인디케이터와 메시지 표시
- 선택된 정류장 하이라이트 (primaryContainer 배경, 그림자 효과)
- 각 정류장 카드에 첫 번째 버스 도착 정보 미리보기 표시
- 애니메이션 효과 (AnimatedContainer)

##### 즐겨찾기 버스 목록 개선
- 빈 상태: 그라데이션 배경 + 아이콘 + 안내 메시지
- 카드 진입 애니메이션 (TweenAnimationBuilder, staggered effect)
- 그라데이션 노선 번호 배지 + 그림자 효과
- 3분 이내 도착 버스 강조 표시 (빨간색 테두리 + 배지)
- 햅틱 피드백 (HapticFeedback.lightImpact)
- 이어폰 알람 아이콘 변경 (schedule → headphones_rounded)

#### 2. `lib/screens/favorites_screen.dart`

##### 헤더 섹션 개선
- 그라데이션 별 아이콘 배지 + 그림자 효과
- 즐겨찾기 개수 표시
- FilledButton.tonalIcon 스타일 "추가" 버튼

##### 빈 상태 디자인
- 동심원 원형 배경 + 별 아이콘
- 안내 메시지 + "버스 추가하기" 버튼

##### 즐겨찾기 카드 개선
- 2행 레이아웃: 노선/정류장 정보 + 시간/액션
- 카드 진입 애니메이션 (TweenAnimationBuilder)
- 그라데이션 노선 배지 + 그림자
- 시간 표시 컨테이너:
  - 도착 임박: errorContainer 배경
  - 운행 종료: surfaceContainerHigh 배경
  - 일반: primaryContainer 배경
- 위치 아이콘과 함께 현재 정류장 표시
- 액션 버튼 배경색 추가

##### 한글 인코딩 수정
- `'?? ?? ??'` → `'도착 정보 없음'`
- `'?? ??'` → `'운행 종료'`
- `'? ??'` → `'곧 도착'`
- `'${minutes}?'` → `'$minutes분'`

### 디자인 특징
1. **시각적 계층**: 섹션별 아이콘 헤더, 그라데이션 배지
2. **상태 피드백**: 도착 임박 강조, 빈 상태 안내
3. **애니메이션**: 카드 진입 효과, 선택 하이라이트
4. **접근성**: 햅틱 피드백, 충분한 터치 영역

---

## 2026-02-05: 홈 화면과 노티피케이션 버스 정보 동기화 문제

### 🚨 문제 상황
홈 스크린에 표시되는 버스 도착 시간과 알림(Notification)에 표시되는 버스 도착 시간이 서로 다름
- **홈 스크린**: Flutter에서 실시간 API로 가져온 최신 데이터
- **노티피케이션**: Android Native (BusAlertService.kt)에서 별도로 관리하는 데이터

### 🔍 원인 분석
1. **데이터 소스 분리**
   - Flutter: `BusApiService` (Dart)로 버스 정보 fetch
   - Native: `BusApiService` (Kotlin)로 버스 정보 fetch
   - 두 서비스가 독립적으로 API 호출 → **동기화 안 됨**

2. **업데이트 타이밍 불일치**
   - Flutter: 화면이 보일 때마다 refresh
   - Native: 백그라운드 주기적 업데이트 (독립 타이머)
   - **같은 시점에 다른 데이터 표시 가능**

3. **캐싱 전략 차이**
   - Flutter: UI 즉시 업데이트
   - Native: `TrackingInfo.lastBusInfo` 캐시 사용
   - **캐시 불일치로 구버전 데이터 표시**

### 🎯 해결 방안

#### 방안 1: Flutter → Native 실시간 업데이트 (권장)
Flutter에서 버스 정보를 가져올 때마다 Native로 업데이트 전송

**장점:**
- Flutter가 단일 진실 공급원(Single Source of Truth)
- Native는 최신 정보만 표시
- Native API 호출 횟수 감소 (배터리 절약)

**구현 방법:**
```dart
// lib/screens/home_screen.dart 또는 bus_info 갱신 지점
Future<void> _refreshBusArrivals() async {
  final arrivals = await busApiService.getBusArrivalInfo(...);
  
  // 각 버스 정보를 Native로 전송
  for (var arrival in arrivals) {
    await _methodChannel.invokeMethod('updateBusInfo', {
      'routeId': arrival.routeId,
      'busNo': arrival.routeNo,
      'stationName': stationName,
      'remainingMinutes': arrival.remainingMinutes,
      'currentStation': arrival.currentStation,
      'estimatedTime': arrival.estimatedTime,
      'isLowFloor': arrival.isLowFloor,
    });
  }
}
```

```kotlin
// BusAlertService.kt
fun updateBusInfoFromFlutter(
    routeId: String,
    busNo: String,
    stationName: String,
    remainingMinutes: Int,
    currentStation: String?,
    estimatedTime: String?,
    isLowFloor: Boolean
) {
    val trackingInfo = activeTrackings[routeId] ?: return
    
    // BusInfo 업데이트
    trackingInfo.lastBusInfo = BusInfo(
        currentStation = currentStation ?: "정보 없음",
        estimatedTime = estimatedTime ?: "${remainingMinutes}분",
        remainingStops = "0",
        busNumber = busNo,
        isLowFloor = isLowFloor
    )
    
    // 노티피케이션 즉시 갱신
    updateForegroundNotification()
    
    Log.d(TAG, "✅ Flutter에서 버스 정보 업데이트: $busNo, $remainingMinutes분")
}
```

#### 방안 2: 공통 데이터 소스 사용
Native API만 사용하고 Flutter는 Native에서 데이터 가져오기

**장점:**
- 단일 API 호출로 일관성 보장
- 데이터 흐름이 단순함

**단점:**
- Flutter UI가 Native에 의존
- 화면 갱신이 느릴 수 있음

#### 방안 3: 이벤트 기반 동기화
Native가 업데이트하면 Flutter에 이벤트 전송, Flutter가 업데이트하면 Native에 이벤트 전송

**장점:**
- 양방향 동기화
- 실시간성 보장

**단점:**
- 구현 복잡도 증가
- 순환 업데이트 위험

### ✅ 권장 솔루션: 방안 1 구현
1. **Flutter 측 수정**
   - `bus_api_service.dart`에서 버스 정보 fetch 후 Native로 전송
   - `home_screen.dart`, `favorites_screen.dart` 등 버스 정보 표시 화면 모두 적용

2. **Native 측 수정**
   - `MainActivity.kt`에 `updateBusInfo` 메서드 추가
   - `BusAlertService.kt`에 `updateBusInfoFromFlutter()` 함수 추가
   - 받은 데이터로 `activeTrackings[routeId].lastBusInfo` 업데이트
   - 즉시 `updateForegroundNotification()` 호출

3. **나우바(Now Bar) 지원**
   - Android 16의 Now Bar는 Live Update 알림을 우선 표시
   - `setRequestPromotedOngoing(true)` 이미 설정됨
   - 최신 버스 정보만 제공하면 Now Bar에 자동 반영

### 📝 구현 체크리스트
- [x] Flutter `BusApiService`에 Native 업데이트 로직 추가
- [x] `MainActivity.kt`에 `updateBusInfo` 메서드 채널 핸들러 추가
- [x] `BusAlertService.kt`에 `updateBusInfoFromFlutter()` 구현
- [ ] 홈 스크린 버스 정보 갱신 시 Native 호출 추가 (getBusArrivalByRouteId에서 자동 호출)
- [ ] 즐겨찾기 화면 버스 정보 갱신 시 Native 호출 추가 (getBusArrivalByRouteId 사용 시 자동 호출)
- [ ] 자동 알람 갱신 시 Native 호출 추가
- [ ] 테스트: 홈 화면과 노티피케이션 시간 일치 확인
- [ ] 테스트: Now Bar 표시 확인 (Android 16+)

### 🎯 기대 효과
1. **데이터 일관성**: 모든 화면에서 동일한 버스 정보 표시
2. **사용자 신뢰**: 홈 화면과 알림이 항상 일치
3. **Now Bar 지원**: Android 16+에서 최신 정보 실시간 표시
4. **배터리 절약**: Native API 호출 감소 (Flutter가 대신 호출)

---

## 2026-02-05 (2차): Now Bar 상태 칩 카운트다운 수정

> ⚠️ **부분 폐기 (2026-02-16)**: `setWhen(미래 시간)` 원칙과 Now Bar 작동 조건 정리는 여전히 유효하나,
> Reflection 기반 구현 코드는 `NotificationCompat.Builder` 직접 호출로 교체됨.

### 문제
- Android 16 Now Bar에서 상태 칩이 표시되지 않음
- 버스 도착 시간 카운트다운이 작동하지 않음

### 원인
1. **setWhen() 설정 오류**: 현재 시간으로 설정되어 카운트다운 불가
   - 공식 문서: "when 시간이 현재 시간보다 2분 이상 후여야 카운트다운 표시"
2. **API 호출 순서**: `setRequestPromotedOngoing`을 ProgressStyle 설정 후에 호출

### 해결 방법

#### 1. `setWhen()` 수정 - 버스 도착 예정 시간으로 설정
```kotlin
// 수정 전
.setWhen(System.currentTimeMillis())

// 수정 후
val remainingMinutes = busInfo?.getRemainingMinutes() ?: 0
val arrivalTimeMillis = if (remainingMinutes > 0) {
    System.currentTimeMillis() + (remainingMinutes * 60 * 1000L)
} else {
    System.currentTimeMillis() + 60000L // 1분 후 (곧 도착)
}
nativeBuilder.setWhen(arrivalTimeMillis)
```

#### 2. API 호출 순서 최적화
```kotlin
// 올바른 순서:
// 1. setWhen() 설정
// 2. setRequestPromotedOngoing(true)
// 3. setShortCriticalText()
// 4. ProgressStyle 설정

nativeBuilder.setWhen(arrivalTimeMillis)  // ①

setRequestPromotedOngoingMethod.invoke(nativeBuilder, true)  // ②
setShortCriticalTextMethod.invoke(nativeBuilder, chipText)   // ③

// ProgressStyle 설정  // ④
val progressStyle = progressStyleClass.getConstructor().newInstance()
...
```

### Now Bar 작동 조건 (Android 16+)
✅ **필수 조건**:
1. `setOngoing(true)` - 진행 중인 알림
2. `setRequestPromotedOngoing(true)` - Live Update 승격 요청
3. `setWhen(미래 시간)` - 현재 시간보다 2분 이상 후
4. `setShortCriticalText()` - 상태 칩 텍스트
5. `setSmallIcon()` - 상태 칩 아이콘 (필수)
6. `setCategory(CATEGORY_PROGRESS)` - 진행 중 카테고리

📊 **상태 칩 표시 규칙**:
- 7자 미만: 전체 텍스트 표시
- 텍스트 절반 미만 표시 가능: 아이콘만 표시
- 텍스트 절반 이상 표시 가능: 최대한 많은 텍스트 표시
- 최대 너비: 96dp

⏰ **카운트다운 표시 규칙**:
- `when` 시간이 현재보다 2분 이상 후: "5분" 형식으로 표시
- `when` 시간이 과거: 텍스트 표시 안 됨
- `setUsesChronometer(true)` + `setChronometerCountdown(true)`: 타이머 표시

### 참고 자료
- [실시간 업데이트 알림 만들기 | Android Developers](https://developer.android.com/develop/ui/views/notifications/live-update?hl=ko)

---

## 2026-02-05 (3차): Live Update 알림 승격 가능성 확인 및 설정 바로가기 추가

> ⚠️ **폐기됨 (2026-02-16)**: 여기서 사용한 Settings 인텐트
> `ACTION_MANAGE_APP_PROMOTED_NOTIFICATIONS`는 잘못된 값 —
> `Settings.ACTION_APP_NOTIFICATION_PROMOTION_SETTINGS` + `EXTRA_APP_PACKAGE`로 교체됨.
> Reflection 호출도 직접 API 호출로 교체됨.

### 목표
- Android 16 Live Update 알림의 승격 가능 여부를 확인하고 로깅하여 디버깅 정보 강화
- 사용자가 앱의 Live Update 기능을 비활성화한 경우, 설정으로 바로 이동할 수 있는 액션 추가

### 수정된 파일
#### `android/app/src/main/kotlin/com/example/daegu_bus_app/utils/NotificationHandler.kt`

##### 1. Live Update 승격 가능성 로깅 추가
- `NotificationManager.canPostPromotedNotifications()`: 앱이 승격 알림을 게시할 수 있는지 (사용자 설정 여부) 확인하여 로그에 출력
- `Notification.hasPromotableCharacteristics()`: 생성된 알림 객체가 승격될 수 있는 특성을 가졌는지 확인하여 로그에 출력

```kotlin
// ... (setShortCriticalText 호출 후)
                    // --- Live Update Promotable Characteristics Checks ---
                    val notificationManager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                    val canPostPromoted = try {
                        val method = notificationManager.javaClass.getMethod("canPostPromotedNotifications")
                        method.invoke(notificationManager) as Boolean
                    } catch (e: Exception) {
                        Log.e(TAG, "❌ canPostPromotedNotifications 호출 실패: ${e.message}")
                        false
                    }
                    Log.d(TAG, "📋 NotificationManager.canPostPromotedNotifications(): $canPostPromoted")
// ... (builtNotification 생성 후)
                val builtNotification = nativeBuilder.build()
                val hasPromotableCharacteristics = try {
                    val method = builtNotification.javaClass.getMethod("hasPromotableCharacteristics")
                    method.invoke(builtNotification) as Boolean
                } catch (e: Exception) {
                    Log.e(TAG, "❌ hasPromotableCharacteristics 호출 실패: ${e.message}")
                    false
                }
                Log.d(TAG, "📋 builtNotification.hasPromotableCharacteristics(): $hasPromotableCharacteristics")
```

##### 2. 승격 불가 시 '알림 설정' 액션 추가
- `NotificationManager.canPostPromotedNotifications()` 결과가 `false`일 경우, 알림에 "알림 설정" 액션 버튼을 추가
- 이 버튼 클릭 시 `Settings.ACTION_MANAGE_APP_PROMOTED_NOTIFICATIONS` 인텐트를 통해 앱의 프로모션 알림 설정 화면으로 사용자를 바로 안내

```kotlin
// ... (자동알람 중지 액션 추가 후)
                // Add action to manage promoted notifications if they can't be posted
                if (!canPostPromoted) {
                    try {
                        val manageSettingsIntent = Intent(android.provider.Settings.ACTION_MANAGE_APP_PROMOTED_NOTIFICATIONS).apply {
                            data = android.net.Uri.fromParts("package", context.packageName, null)
                        }
                        val manageSettingsPendingIntent = PendingIntent.getActivity(
                            context,
                            9997, // Unique request code
                            manageSettingsIntent,
                            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                        )
                        nativeBuilder.addAction(Notification.Action.Builder(
                            android.graphics.drawable.Icon.createWithResource(context, R.drawable.ic_cancel), // Temporary icon
                            "알림 설정", // "Notification Settings"
                            manageSettingsPendingIntent
                        ).build())
                        Log.d(TAG, "⚙️ '알림 설정' 액션 추가됨 (Promoted Notifications 비활성화됨)")
                    } catch (e: Exception) {
                        Log.e(TAG, "❌ '알림 설정' 액션 추가 실패: ${e.message}")
                    }
                }
```

#### 4. Samsung One UI 7 및 Android 16 Live Updates 관련 추가 분석

- **삼성 One UI 7 Live Notifications (나우 바)의 제한**: 삼성 One UI 7에 도입된 Live Notifications 및 나우 바 기능은 현재 삼성 화이트리스트 앱 또는 시스템 기능에만 허용됩니다. 일반 앱은 해당 기능을 직접 활용할 수 없습니다.
- **미디어 재생 앱 예외**: AndroidX Media3의 `MediaSessionService`를 사용하는 미디어 재생 앱은 Live Notifications 및 나우 바를 자동으로 지원합니다.
- **Android 16과의 통합**: 삼성은 Android 16의 Live Updates API가 출시되면, 이러한 기능이 플랫폼의 표준 API를 통해 자동으로 지원될 것이라고 언급했습니다. 이는 삼성 고유의 `meta-data` 및 `extras` 설정이 향후에는 필요 없거나, Android 16 기본 API에 통합될 것임을 시사합니다.
- **현재 구현의 정당성**: `NotificationHandler.kt`에서 Android 16의 `setRequestPromotedOngoing()`, `setShortCriticalText()`, `Notification.ProgressStyle` 등 표준 Live Updates API를 리플렉션을 통해 사용하는 현재의 접근 방식은 미래의 Android 표준에 부합하며, Android 16 정식 출시 시 자동으로 삼성 One UI에서도 해당 기능을 활용할 수 있게 될 것입니다. 따라서 현재로서는 삼성 One UI 7에 특화된 별도 구현은 불필요합니다.

---

## 2026-02-05 (4차): Samsung One UI 7 Live Notifications 및 Now Bar 지원 추가

> ⚠️ **부분 폐기 (2026-02-16)**: Samsung extras Bundle 자체는 유지되나,
> `setExtras()`(내부 extras 덮어쓰기 위험)는 `addExtras()`(병합)로 교체됨.

### 목표
- Samsung One UI 7의 Live Notifications 및 Now Bar 지원 추가
- Android 16 표준 API와 Samsung 전용 API를 모두 구현하여 최대 호환성 확보

### 참고 자료
- [Live Notifications and Now Bar in Samsung One UI 7: As developer](https://akexorcist.dev/live-notifications-and-now-bar-in-samsung-one-ui-7-as-developer-en/)

### 구현 내용

#### 1. AndroidManifest.xml - Samsung 지원 선언
```xml
<!-- Samsung One UI 7 Live Notifications and Now Bar 지원 -->
<meta-data android:name="com.samsung.android.support.ongoing_activity" android:value="true" />
```

#### 2. NotificationHandler.kt - Samsung extras Bundle 추가

Samsung One UI 7은 알림에 특별한 extras Bundle을 요구합니다:

```kotlin
val samsungExtras = android.os.Bundle().apply {
    // 필수: Samsung Live Notifications 활성화
    putInt("android.ongoingActivityNoti.style", 1)
    
    // Primary Info (주요 텍스트)
    putString("android.ongoingActivityNoti.primaryInfo", busNo)
    
    // Secondary Info (부가 정보)
    putString("android.ongoingActivityNoti.secondaryInfo", "$stationName: $timeStr")
    
    // Chip 설정 (상태 바 상단 칩)
    putString("android.ongoingActivityNoti.chipExpandedText", timeStr)
    putInt("android.ongoingActivityNoti.chipBgColor", busTypeColor)
    val chipIcon = android.graphics.drawable.Icon.createWithResource(context, R.drawable.ic_bus_notification)
    putParcelable("android.ongoingActivityNoti.chipIcon", chipIcon)
    
    // Progress 정보
    putInt("android.ongoingActivityNoti.progress", progress)
    putInt("android.ongoingActivityNoti.progressMax", maxMinutes)
    
    // Progress 트래커 아이콘
    val trackerIcon = android.graphics.drawable.Icon.createWithResource(context, R.drawable.ic_bus_tracker)
    putParcelable("android.ongoingActivityNoti.progressSegments.icon", trackerIcon)
    putInt("android.ongoingActivityNoti.progressSegments.progressColor", busTypeColor)
    
    // Now Bar 설정 (잠금 화면)
    putString("android.ongoingActivityNoti.nowbarPrimaryInfo", busNo)
    putString("android.ongoingActivityNoti.nowbarSecondaryInfo", timeStr)
    
    // Action 버튼 표시 설정
    putInt("android.ongoingActivityNoti.actionType", 1)
    putInt("android.ongoingActivityNoti.actionPrimarySet", 0)
}

// Notification Builder에 extras 적용
nativeBuilder.setExtras(samsungExtras)
```

### Samsung One UI 7 vs Android 16 Live Updates

#### Samsung One UI 7 (현재)
- **화이트리스트 앱만**: 삼성이 승인한 앱만 사용 가능
- **전용 API**: `android.ongoingActivityNoti.*` extras 사용
- **meta-data 필수**: AndroidManifest에 선언 필요
- **지원 기기**: Samsung Galaxy S25 등 (One UI 7)

#### Android 16 Live Updates (미래)
- **모든 앱 지원**: 표준 플랫폼 API
- **표준 API**: `setRequestPromotedOngoing()`, `setShortCriticalText()`, `ProgressStyle`
- **자동 지원**: 별도 설정 불필요
- **지원 기기**: Android 16+ 모든 기기 (출시 예정)

### 통합 전략

현재 구현은 **두 가지 방식을 모두 지원**하여 최대 호환성을 확보합니다:

1. **Samsung One UI 7 사용자**: extras Bundle을 통해 Live Notifications 지원
2. **Android 16+ 사용자**: 표준 Live Updates API 사용
3. **Samsung + Android 16**: One UI 8에서 표준 API로 자동 통합 예정

```kotlin
// 1. Samsung One UI 7 방식
val samsungExtras = Bundle().apply { /* ... */ }
nativeBuilder.setExtras(samsungExtras)

// 2. Android 16 표준 방식
nativeBuilder.setWhen(arrivalTimeMillis)
setRequestPromotedOngoingMethod.invoke(nativeBuilder, true)
setShortCriticalTextMethod.invoke(nativeBuilder, chipText)

// ProgressStyle 설정
val progressStyle = progressStyleClass.getConstructor().newInstance()
// ...
```

### 주요 차이점

| 기능 | Samsung One UI 7 | Android 16 |
|------|------------------|------------|
| **활성화 방식** | extras Bundle | Reflection API |
| **Progress** | `android.ongoingActivityNoti.progress*` | `Notification.ProgressStyle` |
| **트래커** | `progressSegments.icon` | `setProgressTrackerIcon()` |
| **상태 칩** | `chipExpandedText` | `setShortCriticalText()` |
| **Now Bar** | `nowbar*` extras | 자동 (같은 API) |

### 제한 사항

⚠️ **Samsung One UI 7 화이트리스트 제한**:
- 일반 앱은 현재 Samsung Live Notifications 사용 불가
- 삼성 내장 앱 또는 승인된 앱만 사용 가능
- **미디어 재생 앱 예외**: `MediaSessionService` 사용 시 자동 지원

✅ **Android 16 출시 시**:
- One UI 8부터 표준 API로 자동 전환 예정
- 별도의 Samsung 전용 코드 불필요
- 현재 구현한 Android 16 API가 그대로 작동

### 테스트 방법

#### Samsung One UI 7 기기:
1. Galaxy S25 등 One UI 7 기기 준비
2. 앱 설치 후 버스 알림 시작
3. 알림 드로어에서 Live Notifications 섹션 확인
4. 상태 바 상단 칩 확인
5. 잠금 화면에서 Now Bar 확인

#### Android 16+ 기기:
1. Android 16 베타/정식 기기 준비
2. 앱 설치 후 버스 알림 시작
3. Live Updates 알림 확인
4. 상태 칩 카운트다운 확인

### 로그 확인
```
📱 Samsung One UI 7 extras Bundle 생성 완료
📱 Samsung One UI 7 extras 적용 완료
⏰ setWhen 설정: 5분 후 (...)
✅ setRequestPromotedOngoing(true) 호출 성공
✅ setShortCriticalText('5분') 호출 성공
🎯 Live Update 설정 완료
```

---

## 2026-02-16: 🚨 Live Update 상태 칩 근본 수정 — NotificationCompat.Builder 전환 (핵심!)

### 🚨 문제 상황
Android 16 (API 36, Samsung Galaxy S25 Ultra / One UI 8 Beta)에서 Live Update 상태 칩의 **텍스트가 표시되지 않음**.
- 버스 아이콘은 상태 바에 보이지만, 칩 텍스트("5분" 등)가 출력 안 됨
- `hasPromotableCharacteristics()`: true 반환
- `canPostPromotedNotifications()`: true 반환
- 그런데도 상태 칩 텍스트 미표시

### 🔍 근본 원인 발견

Google 공식 샘플 (`platform-samples/samples/user-interface/live-updates`)을 분석하여 **4가지 핵심 차이점** 발견:

| 항목 | Google 공식 샘플 (작동 ✅) | 기존 코드 (미작동 ❌) |
|------|--------------------------|---------------------|
| **Builder** | `NotificationCompat.Builder` | `Notification.Builder` (네이티브) |
| **ProgressStyle** | `NotificationCompat.ProgressStyle` | `Notification.ProgressStyle` (네이티브) |
| **setShortCriticalText** | `NotificationCompat.Builder` 직접 호출 | Reflection 간접 호출 |
| **setRequestPromotedOngoing** | `NotificationCompat.Builder` 직접 호출 | Reflection 간접 호출 |
| **TrackerIcon** | `IconCompat` | `android.graphics.drawable.Icon` |
| **Settings Intent** | `ACTION_APP_NOTIFICATION_PROMOTION_SETTINGS` | `ACTION_MANAGE_APP_PROMOTED_NOTIFICATIONS` (잘못된 값) |
| **`androidx.core:core-ktx`** | **`1.17.0`** | **`1.15.0`** ← **핵심!** |

> **결정적 원인**: `androidx.core:core-ktx:1.15.0`에는 `NotificationCompat.ProgressStyle`, `setShortCriticalText()`, `setRequestPromotedOngoing()`가 **존재하지 않음**. `1.17.0`부터 추가됨.
> 이 때문에 네이티브 `Notification.Builder`와 Reflection을 사용했지만, `NotificationCompat`의 호환성 레이어를 우회하여 Live Update 승격이 제대로 처리되지 않았음.

### ✅ 수정 내역

#### 1. 의존성 업그레이드 (3개 파일)

##### `android/gradle/wrapper/gradle-wrapper.properties`
```diff
-distributionUrl=https\://services.gradle.org/distributions/gradle-8.9-all.zip
+distributionUrl=https\://services.gradle.org/distributions/gradle-8.11.1-all.zip
```

##### `android/settings.gradle.kts`
```diff
-id("com.android.application") version "8.7.0" apply false
+id("com.android.application") version "8.9.1" apply false
```

##### `android/app/build.gradle`
```diff
-implementation 'androidx.core:core-ktx:1.15.0'
+implementation 'androidx.core:core-ktx:1.17.0'
```

**의존성 체인**: `core-ktx:1.17.0` → AGP `8.9.1` 필요 → Gradle `8.11.1` 필요

#### 2. NotificationHandler.kt — 알림 빌더 전면 교체

##### 기존 (Notification.Builder + Reflection) — 제거됨
```kotlin
// ❌ 네이티브 빌더 사용 (NotificationCompat 호환성 레이어 우회)
val nativeBuilder = Notification.Builder(context, CHANNEL_ID_ONGOING)
    .setOngoing(true)
    // ...

// ❌ Reflection으로 setRequestPromotedOngoing 호출
val method = nativeBuilder.javaClass.getMethod("setRequestPromotedOngoing", Boolean::class.javaPrimitiveType)
method.invoke(nativeBuilder, true)

// ❌ Reflection으로 setShortCriticalText 호출
val method2 = nativeBuilder.javaClass.getMethod("setShortCriticalText", CharSequence::class.java)
method2.invoke(nativeBuilder, chipText)

// ❌ 네이티브 ProgressStyle
val progressStyle = Notification.ProgressStyle()
nativeBuilder.setStyle(progressStyle)

// ❌ 플래그 수동 조작
builtNotification.flags = builtNotification.flags or liveUpdateFlags
```

##### 변경 후 (NotificationCompat.Builder + 직접 API 호출) — Google 공식 패턴
```kotlin
// ✅ NotificationCompat.Builder 사용 (호환성 레이어 활용)
val liveBuilder = NotificationCompat.Builder(context, CHANNEL_ID_ONGOING)
    .setSmallIcon(R.drawable.ic_bus_notification)
    .setContentTitle(title)
    .setContentText(contentText)
    .setOngoing(true)
    .setRequestPromotedOngoing(true)       // ← 직접 호출!
    .setShortCriticalText(chipText)         // ← 직접 호출!
    .setCategory(Notification.CATEGORY_PROGRESS)
    .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)

// ✅ NotificationCompat.ProgressStyle 사용
val progressStyle = NotificationCompat.ProgressStyle()
    .setProgress(progress)
    .setProgressTrackerIcon(
        IconCompat.createWithResource(context, R.drawable.ic_bus_tracker) // IconCompat!
    )
    .setProgressSegments(segments)
    .setProgressPoints(points)

liveBuilder.setStyle(progressStyle)

// ✅ 카운트다운 설정
liveBuilder.setWhen(arrivalTimeMillis)
liveBuilder.setUsesChronometer(true)
liveBuilder.setChronometerCountDown(true)

// ✅ 최종 빌드 (1회) — 플래그 수동 조작 없음
val builtNotification = liveBuilder.build()
```

##### Samsung One UI extras 변경
```diff
-// setExtras — 기존 extras 전체 교체 (NotificationCompat이 설정한 내부 extras 덮어쓰기 위험!)
-nativeBuilder.setExtras(samsungExtras)
+// addExtras — 기존 extras에 병합 (NotificationCompat 내부 extras 보존)
+liveBuilder.addExtras(samsungExtras)
```

##### Settings Intent 수정
```diff
-val intent = Intent("android.settings.MANAGE_APP_PROMOTED_NOTIFICATIONS")
-    .apply { data = Uri.fromParts("package", context.packageName, null) }
+val intent = Intent(Settings.ACTION_APP_NOTIFICATION_PROMOTION_SETTINGS)
+    .apply { putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName) }
```

### 🎓 핵심 교훈

1. **`NotificationCompat.Builder`를 사용해야 하는 이유**: 네이티브 `Notification.Builder`를 직접 사용하면 AndroidX의 호환성 레이어를 우회하여, Live Update 승격 정보가 시스템에 올바르게 전달되지 않음
2. **Reflection은 해결책이 아니다**: `androidx.core:core-ktx` 버전을 올려서 직접 API 호출이 가능한 상태로 만드는 것이 정답
3. **의존성 버전이 기능 가용성을 결정**: `1.15.0` vs `1.17.0`의 차이가 전체 기능 작동 여부를 결정
4. **`setExtras()` vs `addExtras()`**: `setExtras()`는 NotificationCompat이 내부적으로 설정한 extras를 덮어쓸 수 있어 위험. 반드시 `addExtras()` 사용

### 📋 의존성 버전 요약 (2026-02-16 기준)

| 항목 | 이전 버전 | 변경 후 |
|------|----------|---------|
| `androidx.core:core-ktx` | 1.15.0 | **1.17.0** |
| Android Gradle Plugin | 8.7.0 | **8.9.1** |
| Gradle | 8.9 | **8.11.1** |
| `compileSdk` / `targetSdk` | 36 | 36 (변경 없음) |
| Kotlin | 2.1.0 | 2.1.0 (변경 없음) |

### 참고 자료
- [Google platform-samples / live-updates](https://github.com/android/platform-samples/tree/main/samples/user-interface/live-updates/src/main)
- [NotificationCompat.ProgressStyle API](https://developer.android.com/reference/androidx/core/app/NotificationCompat.ProgressStyle)
- [실시간 업데이트 알림 만들기 | Android Developers](https://developer.android.com/develop/ui/views/notifications/progress-centric)

---

## 2026-02-20: 출퇴근 알람 TTS 및 진동 로직 개선

### 목표
자동알람의 출근(스피커 강제)/퇴근(이어폰 전용) 구분에 따라 TTS 발화 및 진동을 정확하게 분기 처리.

### 수정된 파일
1. `android/app/src/main/kotlin/com/example/daegu_bus_app/services/BusAlertService.kt`
2. `android/app/src/main/kotlin/com/example/daegu_bus_app/services/BusAlertTtsController.kt`
3. `android/app/src/main/kotlin/com/example/daegu_bus_app/services/TTSService.kt`

### 수정 내용
- 퇴근 알람(isCommuteAlarm == false)일 때 이어폰이 연결되지 않은 경우, TTS 발화를 건너뛰고 500ms(0.5초) 동안 진동 발생.
- 기존 TTS 자동알람에서 무조건 스피커가 강제되던 로직을 지우고, `autoAlarmForceSpeaker` 및 `autoAlarmForceEarphone` 인자를 추가하여 퇴근 알람 시 `STREAM_MUSIC`(이어폰 스트림)을 우선 사용하도록 교정.
- `BusAlertTtsController`를 거치는 `startTtsServiceSpeak`에서 `isAutoAlarm` 플래그를 정상적으로 `TTSService`에 전달하도록 인텐트 옵션 누락 수정.

---

## 2026-02-20: 자동 알람 CRUD 구성 및 공휴일 제외 로직 연동

### 목표
자동 알람 일정 등록, 수정, 삭제(CRUD) 기능에서 공휴일 제외 로직(`excludeHolidays`)이 정상 동작하도록 `AutoAlarm.getNextAlarmTime()` 및 서비스 연동 구현.

### 수정된 파일
1. `lib/models/auto_alarm.dart`
2. `lib/services/alarm_service.dart`
3. `lib/services/alarm/auto_alarm_engine.dart`
4. `lib/services/alarm/holiday_service.dart`
5. `lib/services/alarm/alarm_facade.dart`

### 수정 내용
- `HolidayService`에 메모리 캐싱 로직 추가 (`_cache`)를 통해 불필요한 공공데이터 포털 API 반복 호출 방지.
- `AutoAlarm.getNextAlarmTime({List<DateTime>? holidays})` 로 매개변수를 추가하여 공휴일이 전달될 경우 `excludeHolidays` 옵션에 따라 제외한 후 다음 알람 일자를 반환하도록 구현.
- `AlamFacade`에서 `HolidayService`의 `fetchHolidays` 레퍼런스를 `AutoAlarmEngine` 생성자로 전달해 분리된 모듈에서도 휴일 조회가 가능하도록 조치.
- `AutoAlarmEngine` 및 `AlarmService`에서 `getNextAlarmTime()`을 호출하기 전 현재 달과 다음 달(2개월치)의 공휴일을 `getHolidays()`로 로드한 뒤 매개변수로 전달 구현.
- AlarmScreen의 `_saveAutoAlarms()` 등에서 정상적으로 SharedPreferences를 통해 전체 CRUD 파이프라인이 구동됨을 검증 완료 (수동 중지 플래그 및 캐싱 정상 적용).

## 2026-02-20 (2차): 기능 강화 - 나만의 알람 예외 날짜 (커스텀 휴일) 설정 추가

### 목표
자주 변경되지 않는 '나만의 휴일(연차 등 특정 날짜)'을 설정 화면에서 미리 추가해두면, 자동 알람 계산 시 해당 날짜에 알람이 울리지 않도록 예외 처리.

### 수정된 파일
1. `lib/services/settings_service.dart`
2. `lib/screens/settings_screen.dart`
3. `lib/services/alarm/auto_alarm_engine.dart`
4. `lib/services/alarm_service.dart`

### 수정 내용
- `SettingsService` 내에 커스텀 예외 날짜 목록(`customExcludeDates`)을 추가하고 `SharedPreferences`를 이용해 영구 저장.
- 기존 공휴일 API의 `_getHolidays()` 호출 이후에 이 `customExcludeDates` 값을 함께 가져와 `allHolidays` 리스트에 `...customExcludeDates` 형태로 결합하여 반환하도록 조치.
- 변경된 일정이 `AutoAlarm.getNextAlarmTime()`에서 공휴일(예외 리스트)로 동일하게 처리되어 해당 날짜를 스킵.
- `SettingsScreen`에 `_buildCustomExcludeDateSelector` 메뉴 및 `_CustomExcludeDatesScreen` UI 추가하여 사용자가 "+" 플로팅 버튼을 통해 특정 날짜를 캘린더 피커(`showDatePicker`)로 직관적으로 선택하고 삭제할 수 있는 기능 추가.


---

<!-- ===== 이하: 구 AGENTS.md에서 이전한 기록 (구 GEMINI.md와 중복된 2026-01-28 1~4차 섹션은 2026-07-05에 삭제) ===== -->

## 2026-01-28 (5차): 즐겨찾기 UI 통일 및 기능 추가

### 목표

- 버스 정류장 상세 모달과 홈 화면 즐겨찾기 목록의 디자인 이질감 해소
- 정류장 상세 모달에 누락된 '즐겨찾기' 버튼 추가

### 수정된 파일

#### 1. `lib/widgets/unified_bus_detail_widget.dart`

- **즐겨찾기 버튼 추가**: 승차 알람 버튼 옆에 즐겨찾기 추가/해제 버튼 배치.
- **기능 구현**: `FavoriteBusStore` 및 로컬 상태(`_favoriteBuses`)를 사용하여 즐겨찾기 토글 기능 구현.
- **UI**: `FilledButton.tonalIcon` 스타일 적용하여 일관성 유지.

#### 2. `lib/screens/home_screen.dart`

- **즐겨찾기 카드 디자인 변경**:
  - 기존의 Material Card 스타일에서 정류장 상세 모달과 유사한 컴팩트 스타일로 변경.
  - 왼쪽: 단색 버스 번호 뱃지 (50x28).
  - 중앙: 도착 시간 강조 (Bold 16) + 남은 정거장 수.
  - Next 버스 정보 표시 추가.
  - 우측: 별 아이콘 및 알람 아이콘 배치.

### 결과

이제 홈 화면의 즐겨찾기 목록과 정류장 상세 화면의 리스트 디자인이 통일되어, 사용자에게 일관된 경험을 제공합니다. 정류장 상세 화면에서도 바로 즐겨찾기를 추가할 수 있습니다.

---

## 2026-01-29~30: 즐겨찾기 여백 조정 + 버스 알림/추적 리팩터링

### 목표

- 즐겨찾기 화면 좌우 여백을 홈 화면 비율로 통일
- 버스 알림 서비스의 거대 파일 분리 및 성능/안정성 개선
- 폴링/타이머 과다 사용 완화 및 안전성 강화

### 수정된 파일/주요 변경

#### UI/여백

- `lib/screens/favorites_screen.dart`
  - 리스트 좌우 패딩을 홈 화면과 맞춤 (16 기준).
  - 카드 내부 좌우 패딩 정렬.
- `lib/widgets/compact_bus_card.dart`
  - 카드 내부 좌우 패딩 조정 (즐겨찾기 전광판 라인 정렬).

#### 성능/안정성

- `lib/services/alarm_service.dart`
  - 알람 로드 주기 완화(15초마다 무조건 로드 → 2분 간격 스로틀).
- `lib/widgets/bus_card.dart`, `lib/widgets/compact_bus_card.dart`
  - 카드별 주기 타이머 폴링 제거(중앙 갱신 로직에 의존).
- `lib/screens/map_screen.dart`
  - `Future.delayed` 콜백에 `mounted` 체크 추가.

#### Android 서비스 리팩터링

- `android/app/src/main/kotlin/com/example/daegu_bus_app/services/BusAlertService.kt`
  - 대형 로직을 모듈로 분리하고 서비스는 조정/위임 역할로 축소.
- 신규 추가
  - `BusAlertTtsController.kt`: TTS/오디오 포커스/헤드셋 체크 분리
  - `BusAlertNotificationUpdater.kt`: 알림 생성/포그라운드 갱신 분리
  - `BusAlertTrackingManager.kt`: 추적 루프/폴링/오류 처리 분리
  - `BusAlertParsers.kt`: JSON 파서 분리
  - `TrackingInfo.kt`: 추적 데이터 모델 분리
- `android/app/src/main/kotlin/com/example/daegu_bus_app/utils/NotificationHandler.kt`
  - `TrackingInfo` 타입 참조 갱신
- `android/app/src/main/kotlin/com/example/daegu_bus_app/utils/RouteTracker.kt`
  - `TrackingInfo` 타입 참조 갱신

### 빌드 확인

- `flutter build apk` 성공 (WSL 환경 기준).

### 주의/보류 사항 (추가 작업 필요)

1. `RouteTracker.kt` 파서 통합 완료
   → 공용 파서(`BusAlertParsers.kt`) 사용으로 정리됨.
2. `android/local.properties`의 `flutter.sdk` 경로 변경은 로컬 환경용
   → 커밋하지 말고, 팀 표준 경로/README 안내 필요.
3. 알림/추적 분리 후 기능 회귀 테스트 필요
   - 자동 알람/이어폰 전용 모드/포그라운드 알림 갱신 시나리오.

---

## 2026-01-30: 초기 검은 화면 및 권한 플로우 개선

### 목표

- 앱 초기 실행 시 권한 요청으로 인해 발생하는 검은 화면 해소
- 일반적인 앱 권한 온보딩 플로우 제공

### 수정된 파일

- `lib/main.dart`
  - 앱 시작 시 권한 요청을 제거하고 온보딩 화면으로 이동.
- `lib/screens/startup_screen.dart` (신규)
  - 권한 안내 화면 UI 추가
  - 위치/알림 권한 요청 버튼 제공
  - 권한 허용 시 홈 화면으로 전환

### 추가 작업 필요

1. (완료) 권한 거부 시 제한 모드 UX(지도 탭 제한) 적용

---

## 2026-01-29: 지도 탭 제한 모드 추가

### 목표

- 위치 권한 거부 시 지도 탭을 제한 모드로 표시
- 권한 요청/설정 이동 동선 제공

### 수정된 파일

- `lib/screens/home_screen.dart`
  - 지도 탭에서 권한 상태에 따라 제한 모드 화면 표시
  - 권한 허용/설정 이동 버튼 제공
  - 지도 탭 접근 시 권한 상태 체크 로직 추가

---

## 2026-03-15: Android 16 Live Update "실시간 정보" 토글 미표시 문제 해결

### 문제

- Google 공식 Live Updates 샘플 앱을 설치하면 설정 > 앱 > 알림에 "실시간 정보(Live Updates)" 토글이 표시됨
- 대구버스 앱에서는 동일한 설정이 표시되지 않아 `setShortCriticalText`로 상태 칩 표시 및 잠금화면 Live Update가 작동하지 않음

### 원인 분석

#### Google 샘플 앱과의 비교

- **Google 샘플**: 앱 시작 시 `NotificationChannel`을 즉시 생성 → OS가 채널을 인식하여 "실시간 정보" 토글 표시
- **대구버스 앱**: `NotificationHandler.createNotificationChannels()`가 `BusAlertService.onCreate()`에서만 호출됨 → 사용자가 버스 추적을 시작하기 전까지 `bus_tracking_ongoing` 채널이 OS에 등록되지 않음

#### 확인된 설정 (이미 올바르게 구성됨)

- `compileSdk = 36`, `targetSdk = 36` (Android 16)
- `androidx.core:core-ktx:1.17.0` (Live Update API 포함)
- `POST_PROMOTED_NOTIFICATIONS` 권한 선언 (AndroidManifest.xml)
- `IMPORTANCE_DEFAULT` 채널 중요도 (Google 샘플과 동일)
- `NotificationCompat.Builder`에 `setRequestPromotedOngoing(true)`, `setShortCriticalText()`, `ProgressStyle` 적용 완료

### 수정된 파일

#### `android/app/src/main/kotlin/com/example/daegu_bus_app/MainActivity.kt`

##### 변경: `initializeEssentialComponents()`에 채널 생성 호출 추가

```kotlin
// 수정 전
notificationHandler = NotificationHandler(this)
createAlarmNotificationChannel()

// 수정 후
notificationHandler = NotificationHandler(this)
notificationHandler.createNotificationChannels()  // ← 추가
createAlarmNotificationChannel()
```

- 앱 시작 시 `bus_tracking_ongoing` 채널이 OS에 즉시 등록됨
- OS가 채널의 promoted notification 속성을 인식하여 설정에 "실시간 정보" 토글 표시
- `BusAlertService.onCreate()`의 기존 호출은 유지 (서비스 재시작 시 채널 보장)

### 테스트 방법

1. 앱 완전 제거 후 `flutter run`으로 재설치
2. 설정 → 앱 → 대구버스 → 알림에서 "실시간 정보" 토글 표시 확인
3. 토글 활성화 후 버스 추적 시작 → 상태 칩/잠금화면 Live Update 작동 확인

### Live Update 전체 요구사항 정리 (Android 16+)

1. `targetSdk 36` + `compileSdk 36`
2. `POST_PROMOTED_NOTIFICATIONS` 권한 선언
3. `androidx.core:core-ktx:1.17.0` 이상
4. 앱 시작 시 `NotificationChannel` 생성 (IMPORTANCE_DEFAULT)
5. `setRequestPromotedOngoing(true)` - 승격 요청
6. `setShortCriticalText()` - 상태 칩 텍스트
7. `NotificationCompat.ProgressStyle` - 진행 바 스타일
8. `setOngoing(true)` - 진행 중 알림
9. `setCategory(Notification.CATEGORY_PROGRESS)` - 카테고리


---

## 2026-07-05: 지식 베이스 재구조화 + flutter analyze 이슈 전체 정리

### 문서 구조 (커밋 b481122)
- `docs/index.md`(진입점) + `docs/topics/`(live-update-notification, auto-alarm, tts-audio) 신설
- devlog 중복 제거(구 AGENTS.md 쪽 2026-01-28 1~4차) 및 폐기 엔트리 `⚠️` 플래그
- AGENTS.md에 "작업 후 devlog append + topic 갱신" 워크플로 규칙 추가

### analyze 이슈 30건 정리 (커밋 424d1ba)
- `dart fix --apply` 20건: const, 문자열 interpolation, `rethrow`, 불필요 단언/중괄호,
  unused import, `data!` → `data as T` (api_result.dart)
- `use_build_context_synchronously` 9건: 파라미터/builder로 받은 context를 State의
  `mounted` 대신 `context.mounted`로 가드 (favorites_screen, active_alarm_panel,
  unified_bus_detail_widget)
- `map_screen.dart`의 미사용 `_loadNearbyStations()` 삭제
- 검증: `flutter analyze` 0건, `flutter test` 28건 전체 통과

### 부수 정리
- 옛 경로를 가리키던 stale worktree(funny-fermat) 등록 prune, 깨진 `.git` 링크는
  `.git.disabled`로 보존 (브랜치 `claude/funny-fermat`는 미머지 WIP로 남아 있음)
- pre-commit 훅: Dart 관련 파일이 스테이징된 경우에만 `flutter analyze` 실행하도록 수정

---

## 2026-07-05 (2차): 리팩토링 — dead code 제거 + 중복 로직 통합

### 점검 결과
- lib 전체 24,952줄 중 위젯 5개 파일(~2,737줄, 11%)이 어디서도 참조되지 않는 dead code로 확인
- 알람/캐시 키 문자열 조립이 3개 파일 18곳에 중복 (과거 키 불일치 동기화 버그의 원인 패턴)
- 도착 시간 라벨 포맷이 모델(BusArrival)에 있는데도 home/favorites 화면에 중복 구현

### 수정 (커밋 3건)
1. **c038e61** dead widget 제거: active_alarm_panel, bus_arrival_list, lightweight_bus_card,
   bus_card, compact_bus_card (import·클래스명 검색으로 미사용 검증)
2. **5aad377** `lib/services/alarm/alarm_keys.dart` 신설 — alarm/cache/cancellation 키 18곳 통합
3. **7af3cc8** 도착 라벨 단일화: 화면별 `_formatArrivalTime` 삭제 →
   `BusArrival.getFirstArrivalTimeText()` 사용, `ArrivalTimeFormatter` 콜백 파라미터 제거,
   bus_arrival.dart unicode escape → 한글 리터럴 정규화, `toString()` `\$` 버그 수정,
   라벨 회귀 테스트를 모델 파일 기준으로 갱신

### 검증
- 각 단계마다 `flutter analyze` 0건 + `flutter test` 28건 통과

### 남은 리팩토링 백로그 (대형, 별도 세션 권장)
- `MainActivity.kt` 2,588줄 — 메서드 채널 핸들러 분리 필요
- `BusAlertService.kt` 2,519줄 — 2026-01-29 분리 이후에도 재비대화
- `lib/services/alarm_service.dart` 1,707줄 — alarm/ 모듈로 이관 미완 (facade와 역할 중복)
- `alarm_screen.dart` 1,630줄 / `map_screen.dart` 1,570줄 / `unified_bus_detail_widget.dart` 1,444줄

---

## 2026-07-05 (3차): alarm_service.dart → alarm/ 모듈 이관

### 목표
백로그의 "alarm_service.dart 1,707줄 — alarm/ 모듈 이관 미완" 해소.
AlarmService를 ChangeNotifier 코디네이터로 축소 (1,707 → 1,123줄, −34%).

### 이관 내역 (커밋 4건, 단계별 analyze+test 검증)
1. **d661bc7** 유틸 이관: `station_id_resolver`(정류장 이름 매핑),
   `arrival_time_parser`(도착 시간 문자열→분), `auto_alarm_validator`(필수 필드 검증)
2. **3c3e69b** `alarm_repository.dart` 신설: SharedPreferences 로드/저장 전담.
   3회 복붙돼 있던 BackgroundIsolateBinaryMessenger 초기화를 단일 헬퍼로.
   '이번달+다음달 공휴일+customExcludeDates' 블록도 `_getUpcomingExclusionDates()`로
   통합 (기존엔 알람 루프마다 재조회 → 호출당 1회로)
3. **b0fe0f6** `alarm_event_handler.dart` 신설: ~250줄 `_handleMethodCall` 이관.
   2회 통째로 중복이던 '알람 제거+캐시+추적 상태 정리'를 `_cleanupAfterRemoval`로,
   중복 이벤트 타임스탬프 윈도우를 `_isDuplicateEvent`로 추출
4. **4bf5771** `auto_alarm_arrival_parser.dart` 신설: refreshAutoAlarmBusInfo의
   ~130줄 응답 정규화(String/List/Map, arrList/bus, 노선 매칭) 이관

### 남은 구조
- AlarmService에는 추적 제어(start/stop/cancel), CRUD 진입점, TTS 오케스트레이션,
  notifyListeners만 남음. 추적 제어의 추가 분리는 선택적 후속 과제.

---

## 2026-07-06: 자동알람 신뢰성 버그 2건 수정 (공휴일 오발화·유령 알람)

### 배경 (환경별 동작 점검에서 발견)
- 공휴일 제외(excludeHolidays)가 Flutter 스케줄 경로에만 있고, 발화 후 자가 체인
  (AlarmReceiver)·재부팅 재등록(BootReceiver)은 repeatDays만 보고 재계산 → 앱을 안
  열면 공휴일에도 울림
- alarmId가 경로마다 다르게 계산됨 (Flutter: Dart String.hashCode / BootReceiver:
  Math.abs(Java hash)) → 재부팅 후 이중 등록, 삭제해도 다음 재부팅까지 계속 울리는
  유령 알람 가능
- 추가 발견: BootReceiver의 getStringSet("flutter.auto_alarms")는 플러그인이
  StringList를 인코딩된 String으로 저장하기 때문에 항상 실패 — 재부팅 재등록이
  사실상 전혀 동작하지 않고 있었음

### 수정 (커밋 3건, 상세 계약은 topics/auto-alarm.md)
1. **c271b7b** 공휴일 제외 전파: Flutter가 `excluded_dates` prefs(JSON "yyyy-MM-dd")를
   내려두고, excludeHolidays 플래그가 인텐트 extras로 왕복. findNextTargetTime이
   제외 날짜 스킵 (탐색 창 8→60일)
2. **076d2b5** alarmId 통일(`AlarmKeys.autoAlarmNativeId`, 결정적 Java-style 해시) +
   네이티브 `auto_alarm_store` 신설(스케줄 시 기록, 취소 시 제거) + BootReceiver를
   저장소 기반으로 재작성. 취소 시 legacy ID 2종 스윕, loadAutoAlarms에서 1회성
   구버전 잔여 알람 정리(legacy_alarm_ids_cleaned_v1 플래그)
3. **3c80098** 테스트를 새 계약(취소 3회 + 순서)에 맞게 갱신

### 검증
- flutter analyze 0건, flutter test 28건 통과, :app:compileDebugKotlin BUILD SUCCESSFUL

### 남은 한계 (앱에서 해결 불가·후속 과제)
- force stop·삼성 딥슬립은 플랫폼 제약 (설정 화면 안내가 최선)
- Android 12(API 31~32) canScheduleExactAlarms() 미체크, _scheduleBackupAlarm은
  로그만 찍는 가짜 구현 — 별도 수정 필요

---

## 2026-07-06 (2차): 공휴일 조회 로직 개선 (HolidayService 재설계)

### 기존 문제
- 번들 에셋(2024~2027) 최우선 → 임시공휴일 지정이 반영될 수 없음
- CDN 결과가 세션 메모리에만 캐시 → 재시작마다 재요청, 오프라인이면 유실
- 실패 시 빈 리스트가 세션 내내 negative-cache → 시작 시 오프라인이면
  공휴일 제외가 조용히 꺼짐 (excluded_dates에도 빈 값이 내려감)
- alarm_screen이 별도 인스턴스 생성 → 캐시 미공유

### 개선
- 우선순위 재설계: 메모리 → 영속 캐시(SharedPreferences, 7일 TTL) →
  CDN(성공 시 영속화) → 만료된 영속 캐시 → 번들 에셋
- 실패는 영구 캐시하지 않고 30분 백오프 후 재시도 (네트워크 복구 시 자동 회복)
- 동시 호출은 in-flight Future 합류로 CDN 1회만 요청
- 싱글턴화(facade·alarm_screen 캐시 공유), 테스트용 http.Client 주입
  (`HolidayService.internal`)
- 단위 테스트 6건 신설 (test/holiday_service_test.dart) — 캐시 우선순위·
  영속화·stale 폴백·에셋 폴백·백오프·동시 합류

### 검증
- flutter analyze 0건, flutter test 34건(기존 28 + 신규 6) 통과

---

## 2026-07-06 (3차): Android 12 exact alarm 권한 대응 + 가짜 백업 알람 제거

### 수정 (커밋 2건)
1. **a0a6f79** `AutoAlarmScheduleCalculator.scheduleExactAlarm` 공통 진입점 신설.
   API 31~32에서 정확한 알람 권한 회수 시(canScheduleExactAlarms=false 또는
   SecurityException) `setAndAllowWhileIdle`로 저하해 알람 소실 방지. 4개 호출
   지점(MainActivity, AlarmReceiver×2, BootReceiver) 모두 교체. Flutter용
   `canScheduleExactAlarms` 메서드 채널 추가 (추후 설정 UI 안내용).
   minSdk ≥ 23이므로 기존 `Build.VERSION_CODES.M` 분기는 제거.
2. **7fa3df6** alarm_scheduler.dart의 `_scheduleBackupAlarm`(로그만 찍는 가짜
   구현)과 어디서도 읽지 않는 `has_alarm_scheduling_error` 플래그 제거.
   백업 시각(target-5분)은 네이티브 trackingStartTime과 동일해 실구현 가치 없음.
   실패 시 TTS 안내만 유지(`_notifySchedulingFailure`).

### 검증
- flutter analyze 0건, flutter test 34건 통과, :app:compileDebugKotlin BUILD SUCCESSFUL

### 후속 과제 (선택)
- Android 12 사용자용 설정 화면 안내: canScheduleExactAlarms=false일 때
  `ACTION_REQUEST_SCHEDULE_EXACT_ALARM` 딥링크 버튼 노출

---

## 2026-07-06 (4차): 공휴일 데이터 보정 — 제헌절/노동절 필터 + 고정 공휴일 fallback

> ⚠️ 제헌절/노동절 필터는 폐기됨 (2026-12-12). 2026년 이후 공휴일에는 적용하지 않는다.

### 배경 ("다음해 임시공휴일 반영되나" 점검에서 발견)
- CDN 실측 결과 임시공휴일은 정상 수록(2025-01-27, 2025-06-03 확인), 연도
  롤오버도 정상. 그러나 upstream(월력요항 기반) 2026·2027 데이터에 **제헌절
  (공휴일 아님, 2008~)과 노동절**이 포함 — excludeHolidays 사용자의 출근 알람이
  평일(2026-07-17 금)에 스킵될 위험. 2025 데이터엔 없어 upstream 기준 비일관.
- CDN에 2028.json 미공개(404) — upstream 공개 전 조회 시 빈 리스트가 되어
  신정 등 확정 공휴일에도 알람 발화.

### 수정 (831e700)
- `_parse`에서 이름 기반 필터: 제헌절·노동절(근로자의 날)과 그 대체공휴일 제외.
  같은 날짜에 유효한 공휴일 이름이 겹치면 유지. 노동절 제외는 "안 울려서
  지각보다 울리는 쪽이 안전" 원칙 — 휴무 사용자는 커스텀 예외 날짜로 대응.
- 연도 데이터 완전 부재 시 빈 리스트 대신 **양력 고정 공휴일 8일** 반환
  (신정·삼일절·어린이날·현충일·광복절·개천절·한글날·성탄절). 설날·추석 등
  음력 공휴일은 계산 불가로 미포함(부분적 fallback).
- 테스트 3건 추가·1건 갱신 (총 36건 통과)

---

## 2026-07-06 (5차): fallback에 음력 공휴일(설날·추석·부처님오신날) 추가

### 배경
연도 데이터 완전 부재 시의 fallback이 양력 고정 8일뿐이라 설날·추석·부처님오신날이
누락 — 예: 2028 데이터 공개 전이면 설날 연휴에 출근 알람이 울림.

### 수정 (4795059)
- `korean_lunar_utils` 의존성 추가 (음양력 변환, 테이블 1900~2049)
- `fallbackHolidaysForYear`: 양력 고정 8일 + 음력 계산 7일(설날 연휴 3,
  부처님오신날 1, 추석 연휴 3). 테이블 범위 밖 연도는 양력만.
  대체공휴일 규칙은 fallback에서 미적용(최후 수단의 한계로 문서화).
- 변환 정확성은 2025·2026 확정 공휴일(CDN 실측값)과 교차 검증하는 테스트로 고정
- 테스트 2건 추가 (총 38건 통과)

---

## 2026-07-06 (6차): 음력 공휴일 정밀화 + 임시공휴일 발화 시점 게이트

### 발견: korean_lunar_utils는 중국력 기반
fallback 대체공휴일 규칙 구현 중 교차 검증 테스트가 2027 설날을 2/6으로 잡아냄 —
한국 설날은 2/7. 자오선 차이(UTC+8/+9)로 한중 음력이 갈라지는 해(2027 등)가 있어,
중국력 기반 변환기는 한국 공휴일에 쓸 수 없음.

### 수정 (커밋 2건)
1. **4421252** 음력 변환을 klc(한국천문연 기준 KoreanLunarCalendar 포트)로 교체 +
   「관공서의 공휴일에 관한 규정」 제3조 대체공휴일 규칙 구현:
   - 설·추석 연휴: 일요일·타공휴일 겹침 → 연휴 뒤 첫 평일
   - 어린이날·부처님오신날·성탄절: 토일·타공휴일 겹침 / 삼일절·광복절·개천절·한글날: 토일
   - 신정·현충일: 대체 없음
   fallback이 2025~2027 확정 공휴일 달력을 전수 재현함을 테스트로 검증
   (임시공휴일·선거일 제외 — 계산 불가).
2. **2e666a1** 발화 시점 공휴일 게이트(`HolidayGate`) — 스케줄 등록 후 지정된
   임시공휴일 대응. 1단계: AlarmReceiver가 저장된 excluded_dates 동기 확인 →
   해당 시 추적 생략+체인만. 2단계: BusAlertService가 FGS 시작 후 CDN 신선
   조회(3초) → 공휴일 확인 시 자동알람 중단. 조회 실패는 알람을 막지 않음
   ("울리는 쪽이 안전").

### 검증
- flutter analyze 0건, flutter test 38건 통과, :app:compileDebugKotlin BUILD SUCCESSFUL

---

## 2026-07-06 (7차): 설정 화면에 정확한 알람 권한 안내 추가

### 수정 (84ae86a)
- 설정 > 알람 섹션에 `_ExactAlarmTile` 추가 (_LiveUpdatesTile 패턴):
  API 31 미만은 숨김, 허용 시 상태 표시, 회수 시 경고 + 탭하면
  `PermissionService.requestExactAlarmPermission()`으로 시스템 권한 화면 유도
- `canScheduleExactAlarms` 메서드 채널 핸들러를 bus_api → permission 채널로 이동
  (다른 권한 조회들과 같은 위치), `PermissionService.canScheduleExactAlarms()` 추가

### 검증
- flutter analyze 0건, flutter test 38건 통과, :app:compileDebugKotlin BUILD SUCCESSFUL

---

## 2026-07-07: 리팩토링 2차 — 화면 분리·타일 공용화·알람 토글 통합

### 수정 (커밋 3건, 권장 순서 ②→④→③)
1. **51f7d9d** alarm_screen.dart(1,630줄)에서 AutoAlarmEditScreen(664줄)을
   auto_alarm_edit_screen.dart로 분리 (동작 변경 없음)
2. **c70f836** 설정 화면 _ExactAlarmTile/_LiveUpdatesTile을 공용
   `_PermissionStatusTile`(minSdk·check·request 파라미터화)로 통합 (−35줄)
3. **84816bd** 승차 알람 토글 흐름 3중 복제(home/_handleAlarmClick,
   unified_bus_detail/_handleAlarmToggle, favorites/_handleEarphoneAlarm)를
   `utils/boarding_alarm_actions.dart`(toggle/setEarphoneAlarm)로 통합.
   의도된 동작 변화: 스낵바 문구·스타일 표준화, 도착 정보가 없어도 해제는 가능.
   unified의 _setAlarm/_cancelAlarm(TTS·동일 정류장 타 버스 취소)은 별도 동작이라 유지.

### 검증
- 각 단계 flutter analyze 0건 + flutter test 38건 통과

### 남은 백로그
- **MainActivity.kt 2,622줄 — 채널 핸들러 55개 분리** (별도 세션 권장, 최우선)
- BusAlertService.kt 2,535줄 / map_screen 1,578 / unified_bus_detail_widget 1,411 /
  home_widgets 1,032 — UI 모놀리스는 위젯 테스트 보강 후 진행 권장

---

## 2026-07-07 (2차): MainActivity.kt 메서드 채널 핸들러 분리

### 수정
- MainActivity.kt **2,622줄 → 631줄**. 채널 핸들러 5개를 새 패키지
  `channels/`의 `MethodChannel.MethodCallHandler` 구현 클래스로 분리:
  - `PermissionChannelHandler` (5 케이스) / `BusApiChannelHandler` (36) /
    `TtsChannelHandler` (6) / `StationTrackingChannelHandler` (2) /
    `BusTrackingChannelHandler` (5)
- BUS_API `when`의 죽은 중복 분기 3개 제거: `startTtsTracking`·
  `setAudioOutputMode`·`setVolume`의 두 번째 정의. Kotlin `when`은 첫 분기만
  실행되므로 동작 변화 없음 (첫 정의의 시맨틱 유지)
- MainActivity 노출 변경: `busAlertService`·`busApiService`·`notificationHandler`를
  internal로, lateinit `tts`/`audioManager` 폴백은 internal 헬퍼로 추출
  (`speakFallbackTts`/`stopFallbackTts`/`isHeadphoneConnectedViaAudioManager`/
  `startAndBindBusAlertService`)
- 참조 없는 private 메서드 7개 삭제: checkAndRequestPermissions, calculateDistance,
  splitIntoSentences, setupNotificationChannel, stopBusTrackingService,
  stopSpecificTracking(private 버전), requestBatteryOptimizationExemption
- 로그 TAG가 채널별로 바뀜 (`MainActivity` → `BusApiChannel`/`TtsChannel` 등) —
  logcat 필터링 시 참고

### 검증
- `:app:compileDebugKotlin` BUILD SUCCESSFUL
- 메서드 케이스 대조(HEAD vs 신규): live 케이스 54개 전부 이관 확인, 누락 0

### 남은 백로그
- BusAlertService.kt 2,535줄 — 재비대화 분리 (다음 네이티브 후보)
- map_screen 1,578 / unified_bus_detail_widget 1,411 / home_widgets 1,032 —
  위젯 테스트 보강 후 진행

---

## 2026-07-07 (3차): Play Store 업데이트용 AAB 1.0.3+63 생성

### 수정
- Play Store에 이미 출시된 `1.0.3+62` 이후 업로드를 위해 `pubspec.yaml` 버전을
  `1.0.3+63`으로 증가.

### 이 릴리스에 함께 포함된 변경
- **route_map_screen**: 노선도의 정류장 도착 정보 시트에서 버스 행을 탭하면
  통합 버스 상세 모달(`showUnifiedBusDetailModal`)이 열림. 시트를 pop한 뒤
  `parentContext`로 모달을 띄우고, wincId→stationId 변환 결과를
  `_effectiveStationId`로 추적해 전달. (나머지 diff는 dart format 재정렬)
- **AndroidManifest**: `uses-feature required=false` 4건 추가
  (bluetooth·location·gps·network) — Play Console 기기 필터링으로 설치 제외되는
  기기가 없도록 명시
- **build_release.ps1**: `flutter build` 실패 시 `$LASTEXITCODE` 체크로 즉시
  중단 (이전에는 실패해도 완료 메시지 출력)

### 산출물
- `build/app/outputs/bundle/release/app-release.aab` 생성
- 병합 매니페스트 기준 `versionCode=63`, `versionName=1.0.3`
- SHA-256:
  `A3D14247908FA5449E0C1B50F32D17838DBE078E499F55E52760F82C653FC9FE`

### 검증
- `flutter analyze` 0건, `flutter test` 38건 통과
- `.\build_release.ps1` AAB 빌드 성공
- 실기기(SM-S938N, Android 16) release APK 설치 후 홈·설정 화면, Live Updates·
  정확한 알람 타일 정상 확인, 크래시 없음

---

## 2026-07-07 (4차): 리팩토링 실행 계획서 작성

### 추가
- `docs/refactoring-plan.md` 신설, `docs/index.md`에 등록. 남은 리팩토링 백로그
  6건(BusAlertService 분리, UI 위젯 테스트 보강, map_screen·unified_bus_detail·
  home_widgets 분리, alarm_service 잔여 이관)을 실행 에이전트가 세션 단위로
  집어들 수 있는 작업 지시서로 정리.
- 각 작업에 현재 구조 실측(줄 수·클래스/함수 위치), 단계별 커밋 단위, 검증 명령,
  함정 목록, 완료 기준 명시. 공통 원칙(verbatim 이동, 기계적 대조, 죽은 코드
  판정 기준, 금지 사항)은 MainActivity 분리(5086dad)에서 검증된 방식을 성문화.

---

## 2026-07-10: 저장된 자동 알람 OFF 상태 복원 오류 수정

### 원인
- 알람 화면은 토글 OFF 시 `isActive=false`를 저장하고 네이티브 예약을 취소했지만,
  앱 시작 및 2분 주기 새로고침에서 호출되는 `AlarmService.loadAutoAlarms()`가
  `isActive`를 확인하지 않고 저장된 모든 알람을 다시 예약했다.

### 수정
- `loadAutoAlarms()`가 비활성 알람을 내부 활성 목록과 스케줄러에서 제외한다.
- 비활성 알람에 남아 있을 수 있는 현행·레거시 네이티브 예약과
  `auto_alarm_store` 재부팅 재등록 항목도 취소 경로를 통해 정리한다.
- 비활성 저장 알람의 미등록·잔여 예약 취소를 검증하는 회귀 테스트를 추가했다.

---

## 2026-07-10 (2차): 버스 상세 배지의 노선도 진입 개선

### 수정
- 통합 버스 상세 모달의 버스 번호 오른쪽에 16dp `route_rounded` 아이콘을 추가해
  노선도 이동 가능성을 시각적으로 표시했다.
- 기존 정적 배지를 48dp 최소 높이의 `InkWell`로 변경하고, 현재 노선을 초기값으로
  `RouteMapScreen`에 전달한다. 모달은 `pushReplacement`로 교체되어 뒤로가기 시
  원래 화면으로 복귀한다.
- 툴팁과 TalkBack 라벨을 `N번 노선도 보기`로 통일했다.
- 아이콘·툴팁 표시와 탭 후 노선도 진입을 검증하는 위젯 테스트를 추가했다.

### 검증
- `flutter analyze` 문제 없음, `flutter test` 전체 40건 통과.
- `flutter build apk --release` 성공 (`app-release.apk`, 57.6MB).
- 모바일 감사 스크립트는 저장소 전체의 기존 작은 시각 아이콘을 터치 대상으로
  판정해 397건을 보고했으며, 이번 노선도 배지는 `minHeight: 48`로 기준을 충족한다.
- SM-N976N에 release APK `1.0.3+63` 신규 설치 후 홈 정류장 시트 → 501번 상세
  → `501번 노선도 보기` 배지 탭을 검증했다. 48dp 이상 터치 영역·접근성 라벨,
  501번 노선 정보와 139개 정류장 로드, 시스템 뒤로가기 홈 복귀가 모두 정상이다.

---

## 2026-07-10 (3차): 버스 상세 도착 순서 디자인 개선

### 수정
- `첫 번째 버스`와 `다음 버스`로 분리됐던 제목·카드를 하나의 `도착 예정` 목록으로
  통합하고 표시 중인 버스 수를 `N대`로 노출했다.
- 각 카드에 `먼저 도착`/`다음 도착` 순서 배지를 넣어 도착 시간, 현재 위치,
  남은 정류장을 한 흐름에서 비교하도록 정보 위계를 정리했다.
- 먼저 도착 카드는 primary 계열, 다음 카드는 중립 surface 계열로 구분하고 카드·
  시간 타일 모서리를 8dp로 정리했다.
- 승차 알람 버튼의 실제 터치 영역을 48×48dp로 고정하고 상태별 툴팁을 추가했다.
- `docs/topics/bus-detail-ui.md`에 문제 정의·현행 구조·검증 기준을 문서화하고,
  두 대 도착 정보의 새 구조를 검증하는 위젯 테스트를 추가했다.

### 검증
- `flutter analyze` 문제 없음, `flutter test` 전체 41건 통과.
- `flutter build apk --release` 성공 (`app-release.apk`, 57.6MB).
- 모바일 감사 스크립트는 저장소 전체 시각 아이콘을 터치 대상으로 간주해 기존 포함
  399건을 보고했다. 이번 카드의 실제 알람 액션은 48×48dp로 기준을 충족한다.
- SM-N976N에 업데이트 설치 후 501번 상세에서 `도착 예정 · 2대`, `먼저 도착`,
  `다음 도착` 순서와 긴 정류장명 한 줄 배치를 확인했다. 과거 `첫 번째 버스`,
  `다음 버스` 분리 제목은 노출되지 않는다.

## 2026-07-11 (1차): 급행 노선 상세 카드 색상 정합성 보정

### 수정
- 버스 상세 모달의 `먼저 도착`/`다음 도착` 상단 배지와 첫 카드 강조색이 급행 노선일 때 빨간색 route accent를 따르도록 맞췄다.
- 정류소 목록에서 이미 사용하던 급행 시각 규칙과 상세 카드의 시각 규칙을 통일해, 같은 노선 타입이 화면마다 다른 색으로 보이는 편차를 제거했다.
- 급행 노선의 카드 상단 배지가 실제로 빨간 컨테이너를 가지는지 확인하는 widget test를 추가했다.

### 검증
- 아직 `flutter analyze`와 `flutter test`는 다시 돌리지 않았다. 코드 변경 후 필수 검증으로 실행할 예정이다.


## 2026-07-12 (1차): 급행 상세 상단 배지 색상 보정

### 수정
- 급행2 상세 화면의 상단 노선도 버튼과 버스 번호 배지가 route accent를 따르도록 정리했다.
- 상세 카드 상단의 `먼저 도착` 배지와 주요 강조색도 급행일 때 빨간색으로 유지되게 맞췄다.
- 급행 노선의 상단 route 버튼 gradient와 arrival badge 색을 검증하는 widget test를 추가했다.

### 검증
- 아직 `flutter analyze`와 `flutter test`는 다시 돌리지 않았다. 코드 변경 후 필수 검증으로 실행할 예정이다.

## 2026-07-12 (2차): 급행 route accent 그림자 보정

### 수정
- 급행2 상세에서 상단 노선도 버튼의 그림자색이 기본 primary로 남아 파란 기운이 보이던 부분을 route accent red로 바꿨다.
- 급행 노선의 시각 규칙이 배지, 카드 강조, 버튼 그림자까지 같은 색 기준을 따르도록 정리했다.

### 검증
- `flutter analyze lib/widgets/unified_bus_detail_widget.dart test/unified_bus_detail_express_color_test.dart` 문제 없음.
- `flutter test test/unified_bus_detail_express_color_test.dart` 통과.

## 2026-07-12 (3차): 급행 도착 카드 배경 중립화

### 수정
- 급행 노선의 `먼저 도착` 카드가 빨간 배경으로 보이던 구성을 중립 surface 배경으로 바꿨다.
- 급행 강조는 카드 배경이 아니라 배지와 텍스트, 아이콘 수준으로 제한했다.
- 급행 카드 배경이 빨갛지 않은지와 route 버튼 gradient가 빨간지 확인하는 widget test를 갱신했다.

### 검증
- 아직 `flutter analyze`와 `flutter test`는 다시 돌리지 않았다. 코드 변경 후 필수 검증으로 실행할 예정이다.

## 2026-07-12 (4차): 급행 도착 카드 배경 중립화 정착

### 수정
- 급행 노선의 `먼저 도착` 카드 배경에서 빨간 채도를 제거하고, 카드 배경은 급행/일반 모두 중립 surface 계열로 맞췄다.
- 급행 강조는 배지, 아이콘, 텍스트처럼 국소 요소에만 남겨 카드 덩어리가 과하게 붉어 보이지 않도록 정리했다.

### 검증
- `flutter analyze lib/widgets/unified_bus_detail_widget.dart test/unified_bus_detail_express_color_test.dart` 문제 없음.
- `flutter test test/unified_bus_detail_express_color_test.dart` 통과.

## 2026-07-12 (5차): 급행 도착 시간만 임박 시 적색 강조

### 수정
- 급행2 상세의 `도착 예정` 카드에서 급행 전용 빨간 배경과 배지 강조를 제거하고, 카드 본문은 일반 노선과 같은 중립 톤으로 유지했다.
- 빨간색은 임박한 시간 숫자에만 남기고, `10분` 같은 일반 도착 시각과 `먼저 도착 / 다음 도착` 라벨은 중립으로 유지했다.
- 임박한 시간 숫자가 빨간색으로 바뀌는지와 비임박 카드가 중립인지 확인하는 widget test를 추가했다.

### 검증
- 아직 `flutter analyze`와 `flutter test`는 다시 돌리지 않았다. 코드 변경 후 필수 검증으로 실행할 예정이다.

## 2026-07-12 (6차): 급행 도착 시간만 임박 시 적색 강조 정리

### 수정
- 급행 상세의 `도착 예정` 카드에서 `10분` 같은 일반 도착 시간과 `먼저 도착`/
  `다음 도착` 라벨을 중립으로 유지하도록 다시 정리했다.
- 빨간색은 임박한 시간 숫자에만 남기고, 도착 카드 배경과 배지는 급행/일반 모두
  같은 중립 surface 톤을 쓰도록 맞췄다.
- 급행 카드가 중립이고 `2분`만 적색으로 바뀌는지 확인하는 widget test를 유지했고,
  `10분`이 중립인지 확인하는 검증을 추가했다.

### 검증
- `flutter analyze lib/widgets/unified_bus_detail_widget.dart test/unified_bus_detail_express_color_test.dart` 문제 없음.
- `flutter test test/unified_bus_detail_express_color_test.dart` 통과.
- `flutter build apk --release` 성공 (`app-release.apk`, 57.6MB).
- 연결된 기기 `R3CM70K2YZD`에 APK 재설치 후 앱 재실행 완료.

## 2026-07-12 (7차): 노선 배지 색상 공용화

### 수정
- 노선 배지와 상세 노선도 버튼의 색상 규칙을 `lib/utils/route_branding.dart`로
  공용화했다.
- `직행`은 흰 배경 + 빨간 글자/테두리, `급행`/`순환`/`간선`/`지선`/`출근`/
  `군위`/`투어`/`DRT`는 각 분류별 단색 배경 + 흰 글자로 통일했다.
- 홈 즐겨찾기 버스, 검색 결과 노선 배지, 버스 상세 모달 상단 배지, 노선도 화면
  제목이 같은 분류명을 공유하도록 맞췄다.
- 새 `route_branding` 단위 테스트와 상세 모달 회귀 테스트를 추가했다.

### 검증
- `flutter analyze` 문제 없음.
- `flutter test test/route_branding_test.dart test/unified_bus_detail_express_color_test.dart` 통과.
- `flutter build apk --release` 성공 (`app-release.apk`, 57.7MB).
- 연결된 기기 `R3CM70K2YZD`에 APK 재설치 후 앱 재실행 완료.

## 2026-07-12 (8차): 대구 버스 분류명 정리 및 출근맞춤 라벨 통일

### 수정
- `daegu_bus.md` 기준으로 노선 분류를 `직행버스`, `급행버스`, `순환버스`, `간선버스`, `지선버스`, `출근맞춤버스`로 다시 정리했다.
- 노선 배지 공통 분류 로직에서 `4010`과 `출근맞춤` 계열은 `출근맞춤` 라벨로 표시하도록 맞췄다.
- `docs/topics/route-branding.md`와 `docs/index.md`의 현재 상태 요약도 동일한 분류명으로 갱신했다.

### 검증
- `flutter analyze` 통과.
- `flutter test test/route_branding_test.dart test/unified_bus_detail_express_color_test.dart` 통과.

## 2026-07-12 (9차): 다크모드 정류장 번호 배지 대비 개선

### 수정
- 검색 결과 정류장 카드와 홈의 선택된 정류장 카드에서 정류장 번호를 공용 `StationNumberBadge`로 분리했다.
- 밝은 테마는 `primaryContainer`/`onPrimaryContainer`, 어두운 테마는 `surfaceContainerHighest`/`onSurface`를 쓰도록 바꿔 다크모드에서도 번호가 읽히게 했다.
- 정류장 UI 현재 상태 문서를 새로 추가하고 `docs/index.md`에 등록했다.

### 검증
- `flutter analyze` 통과.
- `flutter test test/station_number_badge_test.dart test/route_branding_test.dart test/unified_bus_detail_express_color_test.dart` 통과.

## 2026-07-12 (10차): 홈 즐겨찾기 버스 노선 칩 브랜드 색상 적용

### 수정
- 홈의 즐겨찾기 버스 카드 `HomeRouteItem`이 `resolveRouteBranding()`을 우선 사용해 노선 칩 배경과 텍스트 색을 함께 결정하도록 바꿨다.
- `직행`처럼 흰 배경을 쓰는 노선은 빨간 글자/테두리로 표시해 다크모드에서도 읽기 쉽게 정리했다.
- 홈 즐겨찾기 버스 카드 현재 상태 문서를 새로 추가하고 `docs/index.md`에 등록했다.

### 검증
- `flutter analyze` 통과.
- `flutter test test/home_favorite_bus_route_branding_test.dart test/station_number_badge_test.dart test/route_branding_test.dart test/unified_bus_detail_express_color_test.dart` 통과.

## 2026-07-12 (11차): 다크모드 일반노선 배지 대비 개선

- 홈 즐겨찾기 버스의 분류되지 않은 일반노선 배지가 폴백 배경 명도에 따라 검정/흰색 글자를 선택하도록 수정했다.
- 흰색 계열 배경에서 흰 글자가 겹치던 문제를 회귀 테스트로 고정했다.
- 검증: `flutter test test/home_favorite_bus_route_branding_test.dart`, `flutter analyze`.

## 2026-07-13: 홈 선택 정류장 내부 ID 표시 제거

- 홈의 선택된 정류장 패널에서 정류장명 아래에 노출되던 `stationId`를 제거했다.
- `stationId`는 버스 조회·알람 처리에는 그대로 전달하고, UI에서만 숨긴다.
- 선택 정류장명은 남고 내부 ID는 렌더링되지 않는 위젯 회귀 테스트를 추가했다.

## 2026-07-13 (2차): 지도 정류장 홈 전환 및 자동알람 사전 진동 억제

### 수정
- 지도에서 유효한 정류장 마커를 선택하면 정류장명과 `홈에서 보기` 액션 카드를 표시한다.
- 홈에 임베드된 지도는 콜백으로 홈 탭과 선택 정류장을 갱신하고, 노선도에서 push된 지도는
  `BusStop`을 Navigator 결과로 반환해 상위 화면이 홈 전환을 이어서 처리한다.
- 자동알람의 5분 전 사전 추적 구간에서는 ETA 변경만으로 진동하지 않고, 남은 정거장
  1~2개 또는 3분 이내(`곧 도착` 포함)일 때만 진동하도록 변경했다. 수동 승차 알람의
  ETA 변경 진동은 유지한다.

### 검증
- `flutter analyze` 통과.
- `flutter test` 전체 51개 통과.
- `./gradlew :app:compileDebugKotlin` 통과.
- `build_release.ps1`의 Play Store AAB 빌드 경로(서명, R8, 리소스 축소, 난독화) 성공.
- Galaxy S25 Ultra(`SM-S938N`), Android 16(API 36), One UI 8 실기기에서 다음을 확인했다.
  - 지도 마커 선택 → `홈에서 보기` → 홈 탭 전환과 정류장 도착 정보 표시 정상.
  - Android 16 Live Update와 Samsung Now Bar 정상 작동.
  - 자동알람 사전 추적/도착 임박 진동, 수동 알람 진동 회귀, TTS 출력 정상.
  - 앱 콜드 스타트와 알림·Promoted Notification·정확 알람·진동·위치·FGS 권한 정상.
- Play Console의 최신 프로덕션/내부 테스트 버전이 `62 (1.0.3)`임을 확인해 다음
  `versionCode 63`이 미사용 상태임을 확인했다. 게시되지 않은 Console 변경과 정책 문제는 없다.

## 2026-07-14: Android 15/16 edge-to-edge 권고 반영

### 수정
- `MainActivity`의 수동 `setDecorFitsSystemWindows(false)`를 AndroidX Views 권고 API인
  `WindowCompat.enableEdgeToEdge(window)`로 교체하고 `super.onCreate()` 뒤에 적용했다.
- 네이티브 Material 컴포넌트를 사용하지 않는데 포함돼 있던 Material 1.12.0 직접 의존성을
  제거해 릴리스 APK에서 `MaterialDatePicker`와 해당 지원 중단 시스템 바 호출 시작점을 제거했다.
- edge-to-edge 설정 회귀 테스트와 현재 상태 문서를 추가했다.

### 확인된 상위 의존성 한계
- Play Console 버전 62의 발견 항목은 `setNavigationBarDividerColor`, `setStatusBarColor`,
  `setNavigationBarColor`이다.
- 새 APK에도 Flutter 3.35.6 Android 임베딩 및 AndroidX 하위 버전 호환 코드의 API 참조는
  남는다. 앱 코드의 직접 호출은 아니므로 Console 경고 해소 여부는 새 APK 업로드 분석 후 확인한다.

### 검증
- `flutter test test/edge_to_edge_config_test.dart` 2개 통과.
- `flutter analyze` 통과.
- `./gradlew :app:compileDebugKotlin` 통과.
- `build_release.ps1 -Apk` 성공: `1.0.3+63`, AAB 미생성.
- 새 릴리스 APK에서 `MaterialDatePicker` 부재를 `apkanalyzer`로 확인했다.

## 2026-07-14 (2차): 지도 도착정보 액션 중복 정리

- 버스핀 팝업과 하단 카드에 정류장명이 이중 표시되던 구조를 정리해, 정류장 정보는
  버스핀에만 표시하고 하단에는 `도착정보 보기` CTA와 닫기만 남겼다.
- 시각적 정류장명을 제거해도 `_actionStation`으로 홈 전환 대상은 유지되며, TalkBack용
  의미 레이블에는 선택한 정류장명과 행동을 함께 제공한다.
- CTA와 닫기 버튼의 터치 영역을 각각 48dp 이상으로 고정했다.
- `flutter test test/map_station_action_card_test.dart` 2개 통과.
- Galaxy S25 Ultra(`SM-S938N`), Android 16 실기기에 `1.0.3+63` 릴리스 APK를
  덮어써 설치한 뒤, 버스핀의 정류장·도착 정보와 하단 `도착정보 보기` CTA가 중복 없이
  표시되고 홈 전환이 정상 작동함을 ADB로 확인했다.
- `flutter analyze` 및 `build_release.ps1 -Apk` 통과. AAB는 생성하지 않았다.

## 2026-07-14 (3차): 지도 도착정보 버튼 크기 조정

> ⚠️ 폐기됨 (2026-07-14): 폭 80% 제한은 실기기에서 레이블을 두 줄로 만들어 제거했다.

- 하단 `도착정보 보기` 버튼 폭을 기존의 80%로 줄이고 시각 높이를 48dp에서 40dp로
  조정했다.
- Material의 패딩된 터치 영역을 적용해 시각 크기와 별개로 최소 48dp 터치 높이는
  유지했다.
- 위젯 테스트에서 377dp 카드 기준 버튼 폭 234.4dp, 시각 높이 40dp, 터치 높이 48dp
  이상을 검증했다.
- `flutter test test/map_station_action_card_test.dart` 2개 및 `flutter analyze` 통과.

## 2026-07-14 (4차): 내부 테스트용 1.0.4 버전 준비

> ⚠️ 폐기됨 (2026-07-14): 아래 SHA-256의 첫 AAB는 지도 CTA 수정본으로 교체됐다.

- 이전 내부 테스트 번들 `1.0.3+63` 이후 사용자 표시 버전을 `1.0.4`로 올렸다.
- 동일 applicationId의 Android `versionCode`는 감소하거나 재사용할 수 없으므로 빌드
  번호를 `1`로 초기화하지 않고 다음 값인 `64`를 적용해 `1.0.4+64`로 설정했다.
- Play Console 관리용 릴리스 이름은 필요하면 `1.0.4 (1)`을 사용할 수 있지만, AAB의
  실제 버전은 `versionName=1.0.4`, `versionCode=64`다.
- `.\build_release.ps1`로 서명·R8 난독화·리소스 축소된 AAB 빌드에 성공했다.
  - 산출물: `build/app/outputs/bundle/release/app-release.aab` (48,478,216 bytes)
  - SHA-256: `BBC416BFC1B23F51889D7E7723196F0AC9886452D67BD5931E1A063618BE7604`
  - 패키징 manifest: `com.devground.daegubus`, `versionName=1.0.4`, `versionCode=64`
- `flutter analyze` 통과.

## 2026-07-14 (5차): 지도 도착정보 CTA 한 줄·높이 개선

> ⚠️ 폐기됨 (2026-07-15): 내부 FilledButton과 4dp 카드 패딩 구조를 단일 48dp 카드로 교체했다.

- Galaxy S25 Ultra(`SM-S938N`, Android 16, 화면 밀도 560dpi)에서 80% 폭으로 줄인
  `도착정보 보기`가 `도착정보 보` / `기` 두 줄로 표시되는 현상을 ADB 캡처로 재현했다.
- 원인인 `FractionallySizedBox(widthFactor: 0.8)`를 제거해 CTA가 남는 폭을 사용하도록
  하고, 레이블을 명시적으로 한 줄 처리했다.
- 카드 상하 패딩을 12dp에서 4dp로 줄이고 X 아이콘을 20dp로 낮췄다. CTA와 닫기
  버튼의 실제 터치 높이/영역은 각각 48dp 이상을 유지한다.
- 위젯 테스트 2개와 `flutter analyze`가 통과했다.
- 로컬 릴리스 APK는 Play 배포 앱과 서명이 달라 실기기 덮어쓰기가 거부됐다. 앱 삭제는
  하지 않아 사용자 데이터를 보존했으며, 내부 테스트 배포 후 실기기 확인이 필요하다.
- 수정본 `1.0.4+64` AAB 빌드 성공:
  - 크기: 48,477,767 bytes
  - SHA-256: `E5F8210A1E4ED78F282865627CAE8A133844BAD852FFFA03EBC096A6DE5A1626`

## 2026-07-15: 내부 테스트 AAB versionCode 65 준비

- `pubspec.yaml`을 `1.0.4+65`로 올려 다음 Google Play 내부 테스트 업로드를 준비했다.
- `flutter analyze` 통과.
- `.\build_release.ps1` AAB 빌드 성공:
  - 패키지: `com.devground.daegubus`
  - `versionName=1.0.4`, `versionCode=65`
  - 크기: 48,477,748 bytes
  - SHA-256: `4095982196912368AA093057E279EA627270E5CCCB49B5B3A63C0601CDCE46DC`
- 빌드 중 Android Studio와 command-line tools 간 SDK XML 버전 불일치 경고가 1건
  출력됐으나 Gradle 작업과 AAB 생성은 성공했다.

## 2026-07-15 (2차): 지도 도착정보 액션 단일 카드화

- 하단 액션의 바깥 카드 안에 있던 `FilledButton`을 제거해 중첩 상자 표현을 없앴다.
- 바깥 카드 높이를 48dp로 줄이고, 왼쪽 액션은 `InkWell` 리플과 TalkBack 의미 레이블을
  유지했다. 오른쪽 닫기 버튼도 독립된 48dp 터치 영역을 유지한다.
- 두 액션 사이에는 얇은 세로 구분선만 남겨 단일 표면 안에서 역할을 구분한다.
- `flutter test test/map_station_action_card_test.dart` 2개 및 `flutter analyze` 통과.

## 2026-07-15 (2차): 배포·검증 후속 상태 문서화

- `1.0.4+65`는 로컬 AAB 빌드 완료 상태이며, Play Console 업로드·내부 테스트 배포·
  Play 배포본 실기기 검증이 완료됐다고 간주하지 않도록 릴리스 상태 단계를 문서화했다.
- 지도 CTA의 최신 한 줄 레이아웃은 위젯 테스트까지 확인됐고, Play 배포본에서의
  실기기 확인은 후속 항목으로 분리했다.
- Play Console 지원 중단 API 재분석과 SDK XML 버전 불일치 경고 해소도 현재 후속
  확인 항목으로 모았다.
- `docs/topics/follow-up-status.md`를 추가하고 문서 색인에 등록했다.

## 2026-07-15 (3차): versionCode 65 배포 확인 및 66 준비

- 사용자 확인으로 `1.0.4+65`의 Google Play 전체 출시가 완료됐고, 지도에서 홈 화면으로
  정류장 도착 정보를 여는 흐름과 홈 정류장 즐겨찾기 별표가 정상 표시됨을 기록했다.
- 내부 FilledButton을 제거한 단일 48dp 지도 액션 카드 변경을 다음 배포에 포함하기 위해
  `pubspec.yaml`을 `1.0.4+66`으로 올렸다.
- `flutter test test/map_station_action_card_test.dart` 2개와 `flutter analyze` 통과.
- `.\build_release.ps1` AAB 빌드 성공:
  - 패키지: `com.devground.daegubus`
  - `versionName=1.0.4`, `versionCode=66`
  - 크기: 48,477,294 bytes
  - SHA-256: `AE6D71EB19546A98B9EB17089837FE94F5D2E7FF4473D3B8A5FF1797F6901EB5`

## 2026-07-25: 1.0.4+66 로컬 sideload 실기기 검증

- Galaxy Note10+(`SM-N976N`, adb 시리얼 `R3CM70K2YZD`)에 `.\build_release.ps1 -Apk`로
  만든 `1.0.4+66` 릴리스 서명 APK를 `adb install -r`로 덮어썼다. 기존 설치본
  (`1.0.3+63`)과 서명이 동일해 데이터 손실 없이 업데이트됐다 — 서명이 다르면
  `INSTALL_FAILED_UPDATE_INCOMPATIBLE` 오류가 나며, 그 경우 사용자 데이터 보존을
  위해 `uninstall`은 하지 않기로 했다 (2026-07-14 (5차) 항목과 동일한 판단).
- `adb shell input tap`과 `uiautomator dump`로 지도 마커 탭 → 팝업(정류장명+도착정보)
  → 하단 단일 CTA → CTA 탭 → 홈 탭 전환까지 전체 흐름을 재현해 확인했다.
  - 하단 CTA의 접근성 레이블이 `"<정류장명> 도착정보 보기"`(예: `칠성고가도로하단
    도착정보 보기`)로 확인돼, 시각적으로는 정류장명을 반복하지 않지만 TalkBack
    레이블에는 포함된다는 문서 서술과 일치함을 확인했다.
  - CTA 탭 후 홈 탭이 활성화되고 "근처 정류장" 목록에서 해당 정류장이 하이라이트되며
    하단에 도착정보 카드가 펼쳐지는 것을 스크린샷으로 확인했다.
  - WebView 기반 지도 마커라 좌표 추정만으로는 JS↔Flutter 브릿지 이벤트가 재발화되지
    않는 경우가 있었다(이미 선택된 마커 재탭 시). `uiautomator dump`로 정확한
    bounds를 구해 새 마커를 탭하는 방식으로 우회했다 — 앱 버그는 아니고 조사 방법의
    한계였다.
- `adb logcat -d *:E`에 `daegubus`/`FATAL` 관련 항목 없음, 조작 도중 프로세스가
  계속 실행 중임(`pidof`)을 확인해 크래시가 없었음을 확인했다.
- **이 검증은 로컬 sideload 기준이며 Play 배포본 검증이 아니다.**
  `docs/topics/release-versioning.md`의 "검증됨" 단계(Play 배포본 실기기 확인)는
  아직 미충족 상태다.

## 2026-07-25: BusAlertService.kt 분리 — 1단계 (명령 파싱 분리)

`docs/refactoring-plan.md` 작업 1의 1단계(명령 파싱 분리)만 진행했다.

### 수정
- `sealed class ServiceCommand`와 `parseCommand()`를 `BusAlertCommandParser.kt`(신규,
  같은 `services` 패키지)로 이동했다. `intent.getStringExtra` 등 Intent extras만
  읽는 순수 함수라 Context/서비스 상태 의존이 없어 계획서가 권장한 첫 단계였다.
- verbatim 이동: 본문은 들여쓰기 차이와 로컬 `ACTION_*` 별칭 대신 `BusActions.*`를
  직접 참조하는 것만 다르고 로직은 동일함을 `diff`로 대조했다.
- `ServiceCommand`가 같은 패키지의 top-level 선언이 되면서 `BusAlertService.kt` 쪽의
  `parseCommand(intent)` 호출부와 `is ServiceCommand.X` 사용부는 수정 없이 그대로
  컴파일된다 (Kotlin이 멤버 함수 제거 후 패키지 top-level 함수로 자동 해석).
- `BusAlertService.kt`: 2,535 → 2,469줄.

### 남은 작업 (작업 1의 2~4단계, 다음 세션)
- 2단계 `stopSpecificTracking`(642~853행)/`stopAllTracking`/`stopTrackingForRoute`
  통합 이동은 `this`(Context/Service), `isInForeground`, `stopForeground`/`stopSelf`,
  WorkManager, 브로드캐스트, 여러 HashMap 상태에 강하게 결합돼 있어 1단계보다
  훨씬 위험도가 높다. 실기기 스모크 없이 한 세션에서 밀어붙이지 않기로 하고
  여기서 멈췄다.
- 3단계(자동알람 경량 모드 이동), 4단계(알림 조립 이동)는 아직 손대지 않음.

### 검증
- `.\gradlew.bat :app:compileDebugKotlin`이 저장소에 커밋돼 있지 않아(`.gitignore`
  대상) `C:\Users\sh953\.gradle\wrapper\dists\gradle-8.11.1-bin\...\bin\gradle.bat
  --project-dir android :app:compileDebugKotlin`로 대체 실행해 통과를 확인했다.
  (Flutter가 최초 빌드 시 `gradlew`/`gradlew.bat`를 생성해준다 — 이후 세션에서는
  일반 `.\gradlew.bat` 사용 가능할 것.)
- `git show HEAD:...` 원본과 신규 파일을 `diff`로 대조해 이관 누락이 없음을 확인.

## 2026-07-25 (2차): BusAlertService.kt 분리 — 2단계 축소 (stopTrackingForRoute만 이동)

계획서 작업 1의 2단계("중지 로직 통합": `stopSpecificTracking`/`stopAllTracking`/
`stopTrackingForRoute`)를 시도했으나, 세 함수를 한 번에 옮기기엔 위험도가 너무
높다고 판단해 `stopTrackingForRoute` 하나만 이동하고 멈췄다.

### 조사 결과 — 왜 세 함수를 한 번에 옮기지 않았나
- `stopTrackingForRoute`(53행)는 이미 public API(채널 핸들러가 직접 호출)이고,
  이미 `BusAlertTrackingManager` 생성자에 콜백으로 주입되어 자기 자신을 되부르는
  구조였다 — 옮기면 오히려 간접 호출 한 겹이 없어진다. 필요한 의존성도
  `Service` 참조 + 컬렉션 4개 + 콜백 3개로 국한된다.
- 반면 `stopSpecificTracking`(212행)과 `stopAllTracking`(171행)은 서비스
  라이프사이클 상태(`isServiceActive`, `instance`(companion), `isManuallyStoppedByUser`,
  `lastManualStopTime`, `isAutoAlarmMode`, `autoAlarmStartTime`)를 직접 쓰고,
  `stopSpecificTracking`이 `stopAllTracking()`을 내부에서 호출하는 등 서로 얽혀
  있다. WorkManager 태그 취소, `checkAndStopServiceIfNeeded`/
  `sendCancellationBroadcast`/`sendAllCancellationBroadcast`/`stopMonitoringTimer`/
  `stopTtsTracking` 같은 private 헬퍼도 다른 코드 경로(예: `checkArrivalAndNotify`,
  `updateForegroundNotification`)와 공유돼 있어, 옮기려면 생성자 콜백을 10개
  이상 더 추가해야 했다.
- 이 정도 규모의 상태 이관은 계획서가 명시한 함정(포그라운드 서비스 타이밍,
  코루틴 스코프 소유권)이 실제로 발생할 수 있는 지점이고, 실기기 스모크
  없이는 `stopSelf()`/`stopForeground()` 순서가 꼬여도 컴파일만으로는 못 잡는다.
  그래서 여기서 멈추고 다음 세션(실기기 접근 가능할 때)으로 미뤘다.

### 수정
- `BusAlertTrackingManager`가 `service: Service`, `monitoredRoutes`,
  `arrivingSoonNotified`, `hasNotifiedTts`, `hasNotifiedArrival`,
  `generateNotificationId`(콜백), `setInForeground`(콜백), `ongoingNotificationId`를
  생성자로 받도록 확장하고 `stopTrackingForRoute`를 그 안으로 이동했다.
  `BusAlertNotificationUpdater`가 이미 쓰고 있던 "Service 참조를 직접 주입"
  패턴을 그대로 따랐다.
- verbatim 이동: 본문 차이는 `getSystemService`/`stopForeground`/`stopSelf`
  앞에 `service.`를 붙인 것과 `isInForeground = false` → `setInForeground(false)`,
  `ONGOING_NOTIFICATION_ID` → `ongoingNotificationId` 뿐임을 `diff`로 확인.
- `BusAlertTrackingManager.startTrackingInternal`의 자체 오류 복구 경로(2곳)에서
  이전엔 생성자 콜백 `stopTrackingForRoute(routeId, true)`를 호출했는데, 실제
  함수 시그니처의 두 번째 파라미터는 `stationId`이므로 `cancelNotification = true`
  named argument로 고쳐 호출했다 (기계적 치환이 아니라 의미를 보존하기 위한
  필수 수정).
- `BusAlertService.stopTrackingForRoute`의 public 시그니처는 그대로 두고 본문만
  `trackingManager.stopTrackingForRoute(...)` 위임으로 교체했다.
- `BusAlertService.kt`: 2,469 → 2,430줄.

### 남은 작업 (작업 1의 2단계 나머지 + 3~4단계)
- `stopSpecificTracking`/`stopAllTracking` 통합 이동은 다음 세션에서, 가능하면
  실기기 스모크(승차 알람 중지, 자동알람 중지, 모든 추적 중지 후 서비스 종료)를
  준비해두고 진행할 것.
- 3단계(자동알람 경량 모드 이동), 4단계(알림 조립 이동)는 아직 손대지 않음.

### 검증
- `gradle.bat --project-dir android :app:compileDebugKotlin` 통과.
- `git show HEAD:...` 원본과 신규 위치를 `diff`로 대조해 의도한 치환 외
  변경이 없음을 확인 (위 "수정" 항목의 치환 목록과 diff 결과가 일치).

## 2026-07-25 (3차): BusAlertService.kt 분리 — 작업 1 완료 (2단계 나머지 + 3~4단계)

사용자가 이전 세션의 진행분(1~2단계 일부)을 main에 머지·컴파일 확인한 뒤, 실기기
검증은 오케스트레이터가 adb로 별도 진행하기로 하고 이 세션에서 나머지 단계를 계속
진행하도록 요청했다. `docs/refactoring-plan.md` 작업 1의 2단계 나머지
(`stopSpecificTracking`/`stopAllTracking`)와 3~4단계(자동알람 경량 모드, 알림 조립)를
모두 완료했다. 커밋 3개, 매 단계 컴파일 + `git show HEAD:...` diff 대조로 verbatim
이동만 있었음을 확인했다.

### 2단계 나머지: stopSpecificTracking/stopAllTracking → BusAlertTrackingManager
- 두 함수 모두 **동기 함수**(코루틴을 스폰하지 않음)라는 걸 실제로 읽고 확인 —
  이전 세션에서 우려했던 코루틴 스코프 소유권 문제는 애초에 해당 없었다.
- `BusAlertTrackingManager` 생성자에 `isServiceActive`/`isManuallyStoppedByUser`
  등 서비스 라이프사이클 상태의 getter/setter 콜백 15개, `cachedBusInfo`,
  `autoAlarmNotificationId`를 추가했다.
- `sendCancellationBroadcast`(+ 백업 캐시 `sentCancellationEvents`/`eventTimeouts`)는
  호출부가 이 두 함수뿐이라 (grep 확인) 같이 이관 — 안 옮기면 죽은 코드로 남을
  뻔했다.
- 두 함수 모두 `private`였고 외부(다른 파일) 호출부가 없어 public 위임 스텁 없이
  호출부(`onStartCommand` 디스패치 2곳, `stopBusTracking`/`stopAllBusTracking`
  래퍼, `onDestroy`)를 `trackingManager.stopX()`로 직접 바꿨다.
- `BusAlertService.kt`: 2,430 → 2,021줄.

### 3단계: 자동알람 경량 모드 → BusAlertAutoAlarmNotifier
- `BusAlertAutoAlarmNotifier`는 이미 `service: BusAlertService` 전체 참조를 갖고
  있었다(콜백 주입이 아님) — `service.isInForeground`/`service.serviceScope`를
  이미 직접 읽고 쓰는 걸 확인하고 같은 패턴을 따랐다.
- 필요한 `private` 멤버 18개(`mainHandler`, `notificationHandler`,
  `ttsController`, `monitoringJobs`, `activeTrackings`, `pendingAutoAlarms`,
  `monitoredRoutes`, `cachedBusInfo`, `autoAlarmTimeoutRunnable`,
  `isAutoAlarmMode`, `autoAlarmStartTime`, `autoAlarmTimeoutMs`,
  `alarmSoundPlayer`, `currentAutoAlarmBusNo/StationName/RouteId`,
  `startTracking()`, `updateForegroundNotification()`)를 `internal`로 넓혔다.
- **함정**: 이동한 함수들의 `Log.d(TAG, ...)`가 원래 `BusAlertService`의
  `TAG="BusAlertService"`를 가리켰는데, `BusAlertAutoAlarmNotifier`는 자기 TAG가
  `"BusAlertAutoAlarmNotifier"`다. 그대로 옮기면 실기기 logcat 필터링이 조용히
  깨질 뻔했다 — 리터럴 `"BusAlertService"`로 치환해 원래 태그를 보존했다.
- `updateAutoAlarmBusInfo`는 저장소 전체 grep으로 외부 호출부가 0건임을 확인했지만
  `public`이라 위임 스텁을 남겼다 (계획서의 죽은 코드 삭제 기준은 `private`
  한정이라 삭제하지 않음).
- `BusAlertService.kt`: 2,021 → 1,803줄.

### 4단계: 알림 조립 → BusAlertNotificationUpdater
- `BusAlertNotificationUpdater`의 생성자 타입을 `service: Service` →
  `service: BusAlertService`로 넓혔다(호출부는 이미 `this`를 넘기고 있어서
  호출부 수정 0건). 3단계와 같은 "전체 참조 + internal 멤버" 패턴을 재사용.
- `resolveStationIdIfNeeded`(다른 호출부가 남아 있어 이관하지 않고 `internal`로만
  전환)와 `CHANNEL_ID_ALERT`도 `internal`로 넓혔다.
- `showOngoingBusTracking`/`updateTrackingNotification`은 `BusTrackingChannelHandler`가
  직접 호출하므로 public 위임 스텁 유지. `showBusArrivingSoon`은 외부 호출부
  0건이지만(grep) public이라 스텁 유지.
- `BusAlertService.kt` 내부 호출부 7곳(`onCreate`/`initialize`의 `showOngoing`
  콜백 2곳, 자동알람/도착 확인 알림 경로, `showNotification` 오버로드)을
  `notificationUpdater.showOngoingBusTracking(...)`로 갱신.
- `BusAlertService.kt`: 1,803 → 1,620줄.

### 패턴 정리 (다음에 비슷한 이동을 할 때)
2단계(콜백 주입)보다 3~4단계(협력 클래스가 `service: BusAlertService` 전체 참조를
갖고 필요한 멤버를 `internal`로 넓히는 방식)가 diff가 훨씬 작고 실수 여지가
적었다. **다음 유사 이동은 콜백 주입보다 이 패턴을 먼저 고려할 것.**

### 최종 결과
`BusAlertService.kt`: 2,535 → 1,620줄. 계획서 목표였던 ~1,200줄에는 못 미쳤지만
4단계 모두 완료. 남은 1,620줄은 대부분 서비스 라이프사이클 자체와 여러 협력
클래스를 넘나드는 조정 로직이라, 더 줄이려면 이 작업의 범위를 넘어서는 새로운
설계 판단이 필요하다 — 별도 작업으로 백로그에 남긴다.

### 실기기(adb) 검증 필요 항목 — 오케스트레이터가 이어서 확인
아래는 코드 검토·컴파일·diff 대조만으로는 확신할 수 없는, 실기기에서 반드시
확인해야 하는 시나리오다 (각 커밋 메시지에도 동일 내용 기록):

- **수동 알람 중지** (`stopSpecificTracking`): 알람 리스트 삭제 경로와
  리스트 유지(TTS만 중지) 경로 모두, 올바른 알림 ID가 취소되고 마지막 추적이면
  포그라운드 서비스가 실제로 중지되는지.
- **전체 알람 중지** (`stopAllTracking`): UI에서 호출, `ACTION_STOP_TRACKING`
  브로드캐스트, 앱 스와이프 종료(`onDestroy`) 세 경로 모두 알림/WorkManager
  작업이 완전히 정리되고 서비스가 고아 포그라운드 서비스로 남지 않는지.
- **자동알람 시작** (토글 기반 + Flutter 트리거 양쪽): 5초 제한 안에 포그라운드
  서비스가 실제로 시작되는지, 공휴일 게이트/TTS-vs-사운드 분기가 정상 동작하는지.
- **자동알람 타임아웃**: `mainHandler.postDelayed`로 예약된 타임아웃 Runnable이
  설정된 시간 후 실제로 발화해 알람을 정리하는지.
- **자동알람 중복 트리거 방지** (`pendingAutoAlarms`): 같은 노선을 짧은 간격으로
  두 번 트리거해도 중복 시작되지 않는지.
- **자동알람 중지** (수동/타임아웃/공휴일 감지 3가지 경로): 알림 취소, 추적 맵
  정리, 다른 추적이 없으면 포그라운드 서비스가 idle로 전환되는지.
- **알림 렌더링**: 수동/자동 알람 모두 버스 번호·정류장·ETA가 올바르게 표시되고,
  ETA/위치 갱신 시 알림이 새로 생기지 않고 같은 알림이 갱신되는지.
- **stationId 보정 재시도 경로** (`effectiveStationId`가 비어있거나 짧을 때):
  보정 후 알림이 실제로 갱신되는지 (조용히 누락되지 않는지).
- **1초 후 백업 `notify()`**: 알림이 눈에 띄게 깜빡이지 않으면서 안전망으로
  동작하는지.
- **알림에서 취소 탭 연타**: `sentCancellationEvents`/`eventTimeouts`(이동됨)
  기반 중복 방지가 여전히 중복 취소 이벤트를 막는지.

## 2026-07-28: BusAlertService.kt 추가 축소 — 1b-1 완료 (하단 유틸/확장 함수 분리)

`docs/refactoring-plan.md` 작업 1b의 1b-1 단계를 완료했다. `NotificationDismissReceiver`,
`isSamsungOneUi()`, `getNotificationChannels()`, `StationArrivalOutput`/`RouteStation`/
`BusInfo`(모델)/`StationArrivalOutput.BusInfo`의 `toMap()` 확장 함수 4개 — 전부
서비스 인스턴스 상태에 의존하지 않는 top-level 선언이라 계획서대로 새 파일
`BusAlertModels.kt`(같은 `services` 패키지)로 verbatim 이동했다.

- 이동 대상은 파일 맨 끝(1562~1620행)이라 잘라내기가 단순했다. `git show HEAD:...`로
  원본 블록과 새 파일 본문을 diff 대조해 이동 외 변경이 없음을 확인했다(새로 추가한
  `import com.devground.daegubus.models.BusInfo` 한 줄 제외 — `BusAlertService.kt`는
  이미 이 import를 갖고 있었지만 새 파일은 독립 파일이라 필요).
- `StationArrivalOutput`/`RouteStation`은 `BusApiService.kt`(같은 `services` 패키지)에
  정의돼 있어 import 없이 그대로 참조 가능했다.
- **함정 확인 결과**: `getNotificationChannels`는 저장소 전체에서 정의부 외 호출부가
  0건(grep 확인) — 계획서가 우려했던 "다른 파일에서 채널 생성 로직이 호출"하는
  경우는 실제로는 없었다. `isSamsungOneUi()`는 `BusAlertAutoAlarmNotifier.kt`(같은
  패키지)에서 호출 중 — 같은 패키지라 import 없이 그대로 컴파일됨.
  `NotificationDismissReceiver`도 저장소 어디서도(매니페스트 포함) 참조되지 않는
  걸 확인했으나, 계획 범위가 "이동"이지 "삭제 판단"이 아니므로 그대로 옮겼다(죽은
  코드 삭제는 `private` 한정이라는 계획서 기준에도 해당 안 됨 — public 클래스).
- 검증: `gradlew`가 저장소에 없어(`.gitignore` 대상) 캐시된 Gradle 8.11.1 배포판을
  `--project-dir android`로 직접 호출해 `:app:compileDebugKotlin` 통과 확인.
- `BusAlertService.kt`: 1,620 → 1,563줄 (계획서 완료 기준 "≤ ~1,565줄" 충족).
  `BusAlertModels.kt` 신규 69줄. 커밋 `9bf8b2d`.
- 다음 세션은 1b-2(취소 로직 → `BusAlertTrackingManager`, ~130줄)로 진행하면 된다.

## 2026-07-28 (2차): BusAlertService.kt 추가 축소 — 1b-2 완료 (취소 로직 → BusAlertTrackingManager)

`docs/refactoring-plan.md` 작업 1b의 1b-2 단계를 완료했다. `cancelOngoingTracking`/
`cancelNotification`/`cancelAllNotifications`/`stopTrackingIfIdle`/
`sendAllCancellationBroadcast`를 `BusAlertTrackingManager`로 이관했다.

- **새 콜백 0개로 끝남**: 이동 대상 5개 함수가 필요로 하는 의존성(`service`,
  `activeTrackings`/`monitoredRoutes`/`monitoringJobs`,
  `isInForegroundProvider`/`setInForeground`, `ongoingNotificationId`/
  `autoAlarmNotificationId`, `checkAndStopServiceIfNeeded`)이 작업 1의 2단계에서
  이미 생성자에 다 들어가 있었다 — 계획서가 우려한 "콜백 10개 이상 추가" 신호는
  발생하지 않았다.
- `sendAllCancellationBroadcast`는 기존에 콜백 파라미터(`sendAllCancellationBroadcast:
  () -> Unit`)로 주입되고 있었는데, 함수 본체를 `BusAlertTrackingManager` 안으로
  옮기면서 그 콜백 파라미터 자체를 제거했다 — 클래스 내부 호출(`stopAllTracking()`
  안의 601행)은 이제 로컬 멤버 함수로 자동 resolve되어 diff 없이 그대로 컴파일됨.
  생성자 호출부 2곳(`onCreate`/`initialize`)에서 `::sendAllCancellationBroadcast`
  인자만 제거.
- **함정 확인 결과**: `cancelOngoingTracking`은 `BusApiChannelHandler.stopBusTracking`이
  `activity.busAlertService?.cancelOngoingTracking()`로 외부 호출 중이라(grep 확인)
  공개 시그니처를 유지하고 위임 스텁만 남겼다. `cancelNotification`/
  `cancelAllNotifications`는 계획서가 우려한 대로 public이지만, 실제로는 채널
  핸들러의 동명 메서드(`cancelOngoingTracking(result)`/`cancelAllNotifications(result)`)가
  이 서비스 메서드를 호출하는 게 아니라 `stopAllBusTracking()`을 직접 호출하고
  있어서 — 외부 호출부는 0건이었다. 그래도 작업 1의 선례(외부 호출부 0건인 public
  메서드도 삭제 대신 위임 스텁 유지)를 따라 스텁을 남겼다.
- `stopTrackingIfIdle`/`sendAllCancellationBroadcast`는 원래 `private`였고 서비스
  내부 호출부만 있어서(각각 2곳) 스텁 없이 호출부를 `trackingManager.X()`로 직접
  바꿨다. 두 함수 모두 매니저 안에서는 `internal`로 선언 — cross-class 호출은
  여전히 필요하지만 앱 외부에 노출할 이유는 없어서.
- **죽은 코드 발견**: 계획서 대상 목록의 `checkAndStopService()`(1212행, `checkAndStopServiceIfNeeded`와는
  별개 함수)가 저장소 전체에서 정의부 외 호출부 0건임을 grep으로 확인했다 — `private`
  + 참조 0건이라 공통 원칙의 죽은 코드 삭제 기준에 정확히 해당한다. 계획서는 이
  함수를 "이관 대상"으로 적어뒀지만, 이관 대신 삭제했다(이관은 사용되지 않는
  로직을 그대로 다른 파일로 옮기는 것뿐이라 가치가 없음). 삭제 사실을 커밋 메시지에
  명시했다.
- 검증: `git show HEAD:...`로 원본 5개 함수 본문과 새 위치를 정규화(참조 치환 역변환)
  후 diff 대조 — 이동 외 변경 없음 확인. `:app:compileDebugKotlin` 통과.
- `BusAlertService.kt`: 1,563 → 1,444줄 (계획서 완료 기준 "≤ ~1,435줄"에는 9줄
  못 미쳤음 — 이관 코드에 붙인 "어디서 이관됐는지" 주석 몇 줄 때문. 실질적 로직
  이동은 계획대로 끝났다). `BusAlertTrackingManager.kt`: 705 → 822줄. 커밋 `9c35604`.
- 다음 세션은 1b-3(도착 확인/추적정보 갱신 클러스터 → 신규 협력 클래스, ~340줄,
  실기기 검증 중요)로 진행하면 된다.

## 2026-07-28 (3차): BusAlertService.kt 추가 축소 — 1b-3 완료 (도착 확인/추적정보 갱신 클러스터 → BusAlertTrackingManager)

`docs/refactoring-plan.md` 작업 1b의 1b-3 단계를 완료했다. `updateBusInfo`/
`updateBusInfoFromFlutter`/`checkNextBusAndNotify`/`checkArrivalAndNotify`/
`updateTrackingInfoFromFlutter`를 이관했다.

- **신규 파일 대신 기존 클래스 확장**: 계획서가 지시한 대로 "겹치는 협력 클래스가
  있는지" 먼저 확인했더니, 이동 대상 5개 중 3개(`updateBusInfo`,
  `checkArrivalAndNotify`, `checkNextBusAndNotify`)가 이미 `BusAlertTrackingManager`의
  추적 루프(`startTrackingInternal`) 안에서 콜백(`::updateBusInfo` 등)으로 호출되고
  있었다 — `BusAlertArrivalMonitor.kt`라는 새 파일 대신 `BusAlertTrackingManager`를
  확장하는 게 명백히 맞는 선택이었다.
- **콜백 3개 제거, 4개 신설**: 이동 대상 함수들이 이미 생성자에 있던 콜백
  (`updateBusInfo`/`checkArrivalAndNotify`/`checkNextBusAndNotify` 콜백 자체)을
  이관 후 셀프 호출로 대체할 수 있어 제거했다(1b-2의 `sendAllCancellationBroadcast`와
  같은 패턴). 대신 이전까지 서비스 밖으로 나갈 통로가 없던 의존성 4개를 새로
  추가했다: `notificationHandler`(`buildOngoingNotification` 호출용),
  `restartPreventionDurationMs`, `lastManualStopTimeProvider`(기존엔 setter만
  있고 getter가 없었음), `alertOnArrivalOnlyProvider`. 순증가 1개로 계획서가
  경계했던 "콜백 10개 이상" 신호와는 거리가 멀었다.
- `MAX_CONSECUTIVE_ERRORS` 상수(companion object, `private`)가 `updateBusInfo`의
  유일한 사용처였다 — 이관하면서 `BusAlertTrackingManager`의 companion object에
  새로 선언하고 `BusAlertService`에서는 삭제했다.
- Public 메서드(`updateBusInfoFromFlutter`/`updateTrackingInfoFromFlutter`)는
  각각 `BusApiChannelHandler`/`BusTrackingChannelHandler`가 외부에서 호출하므로
  위임 스텁 유지. `updateTrackingInfoFromFlutter`의 서비스 내부 호출부 2곳은
  이미 public 스텁을 그대로 호출하는 형태라 수정 불필요했다. `updateBusInfo`는
  `private`였고 내부 호출부가 `onStartCommand` 안에 1곳 있어 `trackingManager.
  updateBusInfo(...)`로 직접 교체(스텁 없음, 1b-2와 같은 판단).
- 검증: `git show HEAD:...`로 원본 5개 함수 본문과 새 위치를 정규화(참조 치환
  역변환) 후 diff 대조 — private→fun 가시성 변경, 콜백/프로바이더 치환, trailing
  공백 정리 외에는 차이 없음 확인. `:app:compileDebugKotlin` 통과.
- `BusAlertService.kt`: 1,444 → 1,101줄 (계획서 완료 기준 "≤ ~1,095줄"에는 6줄
  못 미쳤음 — 1b-1/1b-2와 같은 이유, 이관 출처 주석). `BusAlertTrackingManager.kt`:
  822 → 1,195줄. 커밋 `50f6095`.
- **실기기 미검증**: 이 클러스터는 TTS 발화와 알림 갱신을 실제로 트리거하는
  지점이라 devlog 2026-07-25 (3차)가 남긴 확인 목록("알림 렌더링", "stationId
  보정 재시도", "1초 후 백업 notify()")이 여전히 유효하다. 오케스트레이터가 adb로
  이어서 확인하기로 하고, 이 세션은 코드 이동 완료를 기준으로 넘어간다.
- 다음 세션은 1b-4(onStartCommand 디스패치 본문 축소, ~390줄, 고위험) 진행 여부를
  판단하면 된다 — 1b-1~3 합계로 목표(~1,200줄)를 이미 달성했으므로(1,101줄),
  계획서에 따르면 1b-4는 필수가 아니다.

## 2026-07-28 (4차): 작업 1b — 1b-4 보류 확정 (사용자 확인)

사용자가 1b-4(onStartCommand 디스패치 본문 축소)를 스킵하기로 확인했다 — 1b-1~3
완료로 목표(~1,200줄)를 이미 달성(1,101줄)했고, foreground 서비스 시작 타이밍에
직결된 가장 위험한 변경을 지금 굳이 할 이유가 없다는 판단. `refactoring-plan.md`
1b-4 체크박스는 미완료로 남기고(예정에 없음), 상단 작업 목록의 "작업 1b" 한 줄만
갱신했다.

## 2026-07-28 (5차): BusAlertService.kt 1b 실기기 검증 (수동 알람 시작/중지)

`1.0.4+66` 릴리스 서명 APK(main, 1b-1~3 병합 후)를 Galaxy Note10+(`R3CM70K2YZD`)에
sideload 설치해 devlog 2026-07-25 (3차)에 남긴 실기기 검증 목록 중 두 항목을
확인했다.

### 방법
- 즐겨찾기 버스 623번 행의 알람 종(🔔) 아이콘을 탭해 수동 승차 알람 시작 →
  같은 아이콘을 다시 탭해 중지.
- `adb shell dumpsys notification --noredact`로 알림 내용과 취소 여부,
  `adb shell dumpsys activity services`로 서비스 foreground 상태,
  `adb logcat -d *:E`로 크래시 여부를 확인.

### 결과
- **알림 렌더링**: 시작 직후 `bus_tracking_ongoing` 채널에 `title="623번 8분"`,
  `text="새동네아파트앞 · 8분 [성북시장앞]"`, 액션 "추적 중지" 알림이 정상
  게시됨 (`updateBusInfo`/`checkArrivalAndNotify`/`updateTrackingInfoFromFlutter`
  클러스터가 1b-3에서 `BusAlertTrackingManager`로 이동한 뒤에도 정상 동작).
- **수동 알람 중지** (`stopSpecificTracking`, 1b-2에서 이동): 종 아이콘 재탭 →
  "623번 승차 알람이 해제되었습니다" 토스트, `dumpsys notification`에서 id=1
  알림이 활성 목록에서 사라지고 `mArchive`에만 남음(정상 취소) 확인.
- **고아 포그라운드 서비스 아님**: 중지 후 `dumpsys activity services`에서
  `BusAlertService`가 `startRequested=false`로, `MainActivity`의 일반
  `bindService` 연결만 남고 foreground 상태가 아님을 확인.
- `adb logcat -d *:E`에 `daegubus` 관련 FATAL/에러 없음(SELinux audit·광고 SDK
  경고만 있었고 무관함).

### 아직 안 함
- 전체 알람 중지(브로드캐스트/앱 스와이프 종료 경로), 자동알람 시작·타임아웃·
  중복방지·중지, stationId 보정 재시도, 1초 후 백업 `notify()`, 취소 탭 연타
  — devlog 2026-07-25 (3차) 목록에서 이 항목들은 여전히 미확인 상태다.

## 2026-07-28 (6차): BusAlertService.kt 1b 실기기 검증 — 전체 중지·취소 연타·앱 종료

`1.0.4+66`(1b-1~3 병합본) sideload 상태에서 devlog 2026-07-25 (3차) 목록의
잔여 항목 일부를 Galaxy Note10+(`R3CM70K2YZD`)에서 추가로 확인했다.

### 전체 알람 중지 (다중 추적 → 알림 액션 경유)
- 623번·304번 두 알람을 동시에 걸어 `bus_tracking_ongoing` 알림 1개에
  InboxStyle 2줄(`623 (새동네아파트앞): 22분 [...]`, `304 (새동네아파트앞): 26분
  [...]`)로 병합 표시됨을 확인 — `updateBusInfo`류 클러스터가 다중 노선을
  올바르게 합산한다.
- 알림의 "추적 중지" 액션(단일 버튼, `stopAllTracking()` 경유)을 탭해 두 알람이
  한 번에 정리됨을 확인: `dumpsys notification`에서 id=1 알림 0건,
  `dumpsys activity services`에서 `BusAlertService`가 `startRequested=false`로
  전환(고아 포그라운드 없음), `logcat -d *:E`에 관련 에러 없음.

### 취소 액션 연타
- 알림의 "추적 중지"를 좌표 재탭(빠른 연속 2회)한 뒤 에러 없음, 알림도 정상
  0건으로 정리됨을 확인. `sentCancellationEvents`/`eventTimeouts` 기반 dedup이
  로그에 직접 잡히진 않았지만 부작용(중복 에러, 알림 잔류)은 관찰되지 않았다.

### 앱 스와이프 종료 — 체크리스트 항목 자체가 틀렸었다
- 알람 진행 중 최근 앱 화면에서 앱 카드를 위로 스와이프해 태스크를 제거한 뒤에도
  알림(`id=1`)이 그대로 남아있고, `BusAlertService`가 동일 PID(`30520`)로 계속
  foreground 상태(`startForegroundCount` 증가, `PROC_STATE_TOP` 아님에도 유지)임을
  확인했다.
- `BusAlertService.kt`/`MainActivity.kt` 전체에 `onTaskRemoved` 오버라이드가
  없음을 grep으로 확인 — 앱을 스와이프해도 추적을 멈추는 코드 경로 자체가
  없다. 이는 버그가 아니라 "앱을 닫아도 실시간 추적 알림은 계속된다"는 의도된
  동작(음악 재생 앱과 동일한 패턴)이다.
- **정정**: devlog 2026-07-25 (3차)와 refactoring-plan.md 1b-3 섹션에 적힌
  "앱 스와이프 종료(onDestroy) 경로"는 실제로 존재하지 않는 경로에 대한 잘못된
  가정이었다. `stopAllTracking`의 실제 호출 경로는 (a) UI/알림 액션 (b) 향후
  `ACTION_STOP_TRACKING` 인텐트(같은 앱 프로세스 내부에서만, 서비스가
  `exported=false`라 adb로 직접 트리거는 불가) 2가지뿐이며, "앱 종료"는
  트리거가 아니다.

### 아직 안 함
- 자동알람 시작·타임아웃·중복방지·중지: 기존 자동알람이 17:25(당일 기준 약
  1시간 이상 뒤) 예약이라 실제 트리거를 기다리는 대신 스킵했다. 다음에 실기기
  검증을 이어가려면 트리거 임박한 시각의 자동알람을 새로 등록하거나, 자동알람
  트리거 시각에 세션을 맞출 것.
- stationId 보정 재시도 경로: 재현할 특정 엣지케이스 정류장을 특정하지 못해
  스킵. 1초 후 백업 `notify()`는 육안으로 깜빡임 없음을 육안 확인했으나 로그
  기반 확증은 아니다.

## 2026-07-28 (7차): BusAlertService.kt 1b 실기기 검증 — 자동알람 시작/도착임박/중지

새 자동알람을 등록하려던 중, 기존에 등록돼 있던 623번(평일 17:25, 출근/스피커)
자동알람이 화면상 라벨과 무관하게 **실시간 ETA 기준으로 16:32에 동적으로
발동**하는 것을 실시간으로 관찰해 그대로 검증에 활용했다.

### "설정된 자동 알림이 없습니다"는 데이터 손실이 아니었다
- 발동 직후 `버스 알람` 탭이 빈 목록으로 바뀌어 처음엔 데이터 유실(리팩토링
  회귀)을 의심했다. `adb shell dumpsys notification`/`dumpsys activity
  services`로 확인한 결과, 실제로는 `id=1` 추적 알림과 `TTSService`(`id=1002`)가
  모두 정상 기동 중이었다 — 즉 알람이 "예약 대기" 상태에서 "활성 추적" 상태로
  전환되면서 설정 목록에서 빠진 것뿐이었다. `BusAlertService.kt`/
  `MainActivity.kt`에 데이터 삭제 로직은 없다.

### 자동알람 시작
- `SamsungAlarmManager`가 `com.devground.daegubus.AUTO_ALARM`을 16:32:22에
  발송 → `AlarmReceiver` 수신 → `BusAlertService` foreground 시작
  (`startForegroundCount` 4→6) 확인. `logcat -d *:E`에 관련 에러 없고
  `ForegroundServiceDidNotStartInTimeException`/ANR도 없어 5초 제한 안에
  정상 기동했다고 판단.
- 알림 `title="623번 5분"`, `text="새동네아파트앞 · 5분 [대구시산격청사건너1]"`,
  동시에 `tts_service_channel` 알림도 함께 떠 "출근(스피커)" 모드의 TTS 분기가
  정상 진입함을 확인.
- 홈 화면 배너/벨 아이콘에는 반영되지 않았다 — `handleAutoAlarmLightweight`라는
  이름이 시사하듯 자동알람은 네이티브 전용 경량 추적이라 Flutter UI 상태와
  동기화하지 않는 설계로 보인다(버그로 보지 않음, 다음에 Flutter 쪽 코드로
  교차 확인 권장).

### 도착 임박 TTS 트리거
- 몇 분 뒤 알림이 `"623번 곧 도착"`으로 갱신되고 별도의 `"자동알람 음성 안내"`
  알림(`자동알람 음성 안내 중`)이 뜨는 것을 확인 — `checkArrivalAndNotify`
  (1b-3에서 `BusAlertTrackingManager`로 이동) 기반 도착임박 트리거가 정상
  작동한다.

### 자동알람 중지
- 알림의 "추적 중지"를 탭하자 `com.devground.daegubus.action.STOP_TRACKING`
  인텐트가 `BusAlertService`에 전달됐고(logcat 확인), `id=1` 추적 알림은
  즉시 정상 취소됐다. `startRequested=false`로 전환도 확인.

### 범위 밖 관찰 — TTS 반복 안내 서비스 잔류 (이번 리팩토링과 무관)
- `id=1002` TTS 알림("자동알람 음성 안내 중")은 추적 중지 후 30초 넘게
  사라지지 않았다. `dumpsys activity services`로 보면 `TTSService`가
  `intent={act=REPEAT_TTS_ALERT ...}`로 여전히 foreground 상태였다 — 도착임박
  음성 안내를 반복 재생하는 별도 서비스/타이머가 `BusAlertService`의 추적 중지
  신호를 받지 않는 것으로 보인다.
- `TTSService.kt`는 작업 1/1b 어느 단계에서도 옮기거나 수정하지 않은 파일이라,
  이번 리팩토링이 만든 회귀는 아닐 가능성이 높다(사전 존재 이슈 추정). 확인을
  위해 `adb shell am force-stop com.devground.daegubus`로 기기 상태를
  정리했다.
- **후속 조사 필요**: `TTSService`의 `REPEAT_TTS_ALERT` 스케줄이
  `stopSpecificTracking`/`stopAllTracking`과 별도로 취소돼야 하는지 코드
  검토 필요. `docs/topics/tts-audio.md`와 `TTSService.kt`를 다음 세션에서
  확인할 것.

### 남은 미검증 항목
- 자동알람 타임아웃(무응답 시 자동 정리), 중복 트리거 방지(`pendingAutoAlarms`),
  stationId 보정 재시도는 여전히 미확인.

## 2026-07-28 (8차): TTSService REPEAT_TTS_ALERT 잔류 버그 근본 원인 확인 및 수정

### 원인
- `ACTION_STOP_TRACKING`(알림 "추적 중지") → `BusAlertTrackingManager.stopAllTracking()`
  → 생성자 콜백 `stopTtsTrackingFn(true)` → `BusAlertService.stopTtsTracking()`으로
  이어지는데, 이 함수가 `isTtsTrackingActive` 플래그만 끄고 로그만 남기는 미완성
  스텁이었다(`// If there are any TTS-related jobs/handlers, stop them here
  (expand as needed)` 주석이 TODO 흔적). `TTSService`에 `STOP_TTS_TRACKING` 인텐트를
  보내는 코드가 없어 서비스가 foreground로 계속 남았다.
- 개별 알람 중지 경로(`stopSpecificTracking`)는 `ttsController.stopTtsServiceTracking()`을
  직접 호출해 정상 동작했다 — 전체 중지 경로만 깨져 있었다.
- `TTSService.kt`의 `STOP_TTS_TRACKING` 핸들러 자체는 정상(`ttsHandler.removeCallbacks` →
  `stopTracking()` → `stopSelf()`)이라 인텐트만 도착하면 문제없이 정지된다.
- 리팩토링(작업 1/1b)이 만든 회귀가 아니라 리팩토링 이전부터 있던 미완성 스텁으로
  확인됨.

### 수정
- `BusAlertService.kt`의 `stopTtsTracking()`에서 `ttsController.stopTtsServiceTracking()`을
  호출하도록 채웠다(개별 중지 경로와 동일한 기존 구현 재사용). 1줄 추가, 로직 변경
  없음.

### 검증
- `./gradlew.bat :app:compileDebugKotlin --console=plain -q` 통과(경고 없음).
- **실기기 재검증 필요**: 2026-07-28 (7차)와 동일한 시나리오(자동알람 도착임박 TTS →
  알림의 "추적 중지" 탭)로 `id=1002` 알림이 즉시 사라지는지 확인해야 한다.

## 2026-07-28 (9차): TTSService 수정 실기기 재현 시도 — adb 직접 주입 불가 확인

- 수정을 포함한 `1.0.4+66` 로컬 릴리스 APK를 `.\build_release.ps1 -Apk`로 다시
  빌드하고, Galaxy Note10+(`R3CM70K2YZD`)에 `adb install -r`로 기존 서명과
  동일하게 덮어썼다(성공, 데이터 손실 없음).
- `adb shell am start-foreground-service`/`am startservice`로 `TTSService`·
  `BusAlertService`에 직접 `REPEAT_TTS_ALERT`/`ACTION_STOP_TRACKING` 인텐트를
  주입해 시나리오를 스크립트로 재현하려 했으나, 두 서비스 모두
  `android:exported="false"`이고 이 기기에서는 셸 권한으로도
  `Requires permission not exported from uid 11073` 오류로 차단됨을 확인했다.
- 앱 내부 흐름으로 우회하는 것도 즉시는 불가: 수동 알람의 TTS는 이어폰
  전용 모드에서 이어폰 미연결 시 애초에 `TTSService`를 호출하지 않고,
  스피커 강제 발화(forceSpeaker)는 출근 자동알람에만 연결된 경로다.
  2026-07-28 (7차)도 스크립트 트리거가 아니라 우연히 발동한 실제 출근
  자동알람을 활용한 것이었음을 재확인했다.
- 사용자에게 재현 방법(이어폰 연결 후 수동 알람 / 코드 검증으로 충분)을
  물어 **코드 레벨 검증 + 컴파일 통과로 이번 세션을 마무리**하기로
  결정했다. 실기기 재검증은 다음 자연 발생하는 자동알람 또는 이어폰
  연결 수동 알람 시점으로 보류(`docs/topics/follow-up-status.md` 참조).
- 기기는 수정이 포함된 빌드로 이미 갱신돼 있어, 다음에 자연 발생하는
  시나리오를 그대로 관찰하면 된다.

## 2026-07-28 (10차): TTSService 수정 실기기 검증 완료 (실제 이어폰 알람으로 자연 재현)

- 사용자가 17:35 도착 예정 버스에 이어폰 출력 모드로 알람을 저장했다(이어폰
  미연결 상태). Note10+(`R3CM70K2YZD`, 수정 포함 `1.0.4+66` 빌드)에서 logcat을
  관찰한 결과, 저장된 자동알람이 약 60~62초 주기로 재시작을 시도하는 패턴을
  포착했다: 5초 간격 `"자동알람 이미 추적 중 (Nms 전 시작) - 중복 무시"` 경고가
  ~60초까지 누적된 뒤 `ACTION_STOP_TRACKING`(BusAlertService)이 발생하고 다시
  0ms부터 경고가 반복됐다. 17:31:22 / 17:32:24 / 17:33:25 / 17:34:25, 4회
  연속으로 동일 패턴이 재현됐다(로그 버퍼 회전으로 그 이후 구간은 유실).
- **수정 검증**: `ACTION_STOP_TRACKING` 직후 매번 `TTSService.onCreate()`가
  새로 호출되는 것을 확인했다(`getAudioOutputMode`/`[중요] AppSettings 확인`
  로그가 `onCreate()`에서만 나옴). `onCreate()`가 다시 호출되려면 안드로이드가
  이전 서비스 인스턴스를 완전히 종료했어야 하므로, 이는 각 사이클마다
  `TTSService`가 `STOP_TTS_TRACKING`을 받아 정상 `stopSelf()`했다는 뜻이다.
  수정 전이었다면 최초 인스턴스가 죽지 않아 이후 사이클에서 `onCreate()`가
  재호출되지 않았을 것이다 — 4회 전부 동일하게 재현돼, 계획했던 단발성
  "추적 중지 탭" 시나리오보다 더 많은 반복 검증이 이뤄졌다.
- 로그 관찰 종료(17:35:05) 17분 뒤인 17:52에 `dumpsys activity services`/
  `dumpsys notification`으로 현재 상태를 재확인: `TTSService`는 실행 중이
  아니고 `id=1002` 알림도 없다. `BusAlertService`(id=1, 추적 진행 중)만
  정상적으로 foreground 유지 중 — 잔류 버그 재발 없음.
- **결론: 실기기에서 수정이 유효함을 확인했다.** `docs/topics/follow-up-status.md`의
  해당 항목을 제거했다.

### 범위 밖 새 관찰 — 자동알람 반복 재시작 루프의 원인 미확인
- 위 검증 과정에서 발견한 60~62초 주기 재시작 루프 자체는 이번 수정과
  무관한 별개 현상이다. `BusAlertService.kt`/`BusAlertTrackingManager.kt`
  안에서는 이 주기로 `ACTION_STOP_TRACKING`을 스스로 예약하는 코드를 찾지
  못했다 — Flutter 쪽 타이머/폴링이 원인일 가능성이 있으나 확인 못 함.
  "자동알람 타임아웃/중복 트리거 방지 미검증" 항목과 연결됐을 수 있어
  `follow-up-status.md`에 별도 항목으로 추가했다.

### adb 명령
```
adb -s R3CM70K2YZD shell dumpsys activity services com.devground.daegubus
adb -s R3CM70K2YZD shell dumpsys notification --noredact
adb -s R3CM70K2YZD logcat -d | grep -E "BusAlertService|TTSService"
```

## 2026-07-28 (11차): 현재 상황 정리

### 완료된 것
- **지도 CTA 정리 + edge-to-edge 대응**: 2026-07-24 커밋 완료, 2026-07-25
  sideload 실기기 검증 완료(도착정보 카드·홈 전환·edge-to-edge 렌더링 정상).
- **BusAlertService.kt 리팩토링**: 작업 1(4단계) + 1b-1~1b-3 완료.
  2,535줄 → 1,101줄(목표 ~1,200줄 이미 달성). 1b-4(onStartCommand 축소)는
  고위험·불필요 판단으로 보류 확정(2026-07-28, `refactoring-plan.md` 참조).
  개별 시나리오(수동 알람 시작/중지, 전체 중지·취소 연타, 자동알람 시작·
  도착임박 TTS·중지)는 실기기로 검증됨.
- **TTSService REPEAT_TTS_ALERT 잔류 버그**: `BusAlertService.stopTtsTracking()`이
  `TTSService`에 정지 신호를 안 보내던 미완성 스텁이었음을 코드로 확인하고
  수정, 실기기에서 자연 재현된 4회 사이클 전부로 정상 종료를 확인해 완료
  처리(2026-07-28 (8~10차)).

### 진행 중 / 배포 대기
- **`1.0.4+66`**: 지도 CTA 단일 카드화 + TTSService 수정을 모두 포함한 로컬
  릴리스 APK가 Note10+(`R3CM70K2YZD`)에 sideload로 반영돼 있다. **Play
  Console 업로드·배포는 아직 안 함** — 이게 남은 것 중 유일하게 "우선순위
  높음"인 항목이다.

### 미해결 (`docs/topics/follow-up-status.md` 참조)
- **자동알람 반복 재시작 루프**(신규, 원인 미확인): ~60~62초 주기로
  `ACTION_STOP_TRACKING`이 자체 발생해 자동알람이 재시작되는 패턴을
  TTSService 검증 중 우연히 발견. 트리거 주체(Flutter 타이머 추정) 미특정.
- **자동알람 타임아웃/중복 트리거 방지(`pendingAutoAlarms`)/stationId 보정**:
  1b-3 실기기 검증에서 여전히 미확인 — 위 반복 재시작 루프와 연관 가능성.
- **Android SDK 도구 버전 불일치 경고**: 우선순위 낮음, 재발 여부만 다음
  빌드에서 확인하면 됨.

### 작업 트리 상태
- `git status` 깨끗함(커밋 필요한 변경 없음). `scripts/` 디렉터리만 미추적
  상태로 남아있는데, 이번 작업 범위(지도 CTA/edge-to-edge/TTSService 수정)
  밖의 Orca 자동화 설정이라 의도적으로 건드리지 않았다.
- 다음 순번 후보: (a) Play Console에 `1.0.4+66` 업로드·배포, (b) 자동알람
  반복 재시작 루프 원인 조사, (c) `refactoring-plan.md`의 작업 2(UI 위젯
  테스트 보강, 작업 3~5의 선행 조건).

## 2026-07-28 (12차): 자동알람 반복 재시작 루프 수정·잔여 경로 코드 검증

### 반복 재시작 루프 근본 원인
- Flutter의 1분 타이머가 원인이라는 초기 추정은 틀렸다.
  `NotificationService.startAutoAlarmUpdates()`는 프로덕션 호출부가 없었다.
- `AlarmReceiver`는 사전 추적(본 시각 5분 전) 발화 직후 다음 반복 회차를
  현재 시각 기준으로 계산했다. 본 시각이 아직 미래라 오늘 회차를 다시 선택했고,
  `trackingStartTime()`이 이미 지난 사전 추적 시각을 `now+3초`로 바꾸면서 같은
  PendingIntent가 3~5초 간격으로 계속 재발화했다.
- `BusAlertService`는 같은 노선 요청을 최초 60초 동안만 중복으로 보고, 이후에는
  기존 추적을 종료하고 새 알람으로 재시작했다. 두 로직이 결합되어 실기기에서
  관찰한 60~62초 종료·재시작 주기를 설명한다. 이 분기는
  `stopAutoAlarmLightweight()`를 직접 호출한 뒤 같은 요청을 다시 처리한다.

### 수정
- `AutoAlarmScheduleCalculator.findNextTargetTimeAfterOccurrence()`를 추가하고,
  반복 회차 체인은 `max(now, 방금 발화한 targetAlarmTime)` 이후부터 검색해
  오늘의 동일 회차를 다시 선택하지 않게 했다.
- 활성 상태인 같은 노선 자동알람은 경과 시간과 무관하게 중복으로 거부한다.
  `pendingAutoAlarms` 또는 `activeTrackings`에 있는 노선도 coroutine 진입 전에
  계속 차단한다.
- 타임아웃 판정을 `AutoAlarmRuntimePolicy.hasTimedOut()`으로 명시해 설정값
  경계(`elapsed >= timeout`)를 단위 테스트로 고정했다.
- stationId 유효 조건을 `StationIdPolicy`(`^7\d{9}$`)로 통일했다. 자동알람
  진입 값이 잘못됐으면 기존 `resolveStationIdIfNeeded()` 경로로 보정한 뒤
  유효한 결과일 때만 추적을 시작하며, 알림 갱신 재시도도 같은 조건을 사용한다.
  보정 API가 반환한 비정상 non-empty 값은 더 이상 성공으로 인정하지 않는다.

### 검증
- TDD RED: 새 정책 구현 전 `:app:compileDebugUnitTestKotlin`이
  `findNextTargetTimeAfterOccurrence`/`AutoAlarmRuntimePolicy`/
  `StationIdPolicy` 미정의로 예상대로 실패했다.
- GREEN: `:app:testDebugUnitTest --tests "com.devground.daegubus.utils.*"` 통과.
  같은 날 사전 추적 뒤 다음 요일 선택, pending/active 중복 차단, 타임아웃
  직전·경계, stationId 형식을 검증한다.
- `flutter analyze` 통과(`No issues found`), `flutter build apk --debug` 통과.
- 실기기 재검증은 아직 하지 않았다. 수정 빌드에서 임박 자동알람을 등록해
  중복 발화 부재와 실제 타임아웃 정리를 확인하는 항목은
  `docs/topics/follow-up-status.md`에 남겼다.

## 2026-07-29 (1차): 수동 승차알람 무제한 추적에 2시간 안전 상한 추가

### 기존 동작과 판단
- 수동 승차알람의 `BusAlertTrackingManager.startTrackingInternal()` 루프에는
  시작 시각이나 정상 종료 시간이 없었다. “곧 도착” 뒤에도 다음 버스를 계속
  선택하므로 사용자가 중지하지 않으면 네트워크 조회와 foreground 알림이
  무기한 유지될 수 있었다.
- 도착 즉시 종료하면 사용자가 첫 버스를 놓쳤을 때 다음 버스를 볼 수 없으므로,
  기존 동작은 유지하되 방치 방지를 위한 보수적인 2시간 최종 상한을 적용했다.
  자동알람은 기존 설정형 타임아웃(기본 30분, 5~120분)을 그대로 사용한다.

### 구현
- `ManualTrackingRuntimePolicy.MAX_DURATION_MS`를 2시간으로 두고, 수동 추적만
  경계 시점에 만료하도록 분리했다.
- `TrackingInfo`에 단조 시계 기반 시작 시각을 기록한다. 사용자가 기기 시각을
  바꿔도 타임아웃이 앞당겨지거나 무기한 연장되지 않는다.
- 30초 추적 루프의 API 조회 전에 만료를 확인한다. 만료 시 별도 축약 정리를
  만들지 않고 기존 `stopSpecificTracking(..., shouldRemoveFromList=true)`를
  호출해 모니터링 작업, Flutter 취소 이벤트, TTS, 통합 알림, 마지막
  foreground 서비스까지 기존 사용자 중지와 같은 경로로 정리한다.

### 검증
- TDD RED: 정책 구현 전 `:app:compileDebugUnitTestKotlin`이
  `ManualTrackingRuntimePolicy` 미정의로 예상대로 실패했다.
- GREEN: `ManualTrackingRuntimePolicyTest` 통과. 2시간 직전에는 유지,
  정확한 경계에서 종료, 자동알람은 이 정책에서 제외됨을 검증했다.
- `:app:testDebugUnitTest --tests "com.devground.daegubus.utils.*"` 및
  `:app:compileDebugKotlin` 통과, `flutter analyze` 통과(`No issues found`),
  `flutter build apk --debug` 통과.
- 디버그 APK 빌드에서 SDK XML 3/4 도구 버전 불일치 경고가 재현됐다.
  빌드는 성공했으며 이번 변경과 무관한 기존 후속 항목이다.
- 실제 2시간 실기기 경과 검증은 아직 하지 않아
  `docs/topics/follow-up-status.md`에 남겼다.

## 2026-07-29 (2차): 수동 승차알람 안전 상한 실기기 가속 검증·최종 APK 재설치

- Galaxy Note10+(`R3CM70K2YZD`)에 `1.0.4+66` 릴리스 APK를 데이터 보존
  업데이트 방식으로 설치했다. 기존 최초 설치 시각과 즐겨찾기 데이터가 유지됐다.
- 최종 설정과 동일한 종료 경로를 짧게 확인하기 위해
  `ManualTrackingRuntimePolicy.MAX_DURATION_MS`만 60초로 바꾼 테스트용 릴리스
  빌드를 설치했다. 623 수동 승차알람은 12:11:03에 foreground 추적을 시작했고,
  60초를 넘긴 첫 30초 추적 주기인 12:12:09에 자동 종료됐다. 통합 알림이
  제거되고 `BusAlertService`가 `startRequested=false`로 정리됐으며 크래시는 없었다.
- 테스트용 60초 값은 즉시 2시간(`2 * 60 * 60 * 1000L`)으로 복원했다. 복원된
  소스로 릴리스 APK를 다시 빌드해 같은 기기에 최종 설치했으며,
  `versionName=1.0.4`, `versionCode=66`, `lastUpdateTime=2026-07-29 12:19:03`을
  확인했다.
- 최종 설치본에서도 623 수동 추적 시작, 실제 도착정보 알림 갱신, 알림의
  `추적 중지` 동작을 재확인했다. 중지 후 통합 알림이 사라지고 서비스가
  `startRequested=false`가 됐으며 AndroidRuntime 크래시는 없었다.
- 이 가속 검증으로 `follow-up-status.md`의 수동 승차알람 2시간 실기기 확인
  항목을 완료 처리해 제거했다. Play Console 배포와 자동알람 수정 실기기
  재검증은 별도 후속 항목으로 유지한다.
- 최종 복원 소스에서 `flutter analyze`가 `No issues found`로 통과했고,
  `ManualTrackingRuntimePolicyTest`와 `:app:compileDebugKotlin`도 통과했다.
  Kotlin 검증에서는 기존 SDK XML 3/4 도구 버전 불일치 경고만 재현됐다.

## 2026-08-03: Codex CLI·Claude Code 작업 종합 점검 및 품질 게이트 정비

### 점검에서 확인한 문제

- 기존 Flutter 분석·테스트·디버그 빌드는 통과했지만 Android `lintDebug`는 API
  레벨, 동적 리시버, 암시적 브로드캐스트, 잘못된 중요도 상수, RemoteViews tint로
  20개 오류가 발생했다.
- `BusAlertService.initialize()`가 `onCreate()`에서 만든 객체 그래프를 다시 생성했고,
  `NotificationHandler` 생성자는 해제할 수 없는 동적 리시버를 매번 등록했다.
- API 24~28에서 없는 `Handler.hasCallbacks`를 사용했고, 정류장 추적은 cached
  프로세스 복귀 때 밀린 실행이 몰릴 수 있는 `Timer.scheduleAtFixedRate` 기반이었다.
- 앱 lockfile·Gradle wrapper가 ignore되어 새 체크아웃 재현성이 없었고,
  `.claude/worktrees/funny-fermat`는 `.gitmodules` 없는 gitlink였다. CI도 없었다.
- `USE_EXACT_ALARM`, 직접 배터리 최적화 예외 요청, overlay 권한은 Play 정책 검토가
  필요한 구성인데 제품 핵심 기능에 비해 선언 범위가 넓었다.

### 수정

- Android 품질 회귀 테스트를 추가해 TTS API, 리시버 수명주기, 서비스 초기화,
  내부 브로드캐스트 범위, 알림 small icon, 제한 권한, DB 권한, 반복 작업 정책을
  소스 수준에서 고정했다. 각 결함은 수정 전 RED를 확인했다.
- `BusAlertService` 객체 그래프는 `onCreate()`에서 한 번만 만들고 `initialize()`는
  설정·채널 갱신만 한다. 죽은 `ServiceManager`와 MainActivity의 미할당
  `alarmCancelReceiver`, `NotificationHandler`의 미해제 내부 리시버를 삭제했다.
- 내부 브로드캐스트에 앱 패키지를 지정하고 MainActivity 동적 리시버는
  `ContextCompat.RECEIVER_NOT_EXPORTED`로 등록한다. 알림 채널 중요도는 지원되는
  `IMPORTANCE_HIGH`, 상태 표시줄 아이콘은 단색 `notification_icon`으로 통일했다.
- TTS 반복 예약은 `removeCallbacks` 후 `postDelayed`, 정류장 반복 갱신은 취소 가능한
  coroutine `Job`과 `delay`로 바꿨다. DB 파일을 전 앱 쓰기 가능하게 만드는 권한
  변경도 제거했다.
- 정확 알람은 사용자 승인형 `SCHEDULE_EXACT_ALARM`만 남기고 미승인 시 기존 부정확
  알람 폴백을 사용한다. 배터리 최적화는 제한 권한 직접 요청 대신 시스템 설정
  목록을 열며 `SYSTEM_ALERT_WINDOW`도 제거했다.
- 호환 범위 lockfile 업데이트 54개와 직접 의존성 메이저 업데이트를 적용했다.
  `flutter_dotenv` 6의 `testLoad` 제거는 `loadFromString`으로 이전했다.
  `permission_handler` 13은 SDK 37/AGP 9.0.1/Kotlin 2.3.20 요구로 실제 Gradle 실패를
  확인해, 현행 SDK 36/AGP 8.9.1과 호환되는 12.0.3으로 제한했다.
- `pubspec.lock`과 Gradle wrapper를 추적 대상으로 바꾸고 로컬 Claude 설정·worktree
  gitlink는 파일을 보존한 채 Git 추적만 해제했다. Flutter 3.35.6/Java 17 기준의
  `.github/workflows/ci.yml`을 추가했다.

### 검증

- `flutter analyze`: `No issues found`
- `flutter test`: 66건 전체 통과
- `:app:testDebugUnitTest :app:lintDebug --no-daemon`: 성공. lint 20 errors/42
  warnings에서 0 errors/34 warnings로 개선
- `flutter build apk --debug`: 성공,
  `build/app/outputs/flutter-apk/app-debug.apk` 생성
- 기존 Android SDK XML 3/4 도구 불일치와 외부 플러그인의 deprecated/Java 8 경고는
  재현됐으나 빌드는 성공했다. SDK 도구 경고는 `follow-up-status.md`에 유지한다.

## 2026-08-03 (2차): Claude 로컬 잔여물 정리·Live Update 빌더 회귀 수정

### Claude 로컬 상태 정리

- Git에서 이미 추적 해제한 `.claude/settings.local.json`과 끊어진
  `.claude/worktrees/funny-fermat` 실파일을 휴지통으로 이동했다. worktree는 Git에
  등록돼 있지 않았고 `.git.disabled`가 가리킨 옛 Git 메타데이터도 존재하지 않았다.
- 미완성 작업 커밋 `3658d6a`는 로컬 `claude/funny-fermat`와 원격
  `origin/claude/funny-fermat` 브랜치에 모두 남겼다. 삭제한 worktree의 추적 파일은
  해당 커밋과 내용이 같았고 확인된 차이는 줄바꿈뿐이었다.

### Live Update 회귀의 근본 원인과 수정

- 프로젝트 규칙과 현행 문서는 2026-02-16부터 `NotificationCompat.Builder` 직접
  호출을 요구하지만, 2026-03-20 상태칩 복원 커밋 `2598c0d`가 수동 추적 경로에
  네이티브 `Notification.Builder`/`Notification.ProgressStyle`, Reflection,
  `setExtras()`, `FLAG_PROMOTED_ONGOING` 수동 조작을 다시 도입했다. 이후 자동알람
  알림 분리 때 같은 패턴이 `BusAlertAutoAlarmNotifier`로 이동했다.
- 수동 추적과 자동알람을 모두 `NotificationCompat.Builder`,
  `NotificationCompat.ProgressStyle`, `IconCompat` 직접 호출로 통일했다.
  `setRequestPromotedOngoing(true)`와 `setShortCriticalText()`도 호환 빌더에서 직접
  설정하고, Samsung 보조 extras는 `addExtras()`로만 병합한다.
- 빌드 후 flags 수동 변경과 자동알람의 `setColorized(true)`를 제거했다. 진행 구간,
  트래커 아이콘, 상태칩 텍스트, 알림 액션과 API 35 이하 RemoteViews 폴백은 유지했다.

### TDD·검증

- RED: `android_quality_regression_test.dart`에 네이티브 빌더·ProgressStyle,
  `setExtras()`, promoted 플래그 수동 변경, colorized 재도입을 거부하고 AndroidX
  직접 호출을 요구하는 테스트를 추가했다. 수정 전에는
  `Notification.Builder(`, 이어서 `setColorized(true)` 때문에 예상대로 실패했다.
- GREEN: 해당 회귀 테스트 13건 전체 통과.
- `:app:compileDebugKotlin --no-daemon`: 성공. 기존 SDK XML 3/4와 deprecated API
  경고는 재현됐지만 이번 변경의 컴파일 오류는 없다.
- `flutter analyze`: `No issues found`, `flutter test`: 67건 전체 통과.
- `:app:testDebugUnitTest :app:lintDebug --no-daemon`: 성공, lint 0 errors/34 warnings.
- `flutter build apk --debug`: 성공,
  `build/app/outputs/flutter-apk/app-debug.apk` 생성.
- API 36 / One UI 8 실기기에서 수동 추적·자동알람 상태칩과 Now Bar를 다시 확인하는
  항목은 `docs/topics/follow-up-status.md`에 남겼다.

## 2026-08-04: Galaxy Note10+ API 31 릴리스 스모크·알림 액션 검증

### 설치·기동

- Galaxy Note10+(`SM-N976N`, `R3CM70K2YZD`), Android 12(API 31), One UI 4.1에서
  `build_release.ps1 -Apk`로 현행 작업 트리의 `1.0.4+66` 릴리스 APK를 빌드했다.
  빌드는 성공했고 기존 SDK XML 3/4 도구 불일치와 외부 Java 8/deprecated 경고만
  재현됐다.
- `adb install -r`로 데이터 보존 업데이트했다. 앱 서명 SHA-256 앞 8자리
  `c41b5ee7`, 최초 설치 시각 `2026-07-13 13:34:04`, 데이터 디렉터리 inode
  `598810`이 설치 전후 동일했고 마지막 업데이트 시각만 `2026-08-04 13:37:46`으로
  바뀌었다.
- `MainActivity` 콜드 스타트는 `am start -W` 기준 1,534ms였고 저장된 즐겨찾기,
  17:35 자동알람, 사용자 설정이 유지됐다.

### UI·알림 검증

- 홈 실시간 도착 정보, 623 노선 검색, 지도, 노선도, 알람, 설정 화면을 순회했다.
  잘림이나 빈 화면 없이 데이터가 표시됐고 정확 알람 권한은 `허용됨`이었다.
- 홈에서 623번 수동 추적을 시작하자 `BusAlertService`가 foreground로 전환되고
  `bus_tracking_ongoing` 채널 알림이 표시됐다. 알림 제목과 본문은 실제 도착 정보에
  맞춰 갱신됐으며 category는 `progress`, 공개 범위는 `PUBLIC`, 액션은
  `추적 중지` 1개였다. API 31에서도 `android.requestPromotedOngoing=true`와
  짧은 상태 텍스트 extras가 유지됐다.
- 알림창에서 알림을 펼쳐 `추적 중지`를 실행했다. 서비스는
  `startRequested=false`로 바뀌고 추적 알림은 제거됐다. 기존 자동알람 체크 상태는
  유지됐고 AlarmManager에는 당일 17:30 `RTC_WAKEUP`이
  `exactAllowReason=permission`으로 남아 있었다.

### 안정성·남은 범위

- 설치 직전 logcat을 비운 뒤 전체 여정을 실행했으며 `FATAL EXCEPTION`, 앱 ANR,
  `AndroidRuntime`, Flutter 미처리 예외는 0건이었다. 앱 프로세스와 화면도 종료 시까지
  정상 유지됐다.
- Samsung API 31 그래픽 계층의 `FrameEvents: updateAcquireFence` 반복 로그,
  Google Play services 플래그 경고, 광고 WebView SSL 실패가 있었으나 화면·데이터·
  알림 동작 실패는 재현되지 않았다. `TTSService`가 정상 출력 모드 조회를 `E` 레벨로
  기록하는 기존 로그 노이즈도 확인했다.
- 이 장치는 API 31이므로 Android 16 상태칩·진행 아이콘·One UI 8 Now Bar와
  자동알람 예약 시각의 실제 기동/중복 발화/타임아웃은 검증하지 않았다. 두 범위는
  `docs/topics/follow-up-status.md`에 유지한다.

## 2026-08-04 (2차): BusApiChannelHandler 책임별 분리

### 대상 선정·구조

- Kotlin 파일을 계측한 결과 1,000줄 초과 파일은 `BusApiChannelHandler` 1,276줄,
  `BusAlertTrackingManager` 1,219줄, `BusAlertService` 1,053줄이었다. 이번 세션은
  36개 method channel 처리와 네 책임이 한 파일에 섞인 `BusApiChannelHandler`만
  선택했다.
- 채널 진입점은 36개 메서드 이름을 보존하는 66줄 라우터로 축소했다. 실제 구현은
  `BusApiTrackingOperations`(470줄), `BusApiQueryOperations`(338줄),
  `BusApiAlarmOperations`(320줄), `BusApiTtsOperations`(131줄)로 분리했다.
- 기능 변경 없이 함수 블록을 그대로 이동하고 접근 지정자만 `private`에서
  내부 클래스의 `fun`으로 넓혔다. 기존/신규 함수 목록은 각각 36개로 일치했고
  네 블록의 줄 단위 내용도 모두 동일했다. `BusApiChannel` 로그 TAG, 알림의
  `NotificationCompat.Builder`, TTS 오류 응답 시맨틱을 유지했다.

### TDD·검증

- RED: 네 operation 파일, 36개 라우팅 집합, 라우터·operation 크기 상한을 요구하는
  회귀 테스트를 먼저 추가했고 기존 구조에서는 파일 부재로 실패했다.
- GREEN: 분리 뒤 대상 테스트와 Flutter 전체 68건이 통과했다.
- `flutter analyze`: `No issues found`.
- `:app:compileDebugKotlin`: 성공. 이어서
  `:app:testDebugUnitTest :app:lintDebug --no-daemon`도 성공했다.
- `flutter build apk --debug`: 성공,
  `build/app/outputs/flutter-apk/app-debug.apk` 생성.
- 기존 SDK XML 3/4 불일치와 deprecated API 경고는 재현됐지만 이번 분리에서 새
  컴파일·lint 오류는 발생하지 않았다.
- 남은 1,000줄 초과 파일 중 `BusAlertService` 1,053줄은 기존 목표(1,200줄 이하)를
  이미 달성했고 lifecycle/foreground 시작 타이밍이 중심이라 추가 분리하지 않았다.
  `BusAlertTrackingManager` 1,219줄은 856행 이후 도착 판정 클러스터를 별도
  `BusAlertArrivalMonitor`로 옮기는 작업을 다음 Kotlin 리팩터링 항목으로 등록했다.

## 2026-08-04 (3차): BusAlertTrackingManager 도착 판정 분리

### 구조·동작 보존

- `BusAlertTrackingManager.kt`의 버스 정보 갱신·도착 판정 클러스터 5개
  (`updateBusInfo`, `updateBusInfoFromFlutter`, `checkNextBusAndNotify`,
  `checkArrivalAndNotify`, `updateTrackingInfoFromFlutter`)를 신규
  `BusAlertArrivalMonitor.kt`로 이동했다.
- manager에는 기존 public 시그니처를 그대로 유지하는 위임 메서드를 남겨
  `BusAlertService`와 method channel 호출부를 변경하지 않았다. 중지 시 호출만
  기존 `stopTrackingForRoute(routeId, cancelNotification = true)`에서 동일 의미의
  콜백 `stopTrackingForRoute(routeId, true)`로 치환했다.
- `BusAlertTrackingManager.kt`는 1,219줄에서 922줄, 신규 monitor는 408줄이다.
  원본과 신규 함수 목록은 각각 5개로 일치했고, 위 콜백 치환을 역변환한 줄 단위
  기계적 대조 결과도 동일했다. 삭제한 함수나 동작은 없다.

### TDD·정적 검증

- RED: monitor 파일, manager의 5개 위임, 양쪽 크기 상한을 요구하는 소스 회귀
  테스트를 먼저 추가했고 기존 구조에서는 파일 부재로 실패했다.
- GREEN: 대상 테스트와 Flutter 전체 69건이 통과했고 `flutter analyze`도
  `No issues found`로 끝났다.
- `:app:compileDebugKotlin`과
  `:app:testDebugUnitTest :app:lintDebug --no-daemon`이 성공했다.
- `build_release.ps1 -Apk`로 `1.0.4+66` 릴리스 APK(57.1MB)를 생성했다. SHA-256은
  `9D6218BB95A84BC5CCB2260D56913DCB4975BF68966BE97B6BF1E877600C72AB`이다.
  `flutter build apk --debug`도 성공했다. 기존 Android SDK XML 3/4 경고 외 새
  컴파일·lint 오류는 없었다.

### Galaxy Note10+ 실기기 회귀

- Galaxy Note10+(`SM-N976N`, `R3CM70K2YZD`), Android 12(API 31)에
  `adb install -r`로 데이터 보존 설치했다. 최초 설치 시각
  `2026-07-13 13:34:04`와 저장된 즐겨찾기는 유지됐다.
- 홈에서 623번 수동 추적을 시작하자 `BusAlertService`가 foreground로 전환되고
  도착 정보가 `곧 도착 [현재: 북구선거관리위원회건너]`로 갱신됐다. 이는 이동한
  버스 정보 갱신·도착 판정 경로가 실제 API 응답으로 실행됐음을 확인한 것이다.
- TTS 트리거 경로는 현재 이어폰 전용 설정과 이어폰 미연결 상태를 읽어 의도대로
  `TTSService` 호출을 건너뛰었다. 사용자 오디오 설정은 변경하지 않았다.
- 알림을 펼쳐 `추적 중지` 액션을 실행한 뒤 서비스는 `startRequested=false`가
  됐고 추적 알림 활성 개수는 0개였다. `FATAL EXCEPTION`, 앱 ANR,
  `AndroidRuntime` fatal, `E/flutter`, Flutter 미처리 예외는 모두 0건이었다.
- API 31 장치이므로 Android 16 상태칩·One UI 8 Now Bar 재검증은 이번 범위가
  아니며 기존 [follow-up-status.md](topics/follow-up-status.md) 항목을 유지한다.

## 2026-08-10: R8 full mode·최적화 리소스 축소·AGP 9 업그레이드

Play Console이 지적한 3개 항목(R8 호환성 모드 사용, 최적화된 리소스 축소 미사용,
AGP 9.0 미만)을 모두 해결했다.

### R8 full mode

- `android.enableR8.fullMode=false`는 2025-03 커밋 `581ee10`("난독화(R8) 설정
  비활성화로 릴리즈 빌드 오류 해결")에서 들어온 값이다. 같은 커밋이
  proguard-rules.pro를 182줄 줄이며 규칙을 걷어냈고, 이후 규칙이 consumer rules
  기준으로 다시 정리돼 원래 실패 원인은 남아 있지 않다고 판단해 `true`로 되돌렸다.
- AGP 8.9.1 기준 최적화 리소스 축소 플래그 이름은 `android.r8.optimizedShrinking`,
  AGP 9부터는 `android.r8.optimizedResourceShrinking`이다. AGP jar의
  `BooleanOption.class`를 직접 열어 확인했다.

### Retrofit full mode 대응 (런타임 리스크)

- `configuration.txt`를 보면 Retrofit 2.9.0의 consumer rules에는 full mode 전용
  keep 규칙 3개(`retrofit2.Call`, `retrofit2.Response`,
  `kotlin.coroutines.Continuation`)가 없다. 이 3개는 Retrofit 2.10.0에서 추가됐다.
- `BusInfoApi`는 전부 `suspend fun`이라 마지막 파라미터가
  `Continuation<? super BusArrivalResponse>`다. full mode에서 제네릭 시그니처가
  지워지면 **빌드는 성공하고 런타임에만** 도착정보 파싱이 깨진다.
- 규칙을 proguard-rules.pro에 직접 추가한 뒤, `apkanalyzer dex code --class x2.b0`
  으로 난독화된 인터페이스의 `dalvik/annotation/Signature`에
  `Lr6/c<-Lx2/a0;>` (= `Continuation<? super BusArrivalResponse>`)가 남아 있음을
  DEX 레벨에서 확인했다. Retrofit 2.11+로 올리면 이 블록은 삭제 가능하다.

### AGP 9 업그레이드와 Kotlin 플러그인 교착

- Flutter 3.35.6의 `gradle_utils.dart` 기준 지원 상한은 AGP 9.0 / Gradle 9.1.0이고
  AGP 9.0은 Gradle 9.0 이상을 요구한다. 즉 가능한 조합은 AGP 9.0.x + Gradle 9.1.0
  하나뿐이라 그대로 맞췄다.
- AGP 9는 `newDsl`과 `builtInKotlin`을 기본 활성화한다. 그런데
  `FlutterPluginUtils.getAndroidExtension()`이 `findByType(BaseExtension)!!`를
  쓰고 `FlutterPlugin`이 `applicationVariants`/`libraryVariants`를 쓴다.
  newDsl 상태에서는 즉시 깨지므로 `android.newDsl=false`가 필요하다.
- built-in Kotlin은 교착 상태였다. device_info_plus / flutter_tts /
  package_info_plus / wakelock_plus / shared_preferences_android /
  webview_flutter_android 6종은 `kotlin-android`를 무조건 적용해 built-in Kotlin과
  충돌한다. 반대로 android_alarm_manager_plus 5.1.1은
  `if (agpMajor < 9) apply(kotlin-android)` 후 `KotlinAndroidProjectExtension`을
  바로 참조해 AGP 9에서는 built-in Kotlin을 전제한다. 전역 플래그 하나로는 양립 불가.
- `flutter pub outdated` 결과 6종의 최신 버전은 모두 Resolvable = 현재 버전이었다.
  AGP 9 대응 버전들은 Flutter 3.35.6(Dart 3.9.2)보다 높은 SDK를 요구한다.
- 해결: 전역은 `android.builtInKotlin=false`로 두고, 루트 build.gradle.kts에서
  `android_alarm_manager_plus` 모듈에만 `com.android.built-in-kotlin`을 적용했다.
  이를 위해 settings.gradle.kts에 해당 플러그인 마커를 `apply false`로 올렸다.
- 부수 정리: 중복이던 `android/build.gradle`(Groovy, Gradle 9에서 제거된
  `rootProject.buildDir` 사용) 삭제, ndkVersion 27.0.12077973 → 28.2.13676358,
  minSdk >= 21에서 불필요한 androidx.multidex 의존성·multiDexEnabled 제거.

### 검증

- `gradlew help`(Gradle 9.1.0)가 성공했고 Flutter 플러그인 13개가 모두 configure 됐다.
- `flutter build apk --release` 성공. 57.1MB(직전 릴리스) → 56.5MB(full mode만)
  → 56.4MB(AGP 9 포함).
- `missing_rules.txt` 비어 있음, `REMOVED CONSUMER RULE` 0건, `resources.txt`에
  AGP 9 최적화 리소스 축소의 도달성 기록 1,929줄.
- R8이 제거한 `com.devground.daegubus.WorkManagerCallback`은 MainActivity.kt:534에
  선언만 있고 참조가 없는 죽은 코드라 제거가 정상이다.

### 남은 일

- **실기기 스모크 미실시.** 빌드 성공은 Retrofit suspend/Gson 런타임 경로를
  증명하지 않는다. 릴리스 전 도착정보 조회, WebView 노선도 브릿지, 알림 액션
  3가지를 실기기에서 확인할 것.
- `android.newDsl` / `android.builtInKotlin` opt-out은 AGP 10에서 제거된다.
  Flutter SDK 업그레이드로 flutter-gradle-plugin이 새 DSL로 이전하면 두 플래그와
  루트의 선택 적용 블록을 함께 걷어낼 것.

## 2026-08-10 (2차): Note10+ 실기기 검증과 strict keep rule 크래시

1차에서 넘긴 실기기 스모크를 진행했고, 빌드 검증만으로는 잡히지 않던 시작 크래시를
발견해 수정했다.

### 발견: R8 strict keep rule 모드가 WorkManager를 깨뜨림

- Note10+(`SM-N976N`, `R3CM70K2YZD`, Android 12 / API 31)에 `adb install -r`로
  데이터 보존 설치 후 첫 실행에서 즉시 크래시했다.

      java.lang.RuntimeException: Unable to get provider
      androidx.startup.InitializationProvider: ... Failed to create an instance of
      class androidx.work.impl.WorkDatabase.canonicalName
        at androidx.work.WorkManagerInitializer

- 원인은 AGP 9가 기본으로 켜는 `android.r8.strictFullModeForKeepRules`다.
  이 모드에서 `-keep class A`는 더 이상 기본 생성자를 함께 유지하지 않는데,
  `configuration.txt` 907행의 room-runtime 2.5.0 consumer rule이
  `-keep class * extends androidx.room.RoomDatabase` (멤버 지정 없음)라
  `WorkDatabase`의 생성자가 제거됐다.
- 같은 형태의 규칙이 384행 `-keep class * extends androidx.work.Worker`,
  936행 `-keep class * implements androidx.versionedparcelable.VersionedParcelable`
  에도 있다. 전부 우리가 고칠 수 없는 서드파티 규칙이라, 앱에서 하나씩 덮는 대신
  `android.r8.strictFullModeForKeepRules=false`로 이 플래그만 AGP 8 동작으로
  되돌렸다. `enableR8.fullMode`와 `optimizedResourceShrinking`은 유지되므로
  Play Console 지적 3개 항목에는 영향이 없다.
- 교훈: `missing_rules.txt`가 비어 있고 릴리스 빌드가 성공해도 full mode의
  런타임 안전성은 증명되지 않는다. 실기기 기동이 유일한 검증이다.

### 검증 결과 (수정 APK, 1.0.4+66)

- **기동**: 크래시 없음. 즐겨찾기(대구삼성창조캠퍼스3, 623, 304)와 최초 설치 시각
  `2026-07-13 13:34:04` 모두 보존됐다.
- **도착정보 (Retrofit suspend + Gson)**: 홈에서 623번 4분(2 개소전)/9분,
  304번 8분/24분, 급행2 4분/10분이 표시됐다. Dart는 MethodChannel
  `getStationInfo`로 네이티브를 호출하고, logcat에 `retrofit2.Retrofit.
  loadServiceMethod`가 실제 실행된 기록이 남아 full mode에서 네이티브 Retrofit
  리플렉션이 동작함을 확인했다.
- **노선 검색·상세**: 623 검색 → `623번 일반` 1건 → 달성군청↔검단동, 배차간격
  평일 13분, 정류장 176개 목록까지 로드됐다.
- **WebView 노선도 브릿지**: 카카오 지도가 렌더링되고 정류장 마커가 표시됐다.
  마커를 탭하자 `칠성고가도로하단` 정보창과 해당 정류장 도착정보(가창2/동구3/
  팔공1 출발예정), 하단 `도착정보 보기` 시트가 떴다. JS→Flutter `postMessage`
  경로가 살아 있다는 뜻이다. chromium ERROR / Uncaught 0건.
- **알림 액션**: 623 알림 아이콘 탭으로 `BusAlertService`가 foreground 전환
  (`isForeground=true`, channel `bus_tracking_ongoing`, category=progress).
  알림 내용이 `곧 도착 [경대교건너]` → `19분 [현재: 복현대백맨션건너]`로 갱신돼
  추적 루프가 도는 것을 확인했다. 펼친 알림의 `추적 중지`를 실행하자
  `isForeground=true` 0건이 되고 추적 알림이 사라졌다. IconCompat
  (VersionedParcelable) 경로도 이 과정에서 함께 통과했다.
- 전체 세션 로그에서 `FATAL EXCEPTION`, `E/flutter`, 미처리 예외, ANR 모두 0건.

### 남은 범위

- API 31 장치이므로 Android 16 상태칩·One UI 8 Now Bar 재검증은 이번에도 범위 밖이며
  기존 [follow-up-status.md](topics/follow-up-status.md) 항목을 유지한다.
- 자동 알람(예약 시간 기반) 경로는 이번 스모크에서 다루지 않았다.

## 2026-08-11: Play 내부 테스트 배포본 실기기 검증 (1.0.4+68)

### 업로드 과정에서 나온 오해

- Play Console이 "이전 출시 버전에서 지원되던 기기 19,171개를 더 이상 지원하지
  않습니다" 경고를 냈다. 조사 결과 **빌드 설정 문제가 아니었다.**
- 지원 기기 표에서 전화/태블릿/TV/차량/Chromebook/Android XR이 예외 없이 -100%,
  "이 출시에서 지원하는 총 기기 수 = 0"이었다. 타게팅 축소는 특정 축만 줄어들지
  모든 폼 팩터를 동시에 0으로 만들지 못한다. Play 안내문의 "App Bundle이
  누락되었기 때문일 수 있습니다"가 실제 원인이었고, 릴리스에 AAB를 첨부하니
  기기 수가 정상 표시됐다.
- 확인 과정에서 릴리스 66 시점(`c454be7`)과 현재의 기기 관련 설정이 완전히
  동일함을 확인했다: minSdk 24(flutter.minSdkVersion), targetSdk 36, compileSdk 36,
  abiFilters armeabi-v7a/arm64-v8a/x86_64, 필수 uses-feature 없음,
  compatible-screens·maxSdkVersion 없음, 밀도 리소스 mdpi~xxxhdpi 유지.
  릴리스 63도 같은 ABI 3종이라 ABI 축소 이력 자체가 없다.
- versionCode는 66 → 67(사용됨) → 68로 올렸다.

### Play 배포본 확인

- Note10+(`R3CM70K2YZD`, Android 12 / API 31)에 내부 테스트로 설치.
  `installerPackageName=com.android.vending`, splits는 base + arm64_v8a +
  ko/en/es + xxhdpi로 전달됐다. 사이드로드 APK가 아닌 Play 재서명·분할 아티팩트다.
- `dumpsys package`의 `minSdk=29`는 앱 선언값이 아니라 Play가 이 기기에 제공한
  변형(variant)의 값이다. 매니페스트 선언은 24로 그대로다.
- 이번 설치는 fresh install이라(`firstInstallTime=2026-08-11 10:28`) 기존
  즐겨찾기 데이터는 초기화됐다.

### 검증 결과

- **기동**: 크래시 없음.
- **위치 기반 근처 정류장**: 새동네아파트앞/칠성고가도로하단/새동네아파트건너가
  도착정보와 함께 표시됐다. 8/10 검증 때 "주변 정류장을 찾는 중..."에서 멈춰 있던
  부분이 이번엔 동작했다(권한 재부여 영향으로 보인다).
- **도착정보**: 501 4분/17분, 623 8분/25분, 304 10분/19분.
- **노선 검색·상세**: 623 → 달성군청↔검단동, 정류장 176개.
- **추적 알림**: `BusAlertService` foreground 전환
  (`isForeground=true`, channel `bus_tracking_ongoing`, category=progress).
- **자동 알람 (8/10에 못 다룬 항목)**: 즐겨찾기 버스를 거쳐
  `AutoAlarmEditScreen`에 진입해 501/새동네아파트앞/10:41/평일 알람을 생성했다.
  `dumpsys alarm`의 현재 uid(u0a1082)에 등록이 확인됐다.

      com.devground.daegubus.AUTO_ALARM T=0(RTC_WAKEUP) F=3 AC=true
      OW=2026-08-12 10:36:00  (등록 2026-08-11 10:42:26)

  표시 시각 10:41보다 5분 이른 10:36에 등록되는데, 도착 정보를 미리 조회하기 위한
  사전 발동으로 보인다. 알람 삭제 후 `Pending alarm batches`에서 잔존 0건으로
  취소도 확인했다.
- 전체 세션 로그에서 `FATAL EXCEPTION`, `E/flutter`, 미처리 예외 **0건**.
- 검증용으로 만든 자동 알람과 즐겨찾기 501은 모두 원복했다.

### 참고

- 자동 알람 추가 흐름은 `SearchScreen`이 `BusStop`을 반환해야만
  `AutoAlarmEditScreen`으로 넘어간다([alarm_screen.dart](../lib/screens/alarm_screen.dart)).
  버스 번호로 검색하면 노선 상세로 빠져 알람 생성에 도달하지 못한다. 즐겨찾기
  경로는 정상이다. 버그로 단정하긴 이르나 UX상 걸리는 지점으로 남겨 둔다.
- API 31 장치라 Android 16 상태칩·One UI 8 Now Bar 재검증은 이번에도 범위 밖이다.

## 2026-08-11 (2차): 자동 알람 off 후 재부팅 유령 알람 검증

사용자가 자동 알람을 삭제가 아닌 **토글 off**로 끈 뒤, 재부팅 시 되살아나지 않는지
확인했다. `BootReceiver`가 `auto_alarm_store`의 항목을 활성 여부 확인 없이 전부
재등록하는 구조라 실증이 필요한 지점이었다.

### 코드 경로

    _toggleAutoAlarm (lib/screens/alarm_screen.dart:433)
      → AlarmService.cancelScheduledAutoAlarm (lib/services/alarm_service.dart:444)
          → nativeBridge.cancelNativeAutoAlarm  (현행 ID + 레거시 ID 2종까지 정리)
      → 채널 "cancelNativeAutoAlarm" (BusApiChannelHandler.kt:53)
          → alarmManager.cancel(pendingIntent) + pendingIntent.cancel()
          → auto_alarm_store 에서 alarmId 제거   ← 재부팅 부활을 막는 지점

레거시 ID 정리는 과거 Flutter의 `String.hashCode` 기반 ID와 과거 BootReceiver의
`Math.abs(Java hash)` 기반 ID까지 함께 취소한다.

### 실증

- 토글 off 시점(11:15:50) `dumpsys alarm`에 `reason=alarm_cancelled` 기록.
  직전 등록은 `PI:ff01606 OW=2026-08-12 11:10:00`(11:15 알람의 5분 전 사전 발동).
- 재부팅 전 사전 조건 확인: User 0이 `stopped=false` 이므로 BOOT_COMPLETED가
  전달되는 상태였다. (stopped 상태면 브로드캐스트가 오지 않아 테스트가 무의미해진다)
- `adb reboot` 후 부팅 완료(12:16:20) + 90초 대기.
- **BootReceiver가 실제로 실행된 것을 확인**했다. 릴리스 빌드는 `Log.d`가 제거돼
  자체 로그가 남지 않으므로 ActivityManager 로그로 확인했다:

      Start proc 12520:com.devground.daegubus/u0a1082 for broadcast
        {com.devground.daegubus/com.devground.daegubus.receivers.BootReceiver}

  사용자 상태도 `RUNNING_UNLOCKED`였다.
- 그럼에도 `Pending alarm batches` 내 daegubus 항목 **0건**, 등록된
  `AUTO_ALARM` **0건**. 유령 알람은 발생하지 않았다.
- 앱을 다시 띄우니 알람(623 / 새동네아파트건너 / 11:15 / 평일 / 출근)이 목록에
  그대로 남아 있고 토글은 off, 활성 시 표시되는 "다음: ..." 줄은 없었다.
  설정은 보존하고 예약만 해제하는 의도된 동작이다.
- `FATAL EXCEPTION` / `E/flutter` / 미처리 예외 0건.

### 남은 리스크

- `BootReceiver.rescheduleAllAlarms()`에는 `isActive` 가드가 없고 저장소 동기화에만
  의존한다. 지금은 취소 경로가 store를 지우므로 맞게 동작하지만, 비활성화 경로가
  하나라도 `cancelNativeAutoAlarm`을 우회하면 재부팅 후 꺼둔 알람이 되살아난다.
  storeEntry에 `isActive`를 넣고 BootReceiver에서 거르는 가드를 추가할 것.

## 2026-08-29: Google Play 2027 메모리·기기 이전 품질 대응

Android Developers Blog의 새 요구사항(Anonymous RSS + Swap, Bitmap memory, DEX
최적화, Zero-Tap Sign-In)을 현재 앱 구조와 대조했다. 앱에는 사용자 계정/로그인이 없어
Restore Credentials API 대상은 아니며, 메모리와 백업 범위를 우선 정리했다.

### 변경

- 기본 홈 탭에서도 `IndexedStack`이 지도/노선도 child를 모두 생성해 Kakao WebView를
  숨긴 채 유지하던 구조를 lazy 생성으로 바꿨다. 지도 탭을 선택할 때만 만들고 탭을
  벗어나면 dispose한다. 시작 시 지도 HTML 사전 로드도 제거했다.
- 지도 런타임 캐시에 상한을 추가했다: 주변 좌표 12, 정류장 도착 24, 정류장 ID 100.
  앱 background/cached 전환과 메모리 압박 때 캐시와 노선 버스 위치 타이머를 정리한다.
  완료 시점에 앱이 이미 background라면 비동기 API 결과를 캐시에 다시 넣지 않는다.
- Android 12+ `data_extraction_rules.xml`과 Android 11 이하 `backup_rules.xml`을
  매니페스트에 연결했다. 즐겨찾기·설정·자동 알람이 든 Flutter preferences는 유지하고,
  번들에서 다시 만드는 DB와 `BusRouteCache.xml`만 cloud backup/device transfer에서
  제외했다. cloud backup은 암호화 기능이 있는 기기에서만 허용한다.
- `app_quality_memory_policy_test.dart`를 먼저 실패시킨 뒤 위 동작과 설정을 구현했다.
  현재 정책은 `topics/app-quality-memory-migration.md`에 정리했다.

### 검증

- `flutter analyze` — 성공, 종료 코드 0 (`No issues found`, 91.9초).
- `flutter test` — 성공, 종료 코드 0, 72건.
- `android\\gradlew.bat :app:compileDebugKotlin --no-daemon` — 첫 실행은 비어 있던 로컬
  Pub 캐시 `package_info_plus-9.0.1` 때문에 실패했다. 빈 디렉터리만 제거하고
  `flutter pub get`으로 같은 버전을 복구한 뒤 재실행 성공, 종료 코드 0.
- `flutter build apk --debug` — 성공, 종료 코드 0. 생성된 `app-debug.apk`는
  160,170,239바이트다.
- `android\\gradlew.bat :app:testDebugUnitTest --no-daemon` — 성공, 종료 코드 0.
- `:app:testDebugUnitTest :app:lintDebug` 결합 게이트 — lint 때문에 종료 코드 1.
  기존 알림 호출의 `MissingPermission` 3건과 로컬 `local.properties`의
  `PropertyEscape` 2건이며 이번 변경 파일의 오류는 아니다. 미완료 항목은
  `topics/follow-up-status.md`에 등록했다.

실제 메모리 감소량과 Play의 최소 25% DEX coverage는 로컬 빌드로 단정하지 않는다.
실기기 `dumpsys meminfo` 상태별 기준선과 Play Console Android vitals/AAB insight 확인이
남아 있다.

## 2026-08-30: Flutter 3.47 정적 분석 호환성 정리

- Flutter 3.47.2에서 추가로 검출된 정적 분석 4건을 정리했다.
- 즐겨찾기 목록 재정렬을 지원 중단된 `onReorder`에서 `onReorderItem`으로 이전하고,
  새 콜백이 목적지 인덱스를 이미 보정하므로 기존 수동 감소 로직을 제거했다.
- `AlarmEventHandler.handleMethodCall()`의 비동기 분기 3곳을 `await`해 `try/catch`가
  Future 완료 시점의 예외도 처리하도록 했다.
- Flutter 3.47.2 `flutter analyze --no-pub` — 성공, 이슈 0건.
- Flutter 3.47.2 `flutter test --no-pub` — 성공, 72건 전체 통과.

## 2026-08-31: 배터리 최적화 안내 홈 진입 차단 수정 및 실기기 검증

Galaxy Note10+에 디버그 APK를 무선 ADB로 설치해 초기 권한 흐름을 확인했다. Samsung의
"배터리 사용량 제한 없음"을 설정해도 `PowerManager.isIgnoringBatteryOptimizations()`와
`dumpsys deviceidle whitelist`에는 앱이 Doze 예외로 나오지 않아 권한 화면이 반복됐다.
제조사별 백그라운드 제한 설정과 Android Doze 예외를 같은 상태로 취급한 것이 원인이었다.

### 변경

- 위치·알림 핵심 권한이 허용되면 배터리 최적화 제외 여부와 무관하게 홈으로 이동한다.
- 배터리 최적화 설정 이동과 상태 표시는 권장 안내로 유지하되 필수 진입 조건에서 제외했다.
- `android_quality_regression_test.dart`에 Doze 예외 상태가 홈 진입을 막지 않는 소스
  회귀 테스트를 추가했다. 수정 전 실패하고 수정 후 통과하는 것을 확인했다.

### 실기기 검증

- 버전 `1.0.4+68` 데이터 보존 업데이트 설치 및 콜드 스타트 성공.
- Doze 예외 목록에 앱이 없는 상태에서 권한 화면을 통과해 홈 도착 정보가 표시됐다.
- 지도는 `.env.json`을 `--dart-define-from-file`로 주입한 빌드에서 주변 정류장 검색과
  현재 위치 버튼까지 정상 표시됐고, 노선도 전환과 홈·백그라운드 복귀도 성공했다.
- logcat의 `FATAL EXCEPTION`, `E/flutter`, ANR은 0건이었다.
- 디버그 `TOTAL PSS`는 지도 foreground 641,847KB에서 홈 전환·background 후
  499,531KB로 감소했다. 릴리스 메모리 기준선으로는 사용하지 않는다.
- `flutter analyze --no-pub` — 성공, 이슈 0건.
- `flutter test --no-pub` — 성공, 73건 전체 통과.

## 2026-08-31: Flutter 3.47.2 전환 및 1.0.4+69 AAB 생성

- 프로젝트 기준을 Flutter 3.47.2/Dart 3.13.2로 올리고 CI도 같은 버전으로 맞췄다.
- Dart SDK 하한을 3.13으로 올리고 SDK 번들 패키지 6종의 lockfile을 갱신했다.
- KGP를 2.2.20으로 올리고, 새 Flutter와 충돌하던 과거
  `android_alarm_manager_plus` 선택적 built-in Kotlin 적용 블록을 제거했다.
- `build_release.ps1`은 PATH에 Flutter가 없으면 `android/local.properties`의
  `flutter.sdk`를 사용한다.
- Flutter 3.47의 새 스타일 lint 3종은 기존 표현을 대규모로 기계 변경하지 않도록
  프로젝트에서 비활성화했다. 오류·경고 진단은 그대로 유지한다.

### AAB 검증

- `flutter analyze --no-pub` — 성공, 이슈 0건.
- `flutter test --no-pub` — 성공, 73건 전체 통과.
- 첫 `build_release.ps1`은 Android Command-line Tools가 없어 Flutter의 native debug
  symbol 확인 단계에서 실패했다. 공식 Windows 도구 패키지를 SHA-256 검증 후 설치했다.
- 재실행 성공: `1.0.4+69`, targetSdk 36, 서명·난독화 AAB 59,115,190바이트.
- 번들에 arm64-v8a/armeabi-v7a/x86_64의 `libapp.so.sym`·`libflutter.so.sym` 6개와
  ProGuard mapping이 포함됐고 JAR 서명 무결성 검사는 종료 코드 0이었다.
- Play Console 업로드는 아직 수행하지 않았다. Console의 업로드 키 대조와 정책 검사는
  실제 업로드가 최종 확인 단계다.

## 2026-08-31: 노선 지도 화면 뒤로가기 버튼 누락 수정

Galaxy Note10+에 `1.0.4+69` 릴리스 서명 APK를 무선 ADB로 설치해 홈·지도·노선도·알람
전 화면을 직접 조작하며 점검했다. 노선 상세(`RouteMapScreen`)에서 지도 아이콘을 눌러
진입하는 `MapScreen`(routeId 지정) 화면에 자체 뒤로가기 버튼이 없어 시스템 back
제스처로만 복귀 가능한 것을 발견했다. 홈 탭에 임베드된 지도(`onShowStationOnHome`
콜백 전달)는 탭 전환이라 문제가 없었고, `Navigator.push`로 여는 이 경로에서만
누락됐다.

### 변경

- `lib/screens/map_screen.dart`: `onShowStationOnHome`이 없을 때(탭 임베드가 아닌
  push 진입일 때)만 좌측 상단에 `HeaderCircleButton` 뒤로가기 버튼을 표시한다.
  `RouteMapScreen`이 이미 쓰는 것과 동일한 컴포넌트라 디자인이 일관된다.

### 실기기 검증

- 점검 중 501번 버스 벨 아이콘을 눌러 실제 실시간 추적 알림(`bus_tracking_ongoing`)이
  약 35분간 떠 있었다 — 테스트 잔여물이며 버스 통과 후 자체 종료됨을
  `dumpsys notification`/`dumpsys activity services`로 확인했다. 자동알람
  자체(동구3, 19:35 평일)는 영향받지 않았다.
- 크래시·ANR 없음 (앱 PID 유지, `died`/`FATAL EXCEPTION` 로그 0건).
- `flutter analyze lib/screens/map_screen.dart` — 이슈 0건.
- 릴리스 APK 재빌드 후 재설치, 노선도 → 623 검색 → 노선 상세 → 지도 아이콘 →
  좌측 상단 뒤로가기 버튼 표시 확인, 탭 시 노선 상세로 정상 복귀 확인.
- 이 수정을 포함해 `1.0.4+69` AAB(56.4MB)를 재생성했다. Play Console 업로드는
  아직 수행하지 않았다.

## 2026-09-01: 삼성 Now Bar(Live Update) 승격 조건 실기기 검증

외부 블로그(안드로이드 16 Live Update API만 구현하면 One UI 8+에서 서드파티 앱도
자동으로 Now Bar에 뜬다는 내용)를 근거로, 이미 구현돼 있던 `NotificationHandler.kt`의
`ProgressStyle` 기반 실시간 추적 알림이 실제로 Now Bar에 승격되는지 Galaxy S25
Ultra(SM-S938N, Android 17 / One UI 9, 빌드 `CP2A.260605.016.S938NKSUCZZHL`)
실기기로 검증했다.

### 1차 결과: 승격 안 됨

- 디버그 빌드 로그로 `hasPromotableCharacteristics()=true`를 확인했고, 앱 설정
  화면의 "실시간 정보(Live Updates)"도 "활성화됨"으로 표시돼 `canPostPromotedNotifications()`도
  true였다.
- 그런데도 상태바엔 일반 알림과 동일한 단색 아이콘만 떴다. SystemUI 쪽에서
  `Key android.progressSegments expected Parcelable[] but value was a
  java.util.ArrayList` `ClassCastException`이 반복 발생하는 것도 확인했다
  (androidx.core:core-ktx:1.17.0의 `NotificationCompat.ProgressStyle` Bundle
  직렬화가 네이티브 리더 기대 타입과 다름). 처음엔 이 예외가 승격 실패 원인으로 보였다.
- 설정 > 실시간 정보 시스템 목록(성남/네이버지도/당근/배달의민족/Perplexity/카카오T/
  스타벅스 등)에는 서드파티 앱도 포함돼 있었지만 대구버스는 목록에 없었다.

### 2차 결과: 진짜 원인은 개발자 옵션

블로그 댓글(서재원 답변)에서 확인한 대로, 삼성 갤럭시는 **개발자 옵션 > 추가 설정
(앱 섹션) > "모든 앱의 실시간 정보 보기"(Real Time Notification Test)**를 켜야
화이트리스트 미등록 서드파티 앱도 Now Bar에 노출된다. 이 옵션은 해당 기기에
이미 켜져 있었으나, 껐다 다시 켜서 상태를 갱신하자 즉시 상태바에 파란 알약형
Now Bar 칩("🚌 3개소전")이 표시됐다. `progressSegments` 예외는 승격 자체를 막는
원인이 아니었다(승격된 뒤에도 계속 발생 중일 가능성은 남아 있으나 별도 이슈).

### 결론

- 코드/설정은 API 요구사항을 전부 만족한다: `ProgressStyle`, `POST_PROMOTED_NOTIFICATIONS`,
  `setOngoing`/`setRequestPromotedOngoing`, `hasPromotableCharacteristics`/
  `canPostPromotedNotifications` 확인 로직까지 모두 정상.
- 하지만 **일반 사용자(개발자 옵션을 켜지 않은 기기)** 에게 실제로 Now Bar가
  노출되는지는 이번 검증으로 확인되지 않았다 — 삼성이 앱을 공식 화이트리스트에
  등록해주기 전까지는 API 구현만으로는 부족할 가능성이 있다. 이 점은 follow-up-status.md에
  미해결 항목으로 남긴다.

## 2026-12-08: Kakao 지도 SDK 준비 전 초기화 오류 수정

- 연결된 Galaxy S25 Ultra(SM-S938N, Android 17)의 ADB UI 계층에서
  `지도 로드 오류: kakao.maps.LatLng is not a constructor` 표시를 확인했다.
- WebView 원격 진단에서 실제 지도 스크립트
  `http://t1.kakaocdn.net/mapjsapi/js/main/4.5.31/kakao.js`의
  `net::ERR_CLEARTEXT_NOT_PERMITTED`를 확인했다. 네트워크 보안 설정에는
  `kakaocdn.com`만 허용돼 실제 `kakaocdn.net` 요청이 차단된 것이 원인이다.
  실제 CDN 도메인을 허용 목록에 추가했다.
- bootstrap의 onload와 DOM 로드 1.2초 후 타이머가 SDK 상태를 준비 완료로
  강제 처리해, 위 차단 상태에서도 `LatLng` 생성자를 호출하는 문제도 수정했다.
- `autoload=false`와 `kakao.maps.load()` 콜백을 사용해 실제 SDK 준비 후에만
  `mapLoaded`를 전달한다. Flutter는 DOM보다 먼저 도착한 완료 이벤트도 보관하고,
  강제 완료 타이머는 제거했다. SDK 다운로드 실패는 `mapError`로 전달한다.
- `node --test test/kakao_sdk_loading_test.cjs`: 지연 로딩·다운로드 실패·실제 CDN
  허용 정책을 각각 수정 전 실패로 재현한 뒤 수정 후 3건 통과했다.
- `flutter analyze`: 이슈 0건.
- 기존 지도 카드 위젯 테스트는 Windows 앱 제어 정책이 `flutter_tester.exe` 실행을
  차단해 수행하지 못했다.
- 별도 패키지 `com.devground.daegubus.mapcheck`의 릴리스 APK로 Galaxy S25
  Ultra에서 최종 수정본을 검증했다. 업데이트 설치 후 프로세스를 종료·재실행했을 때
  별도 WebView 진단 조작 없이 지도 타일, 현재 위치, 주변 정류장 마커가 표시됐다.
  기존 설치본은 서명이 달라 업데이트 설치가 거부됐으며 데이터는 유지했다.

## 2026-12-08: Play 업로드용 1.0.4+71 AAB 생성

- 사용자 요청에 따라 `pubspec.yaml`을 `1.0.4+71`로 변경하고
  `build_release.ps1`로 서명·난독화 AAB를 생성했다. 지도 CDN 및 SDK 초기화 수정이
  포함돼 있다.
- 산출물: `build/app/outputs/bundle/release/daegu-bus-1.0.4-71.aab`,
  59,116,263바이트. 기본 `app-release.aab`와 동일한 파일이다.
- 번들 내부 manifest에서 패키지 `com.devground.daegubus`, `versionCode=71`,
  `versionName=1.0.4`를 확인했다. CDN 허용 리소스와 수정 HTML, ProGuard mapping,
  arm64-v8a/armeabi-v7a/x86_64 native debug symbols 6개를 확인했다.
- `jarsigner -verify`는 `jar verified`, 종료 코드 0이었다. 자체 서명 인증서와
  타임스탬프 부재, JarInputStream 엔트리 순서 관련 경고는 출력됐다.
- SHA-256: `63ad94135992dc3a351cef6be8126b17845abdc78fb87f508d08fbf2003f1969`.
- 최종 `flutter analyze --no-pub` 이슈 0건, 지도 SDK/CDN 회귀 테스트 3건 통과.
  Play Console 업로드·배포는 수행하지 않았다.

## 2026-12-12: 정류장 추적 시작과 알림 권한 오류 수정

- 첫 도착 정보 API 응답 전에 로딩 알림으로 포그라운드 전환을 완료한다.
  한 코루틴에서 순차 조회하고, 중지하거나 정류장을 바꿀 때 기존 요청을 취소한다.
- Android 알림 권한이 거부·철회되면 일반 도착/오류 알림 게시만 건너뛴다.
  진행 알림을 별도로 게시하지 않고 정류장 추적 서비스의 startForeground에 전달한다.
- Flutter 정적 분석, Android 소스 회귀 17건, Kotlin 컴파일·Android 단위 테스트 통과.
  Android lint는 Windows의 프로젝트 D:와 Pub 캐시 C: 경로 충돌로 실행되지 않았다.
  실기기·배포는 검증하지 않았고 기존 지도 +71 작업은 유지했다.

## 2026-12-19: [핫픽스 1.0.4+72] 대구시 버스 서버 인증서 교체(GlobalSign Root R46) 대응

- 기준: Play에 올라간 1.0.4+71의 소스. 메인 폴더에만 있던 커밋되지 않은 변경을
  `release/1.0.4-71` 브랜치로 보존했다. 이 변경에는 71 빌드 뒤인 12-12의 정류장 추적·
  알림 권한 수정도 함께 들어 있다.
- 증상: 2026-12-16부터 businfo 서버 인증서가 `GlobalSign GCC R46 DV TLS CA 2025` →
  `GlobalSign Root R46` 체인으로 바뀌었다. R46 루트가 없는 Android 10 이하 기기에서
  도착 정보와 노선 조회가 실패한다(네이티브 `Trust anchor for certification path not
  found`, Dart `CERTIFICATE_VERIFY_FAILED`).
- 수정: `codex/android-quality-refactor`의 PR #5(b432011)에서 이 기준에 있는 부분만
  가져왔다. `res/raw/globalsign_root_r46.pem`, network_security_config의 대구 서버
  전용 trust-anchors(기기 루트 유지), `lib/utils/daegu_tls.dart`의 SecurityContext를
  DioClient와 노선 상세 직접 조회에 적용했다. 초정밀(accubus) 코드는 이 기준에 없어
  제외했다. 인증서 검증은 끄지 않는다.
- 버전: `1.0.4+72`.

## 2026-12-19: [핫픽스 1.0.4+72] 홈 도착 시간 자동 갱신, TTS 채널 누락 수정

S9+에서 +72를 검증하다 찾은 기존 버그다. main·+68에도 같은 코드가 있다.

- 증상: 홈 정류장 카드의 도착 시간이 8분 넘게 그대로였다. 같은 시각 진행 알림은 10분 → 9분으로 바뀌고 있었다.
- 원인 1: 60초 갱신 타이머를 앱 시작 때만 만들었다. 위치를 받아 근처 정류장이 나중에 선택되거나 검색·알람 칩으로 고르면 타이머가 없다.
  `_loadBusArrivals()`가 타이머를 보장하도록 바꿨다. 이미 돌고 있으면 다시 만들지 않는다.
- 원인 2: 실시간 도착 캐시(`BusCacheManager`)가 5분이라, 타이머가 돌아도 같은 값을 돌려줬다. 20초로 줄여 동시에 몰리는 중복 조회만 막는다.
- 부작용 방지:
  - 백그라운드에서는 타이머를 멈추고, 돌아오면 바로 새로 조회한다.
  - 선택 정류장 외 근처·즐겨찾기 정류장은 5분 지난 것만 다시 조회한다(기존 캐시와 같은 주기).
- TTS: Dart가 `com.devground.daegubus/tts` 채널로 부르는 `isHeadphoneConnected`·`stopTTS`·`getAudioOutputMode`의 네이티브 처리기가 없어 `MissingPluginException`이 났다.
  그래서 이어폰을 꽂아도 "연결 안됨"으로 판정돼, 이어폰 전용 모드의 알람 설정 안내가 나오지 않았다.
  `TtsChannelHandler`가 bus_api 채널과 같은 구현으로 처리하게 했다.
- 확인(S9+, Android 10):
  - 앱 시작 때 17건을 조회한 뒤 1분마다 선택 정류장 1건만 조회한다.
  - 백그라운드 130초 동안 0건이다. 복귀 즉시 1건을 조회한다.
  - 홈 도착 시간이 갱신된다.
  - 이어폰 확인이 예외 없이 응답한다(이어폰 미연결 상태에서만 확인).
  - flutter test 84개 통과, analyze 0건.

## 2026-12-19: Play 업로드용 1.0.4+72 AAB 생성

- main(fd706aa, PR #6 병합)에서 `build_release.ps1`과 같은 인자로 서명·난독화 AAB를 생성했다.
  `flutter build appbundle --release --build-name=1.0.4 --build-number=72 --obfuscate --split-debug-info=build/debug-info --dart-define-from-file=.env.json`
- 산출물: `build/app/outputs/bundle/release/daegu-bus-1.0.4-72.aab`, 59,157,687바이트. 기본 `app-release.aab`와 같은 파일이다.
- 번들 manifest: 패키지 `com.devground.daegubus`, `versionCode=72`, `versionName=1.0.4`.
- R8 mapping(`proguard.map`)과 arm64-v8a·armeabi-v7a·x86_64 native debug symbols 6개를 포함한다.
- 서명: `jarsigner -verify` 결과 `jar verified`. 서명 인증서 SHA-256이 71 AAB와 같다
  (`8E:C1:68:01:…:BA:37:C1:6D`).
- SHA-256: `f53e30b3e9c3f9ada2c7ebcadcd91abadcb80e0b55f1c874c5ec1a040f2fb851`.
- PowerShell 5.1에서 스크립트 출력을 `*>&1`로 묶으면 Java 경고(stderr)가 오류로 처리돼 중단된다. 스크립트는 리다이렉트 없이 실행한다.
- Play Console 업로드·배포는 수행하지 않았다.

## 2026-12-19: 1.0.4+72 Play 내부 테스트 실기기 검증 (S25 Ultra, Android 17)

- 사용자가 Play Console 내부 테스트에 +72를 올렸다. S25 Ultra에 Play 스토어로 1.0.4(72)가 설치됐다.
- 확인:
  - 홈의 근처·즐겨찾기·선택 정류장 도착 정보가 표시된다.
  - 60초 자동 갱신이 동작한다(623 11분 → 10분 → 9분).
  - 백그라운드에서 돌아오면 바로 새 값으로 갱신된다.
  - 304번 노선 정류장 112개와 카카오 지도·정류장 마커가 표시된다.
  - 304번 알람에서 Live Update 알림이 뜬다("3개소 전", 현재 위치, 진행 막대). "추적 중지"로 서비스와 알림이 정리된다.
  - 인증서 오류·크래시·ANR 0건.
- 테스트 중 USB 연결이 두 번 끊겨 다시 연결한 뒤 이어서 진행했다.

## 2026-12-19: 노선 지도 실시간 버스 마커 복구, 정류장 DB 서버 기준 갱신

### 원인
- **버스 마커:** 노선 지도에 실시간 버스 마커가 하나도 그려지지 않았다.
  - 앱은 `buses[].latitude/longitude`를 읽었다.
  - 서버 `realtime/pos/{routeId}`는 `body[]`에 TM 좌표(`ngisXPos/ngisYPos`)만 준다.
- **정류장 핀 위치:** 확대하면 정류장 핀이 카카오 지도의 정류장 아이콘과 수십 m 어긋나 보였다.
  - 앱 DB 좌표는 서버 좌표와 일치했다(304번 112개 중 111개가 0.1m 이내).
  - 어긋남은 대구시 BIS와 카카오의 정류장 데이터 차이다. 정류장마다 다르고, 칠성고가도로하단이 약 30m 어긋난다.
  - 예전의 카카오 정류장 위치 보정 코드는 존재하지 않는 `BUS_STOP` 분류로 검색해서 한 번도 동작하지 않았다.
- **번들 DB:** 서버와 비교하니 좌표가 0.5m 이상 어긋난 정류장이 228개였다(최대 200m). 서버에만 있는 정류장도 1,053개였다.

### 변경
- **`lib/utils/bus_positions.dart`**
  - 서버 TM 좌표(GRS80 TM 동부원점, EPSG:5187)를 WGS84로 바꾸는 `daeguTmToWgs84`를 추가했다.
  - 응답을 해석하는 `parseBusPositions`를 추가했다.
  - `map_screen`이 이 함수로 버스 마커를 그린다. 마커 위치는 버스가 지금 있는 정류장 좌표다. 서버가 GPS가 아니라 정류장 단위로 위치를 준다.
- **`scripts/refresh_bus_stops_db.py`**
  - 전체 324개 노선의 정류장 목록으로 번들 DB를 갱신한다.
  - 기존 정류장은 좌표, 이름, 노선 목록, bsId를 서버 값으로 바꾼다.
  - 새 정류장 1,053개를 추가했다. wincId가 없거나 겹치면 bsId에 station_id를 넣는다.
  - 서버에 없는 89개는 즐겨찾기가 끊기지 않도록 남겼다.
  - 결과: 정류장 5,303개, `user_version`은 5다.
- **DB 교체(네이티브·Dart)**
  - 설치본 DB의 `user_version`이 번들보다 낮으면, 열기 전에 임시 파일에 복사한 뒤 바꿔 넣는다.
  - 남은 WAL·저널 파일은 지운다.
  - 기존 `onUpgrade`는 열린 파일을 지우고 다시 복사했다. 그래서 앱을 다시 시작하기 전까지 예전 데이터를 읽었다.

### 검증
- `flutter test`(93개) 통과, `flutter analyze` 문제 0건.
- 에뮬레이터(Android 16)에서 기존 main 빌드를 설치하고 실행해 DB v4, 정류장 4,250개 상태를 만들었다. 이어서 이 브랜치 빌드로 업데이트했다.
  - 실행하자마자 DB가 v5, 정류장 5,303개로 교체됐다. 무결성 검사도 통과했다.
  - 304번 노선 지도의 WebView에서 버스 마커 11개가 서버 좌표에 그려진 것을 확인했다.

## 2026-12-19: Play 업로드용 1.0.4+73 AAB 생성

- `fix/bus-marker-tm-db-coords`(631669c, 버전 1.0.4+73)에서 `build_release.ps1`로 서명·난독화 AAB를 생성했다.
  서명 키는 이 worktree에 없어 `ORG_GRADLE_PROJECT_STORE_FILE`로 메인 폴더의 keystore 경로를 지정했다.
- 산출물: `build/app/outputs/bundle/release/daegu-bus-1.0.4-73.aab`, 59,234,875바이트. 기본 `app-release.aab`와 같은 파일이다.
- 번들 manifest: 패키지 `com.devground.daegubus`, `versionCode=73`, `versionName=1.0.4`.
- 번들 안 `bus_stops.db` 두 개(Android assets, Flutter assets)는 `user_version` 5, 5,303행이다.
- R8 mapping(`proguard.map`)과 arm64-v8a·armeabi-v7a·x86_64 native debug symbols 6개를 포함한다.
- 서명: `jarsigner -verify` 결과 `jar verified`. 서명 인증서 SHA-256이 72 AAB와 같다
  (`8E:C1:68:01:…:BA:37:C1:6D`).
- SHA-256: `73e02006fecf8c3f33e7c981b7003b4a3a5fa4607648ea23b1a5e660b5711e9f`.
- flutter test 93개 통과, analyze 0건.
- Play Console 업로드·배포는 수행하지 않았다.

## 2026-12-11: 하차 정류장 도착 알람 추가

- 요청: 버스를 탄 상태에서 내릴 정류장에 가까워지면 알람이 울리게 해 달라.
- 방식: 버스 실시간 위치 대신 휴대폰 GPS를 쓰는 위치 포그라운드 서비스
  (`AlightingAlarmService`, `foregroundServiceType="location"`,
  `FOREGROUND_SERVICE_LOCATION`). 사용자가 직접 시작하므로 앱 사용 중 위치 권한만
  쓰고 `ACCESS_BACKGROUND_LOCATION`은 추가하지 않았다.
- 진입: 노선도 → 정류장 탭 → 도착 예정 시트의 "여기서 내릴 때 알려주기".
  알림 거리 200/300/500m, 알람음 선택. 시트는 `isScrollControlled: true`로 바꿨다.
- 좌표: 노선도 API가 좌표를 0으로 주므로 `DatabaseHelper.getStationCoordinates()`로
  `bus_stops.db`의 `station_id`/`bsId`에서 찾는다. 하차 정류장 좌표가 없으면 시작하지 않는다.
- 판정은 순수 클래스 `AlightingAlarmTracker`로 분리하고 JVM 단위 테스트 9개를 추가했다
  (Kotlin 2.1 + JUnit 4 단독 실행으로 통과). Dart 쪽은 `AlightingAlarmPlan` 테스트와
  manifest/서비스 소스 회귀 테스트를 `test/alighting_alarm_plan_test.dart`에 추가했다.
- 신규 채널 `com.devground.daegubus/alighting_alarm` (`AlightingAlarmChannelHandler`).
- 에뮬레이터용 샘플 경로 `docs/testing/alighting-alarm-banwoldang-to-dongdaegu.gpx`.
- 미실행: 작업 환경에 Flutter/Android SDK가 없어 `flutter analyze`, `flutter test`,
  Gradle 컴파일은 돌리지 못했다. 서비스·채널 코드는 android-all(API 34) jar와
  androidx/Flutter 스텁으로 컴파일만 확인했다. Play Console FGS location 신고 필요.

## 2026-12-11 (2차): 하차 알람 UI 다듬기와 CI gradlew 실행 권한

- 노선도 상단에 켜진 하차 알람 배너(정류장·노선·"끄기") 추가. 노선 목록의 종 아이콘을
  기점/종점과 같은 태그 형식의 "내릴 곳"(tertiary)으로 바꿨다.
- 시작 버튼에 준비 중 표시(스피너), 성공 스낵바에 "끄기", GPS 꺼짐 스낵바에 "위치 설정" 액션.
- 다이얼로그를 정류장 카드 + 전체 폭 거리 세그먼트 + 거리별 안내 문구 + 알람음 스위치로 정리하고 문구를 줄였다.
- Android가 아닌 플랫폼에서는 시작 버튼을 숨긴다.
- CI `Run Android unit tests and lint`가 `./gradlew: Permission denied`(exit 126)로 실패했다.
  `android/gradlew`가 git에 100644로 저장돼 있었기 때문이라 실행 권한(100755)을 줬다.
  같은 커밋의 `flutter analyze`와 `flutter test`는 통과했다.

## 2026-12-11 (3차): 하차 알람 진행 카드

- 사용자가 보낸 지하철 실시간 알림 화면을 참고해 노선도 상단 배너를 진행 카드로 바꿨다:
  마지막 4정거장 가로 노선, 버스 아이콘·"내 위치" 말풍선, "N정거장 전 · 거리", 큰 "알람 끄기" 버튼,
  도착 뒤 어두운 "곧 하차해주세요" 안내.
- 네이티브 상태 조회에 정류장 이름·마지막 거리·남은 정거장·도착 여부를 더했고, 화면은 켜진 동안 3초마다 조회한다.
- 도착 알림 제목을 "하차 정류장 도착" → "곧 하차해주세요"로 바꿨다(반경 밖에서 미리 울리므로 "지금"이 아닌 "곧").
- `AlightingAlarmStatus`를 `lib/models/alighting_alarm_status.dart`로 분리하고 위젯 테스트
  `test/alighting_progress_card_test.dart`(좁은 화면·다크 모드 오버플로 포함)를 추가했다.

## 2026-12-11 (4차): lint MissingPermission 3건 처리

- PR #3 CI의 `:app:lintDebug`가 기존 `MissingPermission` 3건(follow-up-status의 lint 게이트 항목)으로
  실패했다. 같은 실행에서 Kotlin 컴파일, `:app:testDebugUnitTest`, `flutter analyze`, `flutter test`는 통과했다.
- `NotificationHandler`의 일회성·오류 알림 2곳과 `StationTrackingService`의 사전 알림 1곳의
  `notify()`를 `SecurityException` 처리로 감쌌다. 정류장 추적은 알림 권한이 없어도 `startForeground`까지 진행한다.
- 첫 재실행은 Maven Central 429(Too Many Requests)로 Gradle 설정 단계에서 실패해 한 번 다시 돌렸다.

## 2026-12-11 (5차): 에뮬레이터 확인과 하차 알람 수정

- API 36 에뮬레이터에서 156번 "동대구역복합환승센터앞"을 300m로 켜고 반월당→동대구 GPX를 2배속으로 재생해 확인했다.
  진행 카드·진행 알림의 남은 거리 갱신, 도착 시 "곧 하차해주세요" 카드·알림, TTS 2회(12초 간격),
  도착 알림 "확인"·진행 알림 "알람 끄기"·카드 "알람 끄기"로 서비스와 알림이 모두 정리되는 것을 봤다.
- 진동 수정: 도착 알림 채널의 기본 진동이 서비스의 긴 진동(0.9초×5)을 0.7초 만에 덮어썼다
  (`dumpsys vibrator_manager`에서 `cancelled_superseded`). 채널을 `alighting_alert_v2`(진동 끔)로 바꾸고
  예전 채널은 지운다. 수정 후 6.1초 패턴 전체가 `finished`.
- TTS 수정: 설정의 "음성 안내 사용"을 꺼도 하차 알람은 말했다. `flutter.use_tts`를 확인하고,
  출력 모드는 `BusAlertService`가 떠 있을 때만 갱신되는 `AppSettings` 사본 대신 `flutter.speaker_mode`를 먼저 읽는다.
- 스낵바 수정: Flutter 3.47에서 `action`이 있는 SnackBar가 기본으로 계속 떠 있어(`persist`), 시작 스낵바가
  노선도 하단을 가렸다. `persist: false`, 6초로 지정했다.
- GPX는 동대구역(1569)을 지나도록 만들어져 환승센터앞까지는 최소 약 291m다. 환승센터앞으로 시험할 때는 300m 이상을 쓴다.

## 2026-12-11 (6차): 노선 목록에서 바로 켜는 하차 알람

- 사용자가 보낸 참고 화면(정류장 줄마다 알람 버튼, 켜진 곳만 채운 색)을 보고 노선도 정류장 목록을 바꿨다.
  시트를 열지 않고 목록에서 한 번에 켜고 끌 수 있다. 줄 위젯은 `lib/widgets/route_station_row.dart`로 분리했다:
  순번 원을 세로선으로 잇는 타임라인, 오른쪽 알림 버튼(꺼짐 외곽선·켜짐 primary 채움·처리 중 스피너), "내릴 곳"·기점·종점 태그.
- 시트와 목록이 같은 다이얼로그·결과 스낵바를 쓰도록 `_showAlightingAlarmDialog`, `_showAlightingStartResult`로 묶었다.
  목록에서 켰는데 좌표가 없으면 bsId 변환 ID로 한 번 더 시도한다(시트의 `_effectiveStationId`와 같은 역할).
- 줄 전체 `InkWell`이 버튼의 접근성 라벨을 삼키는 문제가 있어 버튼을 `Semantics(container: true)`로 분리했다.
- 에뮬레이터에서 목록 30번(동대구역복합환승센터앞)을 켜자 위에 진행 카드가 생기며 목록이 약 7줄 밀렸다.
  카드 높이 변화만큼 스크롤을 보정하게 고쳤고, 켜고 끌 때 누른 줄이 같은 자리에 있는 것을 확인했다.
- `test/route_station_row_test.dart` 4개 추가. `flutter analyze` 문제 없음, `flutter test` 92개 통과.

## 2026-12-11 (7차): 출퇴근 즐겨찾기와 출발·도착으로 찾기

- 요청: 정류장 이름을 입력해 출발·도착을 바로 정하는 간단한 찾기, 타는 버스가 일정한 사용자를 위한 출근·퇴근 즐겨찾기.
  현재 상태는 [topics/commute-trip.md](topics/commute-trip.md).
- 홈 맨 위에 출퇴근 카드 두 개(`CommuteSection`), 찾기 화면(`TripPlannerScreen`)을 추가했다. 결과 카드에서 승차·하차 알람을 바로 켠다.
  하차 알람 다이얼로그를 `lib/widgets/alighting_alarm_dialog.dart`로 옮겨 노선도와 같이 쓴다.
- 공통 노선은 로컬 DB `route_list`로 고른다. 이를 위해 네이티브 `getStationRouteLists`를 추가했다(MethodChannel 37개).
- 에뮬레이터에서 반월당역(1번출구)1 ↔ 동대구역복합환승센터앞을 확인하다가, 사용자가 길 건너편 정류장을 고르면
  "반대 방향"으로 결과가 비는 문제가 컸다. 고른 정류장 주변(탈 쪽 150m, 내릴 쪽 300m)을 묶어 함께 찾게 했다.
  동대구역복합환승센터건너 → 반월당역(1번출구)1은 이제 "옆 환승센터앞에서 승차"하는 650번과
  264m 떨어진 남문아파트앞에서 내리는 동구1-1을 보여 준다.
- 검색 입력이 전역 테마의 알약 테두리를 물려받아 어색했다. 테두리·채움을 끈 평평한 입력으로 바꿨다.
- `test/trip_planner_test.dart` 추가, `android_quality_regression_test.dart`의 메서드 목록 갱신.
  `flutter analyze` 문제 없음, `flutter test` 102개 통과.

## 2026-12-12: 출퇴근길 반복 승차 알람과 하차 설정 연결

- PR #3 작업 트리에서 실제 승차 정류장·노선 ID를 홈 도착 정보까지 보존하고, 출퇴근 노선에서
  기존 반복 알람을 추가하거나 수정한다. 원격 PR과 +71 지도 작업 트리는 병합하지 않았다.
- 기존 공휴일·사용자 휴무일 동작을 재사용한다. 활성 알람 동기화 중 제외 옵션이 사라지는 문제와
  날짜 변경 후 예약이 남는 문제를 수정했다. 자정 전 사전 알람도 실제 예약일을 확인한다.
- 도착 임박 모드에서 모르는 정류장 수 0을 임박으로 판단하지 않는다. 탑승 후 수동 하차
  알람은 출근·퇴근별 알림 거리/소리 옵션을 재사용하며 다른 활성 하차 알람의 교체를 확인한다.
- 전국 초정밀 OpenAPI의 대구 실데이터와 실기기 위치/알림 동작은 별도 검증이 필요하다.
- 검증: Flutter 분석 이슈 0건, 전체 Flutter 테스트 105건, Android JVM 단위 테스트 24건, 최종 디버그 APK 빌드 통과.
  연결된 테스트 기기가 없어 GPS 실주행/설치와 잠금화면 알림은 확인하지 않았다.

## 2026-12-12: 전국 초정밀 버스 위치를 노선도에 연결

- 서버에서만 공공데이터 15157601 인증키를 사용하고, 검증된 지역·노선 대응과 최신 GNSS
  수집 시각을 통과한 차량을 카카오 노선도에 표시한다. 미설정·오류·지연이면 기존 대구 BIS로 복귀한다.
- 기기 GPS 좌표는 서버에 보내지 않는다. 승·하차 알람의 GPS/도착정보 판단은 변경하지 않았다.
- 인증키 없이 공식 경로 호출 시 HTTP 401을 확인했다. 대구 623번 실데이터 및 운영 서버 적용은
  승인된 키와 노선 대응 검증이 필요하다. 구성 절차는 [초정밀 버스 문서](topics/precision-bus.md) 참조.

## 2026-12-12: 출퇴근 알람의 노동절·제헌절 대체공휴일 반영

- 2026년부터 공휴일인 노동절과 제헌절을 복원했다. 2027년 대체공휴일 5월 3일과 7월 19일을
  번들에 넣고, CDN 응답이나 신선·만료 캐시에서 빠져도 보완한다. 계산 fallback에도 새 규칙을 적용한다.
- Android도 해당 날짜를 오프라인에서 건너뛴다. 공휴일 제외를 끈 알람은 그대로 울리며,
  공휴일 제외를 쓰는 알람의 사용자 휴무일 설정은 보존한다.
- Flutter 분석 이슈 0건, 전체 테스트 113건, Android JVM 단위 테스트 26건과 디버그 APK 빌드 통과.
  실기기 날짜별 발화는 확인하지 않았다.


## 2026-12-13: 623번 노선도 초정밀 일부 조회 (기본 꺼짐)
- 지도 버튼과 별도 수동 POST를 추가. 시 웹 응답 모의 검증, 합산 5분 대기 및 일 24건 상한.
- 운영자 파일/전국 GNSS/공공 BIS 정류장 기준 마커와 수동 일부 조회를 구분. 알람·GPS는 기존대로 유지.
- 현장 TLS, 서비스 허용 범위, 실시간 위치와 기기 표시는 활성화 전에 추가 검증이 필요하다.

## 2026-12-13: 홈 정류장 도착 목록에서 623번 초정밀 조회
- 선택한 정류장의 검증된 623번 행에 초정밀 버튼 하나를 표시한다. 기존 지도에 이미 받은 위치를 전달해 중복 조회하지 않는다.
- 일반 앱은 기본 비활성 상태다. 별도 디버그 진입점에서만 경대교건너·623번 예시 데이터로 화면 이동을 확인한다.


## 2026-12-13: 정류장 초정밀 버튼 실기기 확인

- Android 10 갤럭시 S9+에 클라우드 디버그 APK를 설치했다. 첫 빌드에서 HTTP CDN 차단으로 지도 흰 화면을 재현했다.
- 지도 리소스를 HTTPS로 불러오고 SDK·지도 생성 준비를 기다리도록 수정했다. 수정 APK를 같은 서명으로 갱신했다.
- 홈 → 경대교건너 → 623번 초정밀에서 실제 카카오 지도와 보라색 예시 차량 마커 2개를 확인했다. 공공데이터 인증키는 APK에 포함하지 않았으며 실시간 차량과 알람은 이 검증 범위에 포함하지 않았다.

## 2026-12-13: 623번 웹 지도 표시점 일치

- 차량 상세의 마지막 WGS84 표시점만 사용하고 잘못된 마지막 점·원시 GPS 대체를 차단했다.
- 홈 디버그 화면의 임의 좌표 두 건을 관측 시각이 있는 시 지도 기록 한 건으로 교체했다.
- 수동 조회 횟수 제한·만료·기본 지도·승하차 알림은 유지한다. [검증 기준](topics/precision-bus.md)

- 623번 좌표 수정 v3 실기기: Galaxy S9+ (Android 10)에 `com.devground.daegubus.replay623`를 별도 설치했다. 기존 앱과 데이터는 유지했다. 홈 → 경대교건너 → 623 초정밀에서 카카오 지도 초기화와 연암네거리 도로 위 보라색 623 마커 1개를 확인했다. 2026-12-13 12:51:42 KST에 기록된 대구시 웹 좌표 1건의 재생이며, 운영 프록시 배포와 실시간 이동은 검증하지 않았다.

- 623번 실데이터 USB 검증: Galaxy S9+의 별도 디버그 설치에서 일반 앱 홈으로 시작하여 초정밀을 한 번 눌렀다. 예시·재생 데이터 없이 대구시 BIS 웹의 Accubus 목록과 차량 상세를 각각 1회 요청했고, 2026-12-13 13:51:00 KST의 웹 보정점을 검단로 카카오 지도 마커와 대조했다. 게시판·알림 데이터와 휴대폰 위치 권한은 건드리지 않았다. 검증 후 임시 USB 포트와 1회용 서버를 닫았다. 운영 앱의 설치본 및 HTTPS 배포는 그대로다.

- Cloudflare Workers 무료 HTTPS 파일럿 배포: `daegubus-623.blitzmaske.workers.dev`, 소스 `deploy/cloudflare/daegubus-623`. 인증 없는 요청은 404, 623번 사용자 탭만 허용한다. 단일 Durable Object가 한국시간 기준 5분 간격과 하루 24회의 전체 상한을 배포와 재시작 사이에도 유지한다. Galaxy S9+의 별도 `com.devground.daegubus.pilot623` 일반 홈에서 USB 중계 없이 HTTPS 200을 받았고 2026-12-13 15:44:48 KST에 관측한 623번 보정점이 달서구청 앞 카카오 지도에 표시됐다. 차량 조회 두 건, 최초 인증서 연결 검사 한 건만 예약됐다. 설치 키는 폰 Keystore로 보호하며 원래 배포 앱이나 GitHub는 변경하지 않았다.

## 2026-12-13: 노선도·지도 초정밀 버스 위치 (accubus 직접 조회)

- 노선도에서 선택한 노선 차량만 accubus에서 직접 받아 정류장 사이 행과 지도 마커로 표시. 상세는 `docs/topics/precision-bus.md`.
- 지도 마커는 서버가 준 도로 좌표를 대기열로 따라가며 5초 갱신 사이에도 끊기지 않고 이동.
- S9+(Android 10)에서 `CERTIFICATE_VERIFY_FAILED` 확인 → 올바른 중간 인증서를 이 클라이언트에만 추가해 해결. 304번 8~9대 표시 확인.
- 디버그 빌드 `-P devAppIdSuffix=.precision`으로 기존 앱과 별도 설치 가능.

## 2026-12-18: 선택한 정류장과 노선의 초정밀 표시·요청 제어

- 기준: draft PR [#3](https://github.com/maskelog/Daegu_bus_flutter_app/pull/3)의 `1b5f8cf..d308564`(8커밋). 마지막 커밋의 [기존 CI](https://github.com/maskelog/Daegu_bus_flutter_app/actions/runs/49089029543)는 성공했다. [#2](https://github.com/maskelog/Daegu_bus_flutter_app/pull/2)는 이미 main에 병합된 정류장→홈·알림 사전진동 변경이다.
- 홈 도착 목록에서 선택한 노선·정류장으로 들어가고 당시 도착 차량은 BIS의 차량 고유번호와 실제 방향으로 식별한다. 정류장을 바꾼 뒤 늦게 온 도착 응답을 버린다. 같은 이름의 정류장·모순된 구간을 임의로 선택하지 않는다.
- 앱에서 대구 Accubus 직접 조회를 유지하되 상세 동시 요청·실패 재시도·오래된 움직임 재생을 줄였다. 운행 없음·지연/실패·배치 불가능을 구분하고 야간·확대 글씨에서 운행 상태와 관측 시각을 읽기 쉽게 했다.
- 홈/잠금/화면 꺼짐/종료 시 초정밀 세션을 끝내고, 복귀 후에는 사용자 조작 전에 재개하지 않는다. 승차·하차 알림 및 배포 설정은 바꾸지 않았다.
- 모의 요청: 정상 9대·첫 1분 110회(기존과 동일), 최대 동시 상세 40→4, 중지 후 늦은 목록으로 파생된 상세 40→0. 전체 단말 합산 제한을 뜻하지 않는다. 이번 클라우드에서는 Accubus DNS 해석이 되지 않아 운영 위치를 재확인하지 못했다. 기존 304 실기기 기록과 이번 자동 검증은 구분한다. [검증 명령과 데이터 경로](topics/precision-bus.md)

## 2026-12-18: 대구시 버스 서버 인증서 교체(GlobalSign Root R46) 대응

- 증상: S9+(Android 10)에서 도착 정보 없음, 노선 정류장 0개, 초정밀 조회 실패. 네이티브는 `Trust anchor for certification path not found`, Dart는 `CERTIFICATE_VERIFY_FAILED`.
- 원인: businfo·accubus 서버 인증서가 `GlobalSign GCC R46 DV TLS CA 2025` → `GlobalSign Root R46` 체인으로 교체됨(발급 2026-12-16). Android 10 기기에는 R46 루트가 없다. 앱 변경과 무관: PR #3 이전 커밋(1b5f8cf) 빌드와 Codex 빌드(pr4precision)도 같은 기기에서 같은 오류로 실패함을 확인했다.
- 수정: `res/raw/globalsign_root_r46.pem` + network_security_config에서 두 대구 서버만 R46 루트를 추가 신뢰(기기 루트 유지). Dart는 `lib/utils/daegu_tls.dart`의 SecurityContext를 accubus·DioClient·노선 상세 직접 조회에 적용. accubus가 잘못 보내는 중간 인증서 문제 때문에 R46 중간 인증서도 포함하고, 예전 R3 2020 중간 인증서도 남겼다. 검증은 끄지 않는다.
- 확인: 기기 루트 없이 번들 인증서만으로 두 서버 HTTP 200. S9+에서 도착 정보 표시, 304번 정류장 112개, 초정밀 "목록 2대 · 지도 11대", 지도 "초정밀 위치 12/13대 확인", 인증서 오류 0건. flutter test 166개 통과.

## 2026-12-18 (2차): 노선·방향이 바뀐 차량을 초정밀 조회 실패로 세지 않음

- 증상: S25 Ultra(Android 17)에서 304번 초정밀이 계속 "위치 N대 표시 · 일부 갱신 실패".
- 원인: 동시 상세 조회 4개 제한(PR #4)과는 무관했다. PC에서 같은 방식(4개 동시)으로 11대를 3회 조회하니 모두 HTTP 200, 최대 0.12초였다. 2240번이 목록에서는 방향 1, 상세에서는 방향 0으로 와서(종점 회차 직후로 추정) 불일치 차량으로 빠지면서 실패로도 집계됐다.
- 수정: 노선·방향만 바뀐 차량은 표시에서만 빼고 실패로 세지 않는다. 상세가 다른 차량(crfId)을 돌려준 경우만 실패로 센다. 기존 테스트의 기대값을 바꿨고, 수정 전 코드에서 실패함을 확인했다.

## 2026-12-19: 1.0.4+74 — 초정밀 버스·하차 알람·출퇴근 기능 포함 AAB

- 증상: 사용자가 Play 내부 테스트에 +73을 올려 S25 Ultra를 업데이트했는데 초정밀 버스가 없었다.
- 원인: 초정밀(accubus) 기능은 `codex/android-quality-refactor`에만 있었고 main에 병합된 적이 없다. 72·73은 main 기준이라 처음부터 빠져 있었다.
  S25에 있던 초정밀 앱은 별도 패키지(`com.devground.daegubus.precision`, 12-18 직접 설치)다.
- 수정: refactor 브랜치(하차 알람 PR #3, 초정밀 PR #4, R46·방향 불일치 PR #5 포함)를 병합했다. 충돌 해결 내용은 병합 커밋 메시지에 적었다.
  일반 위치 대체 경로(`precision_bus_positions.dart`)도 realtime/pos의 TM 좌표를 `bus_positions.dart`로 변환한다.
- 버전: 73은 Play에 업로드됐으므로 `1.0.4+74`.
- 산출물: `build/app/outputs/bundle/release/daegu-bus-1.0.4-74.aab`, 59,938,309바이트.
  - 번들 manifest `versionCode=74`, `AlightingAlarmService`·`FOREGROUND_SERVICE_LOCATION` 포함.
  - 번들 정류장 DB `user_version` 5, 5,303행. R8 mapping과 3개 ABI native debug symbols 포함.
  - 서명 `jar verified`, 인증서 SHA-256 72·73과 동일.
  - SHA-256: `2edaf8369f5363a073d97402043e3f3da5836c060a644580b9953fbfcb32b2d3`.
- 확인: flutter test 183개 통과, analyze 0건, Node 테스트 18개 통과. 실기기 검증과 Play 업로드는 하지 않았다.
- Play 업로드 시: 위치 포그라운드 서비스(`foregroundServiceType="location"`)가 새로 들어가므로 Play Console
  앱 콘텐츠의 포그라운드 서비스 권한 신고(용도 설명·시연 영상)가 필요할 수 있다.

## 2026-12-20: 1.0.4+74 Play 내부 테스트 실기기 검증 (S25 Ultra, Android 17)

- 사용자가 +74를 Play 내부 테스트에 올렸다. S25 Ultra에 Play 스토어로 1.0.4(74)가 설치됐다(즐겨찾기 유지).
- 확인:
  - 홈의 출퇴근 섹션, 즐겨찾기 623·304, 근처 정류장 도착 정보가 표시된다.
  - 홈 → 정류장 → "이 정류장 주변 버스 위치" → 304: 선택한 도착 차량(2268, 19km/h)이 정류장 사이에 표시된다.
  - 노선도 초정밀: "목록 3대 · 지도 8대". 지도에서 초정밀 차량 마커(2268)가 신천대로 도로 위에 보이고 "초정밀 위치 8/9대 확인 · 선택 차량 1대"로 표시된다.
  - 화면 잠금 뒤 초정밀이 꺼지고(설계대로), 스위치로 다시 켜진다.
  - 정류장 DB: 출발·도착 찾기(로컬 DB 검색)에서 "마위지"로 새 정류장 3600125200·3600148400이 나온다. v5 DB로 교체됐다.
  - 하차 알람: 304 텍스빌 300m로 켜면 `AlightingAlarmService`가 위치 FGS(type 0x8)로 시작되고 진행 카드("2.9km 남았어요")가 보인다. 끄면 서비스와 알림이 정리된다.
  - 크래시·ANR 0건.
- 발견한 버그: 화면을 깨운 직후 앱을 열고 홈에서 623 초정밀로 들어가자 스위치가 꺼진 채 눌러도 켜지지 않았다.
  앱을 홈으로 보냈다가 돌아오면 켜졌다. Flutter 수명 주기 값이 resumed가 아닌 채 남아 `_togglePrecision`이 바로 반환한 것으로 본다.
  사용자 조작이면 보임 상태로 간주하도록 고쳤다(ca0fc3d, 회귀 테스트 추가). 재현 순서는 정확히 다시 만들지 못했다.
- 홈 검색창은 서버 검색이라 정류장 번호(예: 00636)로는 결과가 없다. 기존 동작이다.

## 2026-12-20: Play 업로드용 1.0.4+75 AAB 생성

- 74에 초정밀 스위치 수정(ca0fc3d)을 더했다. 74는 Play에 업로드됐으므로 `1.0.4+75`.
- 산출물: `build/app/outputs/bundle/release/daegu-bus-1.0.4-75.aab`, 59,938,181바이트.
  - 번들 manifest `versionCode=75`. R8 mapping과 3개 ABI native debug symbols 포함.
  - 서명 `jar verified`, 인증서 SHA-256 72~74와 동일.
  - SHA-256: `49c311f2f4d71767bb20d8602ac530bb31e8590d2a37489cf41beda69d07f595`.
- flutter test 184개 통과, analyze 0건. Play 업로드는 하지 않았다.

## 2026-12-20: 홈 정류장 카드 도착 행 정리, 1.0.4+75 AAB 다시 생성

- 요청: "이 정류장 주변 버스 위치" 버튼이 행마다 한 줄을 차지하고 뜻이 바로 드러나지 않았다.
  - 첫 시도(행 안 "위치" 칩·아이콘 버튼)는 아이콘이 세 개가 돼 복잡하다는 의견에 따라 되돌렸다.
  - 최종: 첫 버스의 "N 개소전" 글자를 파란 링크(⌖ N 개소전 ›)로 바꿔 누르면 선택 정류장 기준 노선도(초정밀)가 열린다.
    툴팁·접근성 이름은 "N번 버스 위치 보기". "운행 종료"로 보이는 행에는 링크를 두지 않는다.
- 정류장 카드 제목에 이름이 있으므로 버스 행의 정류장 이름 줄을 뺐다(즐겨찾기 버스 목록은 유지).
- 노선도의 "선택한 정류장" 칩이 밝은 테마에서 흰 글자로 보이지 않던 문제를 색을 직접 지정해 고쳤다.
- 에뮬레이터(Android 16, 밝은 테마)에서 화면과 링크 이동을 확인했다. flutter test 184개 통과, analyze 0건.
- 앞서 만든 75 AAB는 업로드하지 않았다(사용자 확인). 같은 `1.0.4+75`로 다시 생성했다.
  - 산출물: `build/app/outputs/bundle/release/daegu-bus-1.0.4-75.aab`, 59,941,011바이트, `versionCode=75`.
  - 서명 `jar verified`, 인증서 SHA-256 72~74와 동일. R8 mapping과 3개 ABI native debug symbols 포함.
  - SHA-256: `e0108cd491bff2742ac2dd3ef454a6f6277733f0b4a374fab427fe5137462b31`.

## 2026-12-21: Play 75가 처음 빌드였음을 확인, 1.0.4+76 AAB 생성

- S25에 Play 내부 테스트로 75가 설치됐다(`installerPackageName=com.android.vending`, 12:48).
  - 즐겨찾기(623·304)는 유지됐다.
  - 홈 정류장 카드가 이전 모양이었다. 버스 행마다 정류장 이름이 있고 "이 정류장 주변 버스 위치" 버튼이 있었다.
  - 설치된 `split_config.arm64_v8a.apk`의 `libapp.so`에 "이 정류장 주변 버스 위치" 문구가 있고 "N번 버스 위치 보기"가 없었다.
    다시 만든 로컬 75와 해시도 달랐다. Play에 올라간 75는 처음 만든 75 AAB다.
- 같은 75에 들어간 초정밀 스위치 수정은 S25에서 확인했다.
  - 623 노선도에서 켜면 "목록 7대 · 지도 23대"였다.
  - 홈으로 나갔다 돌아오면 설계대로 꺼졌고, 다시 켜면 "목록 6대 · 지도 24대"였다.
  - 크래시 기록은 0건이었다.
- 같은 versionCode는 다시 올릴 수 없어 `1.0.4+76`으로 올려 홈 카드 변경을 담았다.
  - 산출물: `build/app/outputs/bundle/release/daegu-bus-1.0.4-76.aab`, 59,941,001바이트, `versionCode=76`.
  - 서명은 `jar verified`이고 인증서 SHA-256은 72~75와 같다. `bus_stops.db`는 v5, 5,303행이다. mapping과 symbols 7개를 포함한다.
  - `libapp.so`에 새 문구 "N번 버스 위치 보기"가 있고 옛 문구는 없다.
  - SHA-256: `e230abad30f65f2073556abfa5ecff449880ac05f3eda772713454df89a8a7c8`.

## 2026-12-21: 1.0.4+76 S25 실기기 확인

- Play 내부 테스트에서 76이 설치됐다(`installerPackageName=com.android.vending`, 13:32).
  - 설치된 `libapp.so`가 로컬 76 AAB와 같았다(SHA-256 앞자리 `fcb7ee6f`).
- 즐겨찾기(623·304)는 유지됐다.
- 홈 정류장 카드(새동네아파트앞, 어두운 테마):
  - 버스 행에 정류장 이름이 없다.
  - 첫 버스 "N 개소전"이 "⌖ N 개소전 ›" 링크로 보인다.
  - 즐겨찾기 버스 목록에는 정류장 이름이 그대로 있다.
- 304의 "9 개소전"을 누르면 304 노선도가 "선택한 정류장 · 새동네아파트앞" 위치로 열린다.
  - 초정밀 차량(2237)이 바로 표시됐다. 칩 글자는 어두운 테마에서도 잘 읽힌다.
- 지도에서 "초정밀 위치 12/13대 확인", "새동네아파트앞 · 선택 차량 1대"가 나왔다.
- 크래시 기록은 0건이었다.

## 2026-12-24: 노선 즐겨찾기, 노선도 방향별 정리, 1.0.4+77

- PR #8(1.0.4+76)을 main에 병합했다(ae372ce).
- 요청: 노선도에 즐겨찾기를 두고 내 위치 근처 정류장을 확인, 버스 방향별 정리.
- 노선도 탭의 빈 화면을 노선 즐겨찾기로 바꿨다. 방향별 가까운 정류장·거리·다음 버스를 보여 준다.
- 원인 발견: BIS `seq`는 방향마다 1부터 다시 시작하는데 네이티브와 Flutter 모두 `seq`만으로 정렬했다.
  623은 이웃 정류장 138쌍 중 136쌍에서 방향이 바뀌었다. 이 때문에
  - 노선도 목록에 두 방향이 번갈아 나왔고,
  - 초정밀 차량이 목록에 거의 놓이지 못했으며(623 "목록 7대 · 지도 23대", 304 "목록 3대 · 지도 8대"),
  - 출발·도착 찾기가 반대 방향 정류장으로 이어질 수 있었고, 하차 알람의 이전 정류장에 반대 방향이 섞였다.
- 방향 → 순번으로 정렬하고 위 계산을 모두 방향 안으로 제한했다. 에뮬레이터에서 304가 "목록 9대 · 지도 10대"가 됐다.
- 네이티브가 노선 정류장 좌표를 0으로 넘기던 것을 고쳐, 노선 지도에 정류장 순번 핀이 나온다.
- 밝은 테마의 칩 글자(지도 "초정밀 위치 N대 확인")와 검색 결과 노선 종류가 흰색이던 문제를 고쳤다.
- 버스 상세에 방향 코드가 "→ 0"으로 나오던 문제를 고쳤다.
- 이전 버전에서 저장한 출퇴근길은 방향 검사가 부정확했을 수 있다. 이상하면 다시 저장하면 된다.
- `1.0.4+77` 서명·난독화 AAB를 `feat/route-favorites`(150ced8)에서 생성했다.
  - 산출물: `build/app/outputs/bundle/release/daegu-bus-1.0.4-77.aab`, 60,051,517바이트, `versionCode=77`.
  - 서명 `jar verified`, 인증서 SHA-256은 72~76과 같다. `bus_stops.db` v5 5,303행, mapping과 symbols 7개 포함.
  - SHA-256: `108a88729f02b93bccfb1fde77e919a8b646b8f4c7e5de848c54680ada4b75c0`.
  - 에뮬레이터(밝은·어두운 테마)에서 확인했다. Play 업로드와 S25 실기기 확인은 아직 하지 않았다.

## 2026-12-24: 1.0.4+77 S25 확인과 1.0.4+78

- Play 내부 테스트의 77을 S25에서 확인했다(23:01 설치, `libapp.so`가 로컬 77과 같음). 기존 즐겨찾기는 유지됐다.
  - 정상: 방향별 노선도, 노선 지도 정류장 핀, 가까운 정류장과 거리(실제 GPS), 상세 창, 백그라운드 복귀 뒤 초정밀 다시 켜기,
    하차 알람 시작·끄기(이전 정류장이 같은 방향만 나옴). 304 초정밀은 "목록 6대 · 지도 7대". 크래시 기록 0건.
  - 문제 1: 검색으로 연 노선도에서 별을 누르고 돌아오면 노선도 탭이 최대 1분 동안 빈 화면이었다.
    `FavoriteRouteStore.changes`로 저장 즉시 알리게 했다.
  - 문제 2: 하차 알람 진행 카드에서 긴 정류장 이름이 옆 이름과 겹쳤다. 이름 칸을 같은 폭으로 나눴다.
  - 문제 3: 삼성 글꼴에서 "↔"가 이모지로 나왔다. "⇄"로 바꿨다.
- 77은 이미 업로드돼 versionCode를 다시 쓸 수 없으므로 `1.0.4+78`로 올렸다. 프로덕션에는 78을 낸다.
- 78 AAB를 만들고 서명, versionCode 78, 정류장 DB(v5, 5,303행), 매핑·심볼 7개를 확인했다. Flutter 테스트 198개 통과.
  에뮬레이터(밝은 테마)에서 문제 1~3이 고쳐진 것을 봤다. S25에서는 업로드 뒤 확인한다.

## 2026-12-25: 1.0.4+78 S25 확인

- Play 내부 테스트의 78을 S25에서 확인했다(10:17 설치, `libapp.so`가 로컬 78과 같음, 어두운 테마).
  - 77의 문제 1~3이 모두 고쳐졌다: 검색에서 별을 누르고 돌아오면 바로 보이고, 하차 알람 카드 이름이 겹치지 않고, 화살표가 글자로 나온다.
  - 기존 버스 즐겨찾기 유지, 상세 창, 지도 정류장 핀, 하차 알람 시작·끄기 정상. 304 초정밀 "목록 6대 · 지도 8대", 지도 9/10대.
  - 앱을 나갔다 오면 초정밀이 꺼지고(설계대로) 스위치로 다시 켜진다. 이 앱의 크래시·ANR 기록은 0건.
  - 확인하지 않은 것: 실제 승차 중 하차 알람 울림, S25 밝은 테마.

## 2026-12-26: Play 스토어 스크린샷과 설명문 제작 (1.0.4+78)

- `main`의 78을 디버그 빌드해 `daegubus-api36` 에뮬레이터에 덮어 설치하고, 위치를 대구역으로 두고 캡처했다.
  스토어 이미지 7장과 한국어 등록정보를 `distribution/play_store/`에 추가했다.
- 화면에서 확인: 401번 하차 카드가 대구역앞 → 경상감영공원앞 → 약령시앞 → 반월당역 순서로 나오고,
  대구역앞 → 반월당역이 "3정거장 이동"으로 나온다(69에서는 6정거장으로 잘못 나왔다).
- 지도 탭은 로컬에 `KAKAO_JS_API_KEY`가 없어 캡처하지 않았다.
- 발견(미수정): 출발·도착 찾기의 즐겨찾기 정류장 거리가 현재 위치가 아니라 저장 당시 값으로 나온다
  (대구역에서 약 1.4km인 반월당역이 241m로 표시됨).
- 이미지 7장은 AI 라벨을 지정해 Play Console 검토에 제출했다(승인 전). 새 설명문은 올리지 않았다.

## 2026-12-26: 부팅 직후 제한된 포그라운드 서비스 유형 제거 (1.0.4+79)

- Play Console 프로덕션 78의 "확인 필요 문제 1개": BOOT_COMPLETED 수신자가 제한된 포그라운드 서비스 유형을 시작한다는 경고.
  지목 위치는 `StationTrackingService`, `BusAlertService.onStartCommand`, 난독화된 `y2.i.b`(매핑이 없어 확인하지 못함).
- 원인: `BootReceiver`가 다시 예약한 자동 알람이 곧바로 울리면 `AlarmReceiver`가 `BusAlertService`를 시작한다.
  이 서비스는 API 29~35에서 `dataSync`를 썼다. Android 15는 부팅에서 이어진 `dataSync` 시작을 막는다.
- 수정: 두 추적 서비스를 `specialUse`로 통일하고 `dataSync` 선언·권한을 없앴다. 시작 코드는 `startTrackingForeground()` 하나로 모았다.
- 검증: 디버그 빌드, Kotlin 단위 테스트, `flutter analyze`, Flutter 테스트 199개 통과. 병합 매니페스트에 `dataSync` 없음.
  API 36 에뮬레이터를 재부팅해 5분 안에 울릴 알람이 `types=0x40000000`(specialUse)으로 시작되는 것을 확인했다.
- 확인하지 않은 것: Android 15(API 35)와 13 이하 기기, Play Console 경고 해소(새 번들을 올려야 다시 검사됨).

## 2026-12-26: 1.0.4+79 내부 테스트 출시와 스토어 이미지 공개

- `main`(db3017c)에서 79 AAB를 `build_release.ps1`과 같은 인자로 만들었다. 서명 키는 이 worktree에 복사하지 않고
  메인 폴더의 `key.properties`, keystore, `.env.json`을 빌드 프로세스에만 넘겼다.
  - 산출물: `daegu-bus-1.0.4-79.aab`, 60,053,357바이트, `versionCode=79`. `jar verified`, 인증서 SHA-256은 72와 같다.
  - 번들 매니페스트에 `dataSync`와 `FOREGROUND_SERVICE_DATA_SYNC`가 없다. `bus_stops.db` v5, 5,303행. mapping과 symbols 6개 포함.
  - 79 매핑에서 `y2.i`는 `BusAlertService`의 람다다. 78도 같은 이름인지는 확인하지 못했다.
- 사용자가 AAB를 올려 내부 테스트에 출시했다(20:07). 앱 콘텐츠에 새로 요구된 신고는 없다.
- 스토어 휴대전화 스크린샷 7장이 승인돼 공개된 것을 스토어 페이지에서 확인했다. 앱 설명문은 바꾸지 않았다.
- Galaxy S9+(Android 10)에서 확인했다. 설치본이 디버그 서명이라, 같은 AAB에서 bundletool로 뽑은 universal APK를
  로컬 디버그 키로 서명해 72에서 데이터를 유지한 채 업데이트했다. Play에서 받은 설치본을 확인한 것은 아니다.
  - 홈 화면과 실시간 도착 정보가 나왔다. 623번 승차 알람으로 `BusAlertService`가 포그라운드로 시작됐고,
    홈으로 나간 뒤에도 유지되며 12분에서 8분으로 갱신됐다. 알림의 추적 중지로 서비스와 알림이 정리됐다.
  - 20:20 자동 알람은 앱 프로세스가 없고 화면이 꺼진 상태에서 20:15:00에 `BusAlertService`를 포그라운드로 시작했다.
    20:15:22에 사용자가 중지했고, 재발화 없이 다음 날 20:15로 예약됐다. 확인 후 테스트 알람을 지웠다.
  - 음성 알림을 끈 출근 알람은 `BusAlertAlarmSoundPlayer`가 알람음을 최대 60초 반복 재생한다(`useTTS=false` 분기, 2026-02부터의 동작).
    알람 스트림 볼륨이 0이면 70%로 올린다. 편집 화면에는 이 안내가 없어 무음으로 오해하기 쉽다.
- 확인하지 않은 것: Android 15 이상 실기기에서의 79, S9+ 재부팅 후 자동 알람. 프로덕션은 78이 20% 단계적 출시 중이다.

## 2026-12-26: 자동 알람 무음 선택지와 1.0.4+80

- 증상: 음성 알림을 끈 자동 알람이 무음이 아니라 알람음을 반복 재생했고, 화면에 안내가 없었다.
- 수정: 편집 화면의 음성 알림 스위치를 음성 안내/알람음/무음 선택으로 바꿨다. 무음은 `silent` 값으로 저장하고
  예약, 재부팅 재등록, 다음 회차, `TrackingInfo`까지 전달한다. 음성, 시작 알람음, 도착 임박 진동을 모두 막는다.
  기존 알람은 음성을 켰으면 음성 안내, 껐으면 알람음으로 이어진다. 알람 목록에는 "출근 (무음)"처럼 표시한다.
- 검증: Flutter 테스트 203개와 Kotlin 단위 테스트 통과, analyze 0건.
  S9+(Android 10)에 80 AAB에서 뽑은 APK를 디버그 키로 서명해 설치했다. 401번 무음 알람이 설정 시각 이후 "곧 도착"과
  5분에서 "곧 도착"으로 바뀌는 구간을 지나는 동안 앱의 소리·음성 재생 로그와 진동 기록이 없었고 알림은 갱신됐다.
- 산출물: `daegu-bus-1.0.4-80.aab`, 60,068,551바이트. `jar verified`, 인증서는 79와 같다. dataSync 없음.
- 확인하지 않은 것: 재부팅 뒤 무음 유지(코드와 저장 경로만 확인), Android 15 이상 실기기.
- 남은 점: 알람음을 골라도 전역 음성 설정이 켜져 있으면 도착 때 음성이 나온다(기존 동작).

## 2026-12-26: 1.0.4+80 내부 테스트 출시와 S25 Ultra 확인

- Play Console: 80이 내부 테스터에게 제공됨(게시 21:56, 버전 코드 80).
- S25 Ultra(Android 17)에 Play로 설치된 80(`installer=com.android.vending`)에서 410번 무음 알람을 22:30으로 만들었다.
  앱 프로세스를 종료한 상태에서 22:25:00에 스스로 시작했고, 포그라운드 유형은 `specialUse`였다.
- 22:32까지 알림이 3개소 전, 2개소 전, "곧 도착"으로 갱신됐다. 앱의 소리 재생과 진동 기록은 없었다
  (음성 엔진 연결 로그만 있음). 다음 회차는 다음 날 22:25로 예약됐다. 테스트 알람은 삭제했다.
- 확인하지 않은 것: 재부팅 뒤 자동 알람과 무음 유지.

## 2026-12-26: 1.0.4+80 재부팅 뒤 무음 자동 알람 확인

- S25 Ultra(Android 17, Play 설치본)에 304번 무음 알람(23:00)을 만들고 재부팅했다. 앱은 열지 않았다.
- 부팅 약 2분 뒤인 22:52:24에 `BootReceiver`가 실행돼 22:55 예약을 복원했다. 부팅 직후에는 예약이 없는 것이 정상이며,
  그 사이에 시작 시각이 지나는 경우는 확인하지 않았다.
- 22:55에 `specialUse` 포그라운드로 추적을 시작했고, 23:00 이후까지 "곧 도착"을 포함해 알림만 갱신됐다.
  알람 볼륨이 켜져 있었지만 소리 재생과 진동 기록은 없었다. 테스트 알람은 삭제했다.

## 2026-12-26: 자동 알람 진동 선택지와 1.0.4+81

- 알림 소리에 "진동"을 더했다(음성 안내/알람음/진동/무음). 소리 없이 추적 시작 때 짧게 두 번, 도착 임박 때 길게 세 번 진동한다.
  `silent=true, vibrate=true`로 저장하고 무음과 같은 경로(예약, 재부팅 재등록, 다음 회차, `TrackingInfo`)로 전달한다.
- 반복 진동을 막으려고 도착 진동은 버스 한 대당 한 번만 울린다. 3분과 4분을 오가도 다시 울리지 않고, 5분 이상이 되면 다음 버스로 본다.
- 검증: Flutter 테스트 204개와 Kotlin 단위 테스트 통과, analyze 0건. 81 AAB에서 뽑은 APK를 Android 16 가상 기기에 설치했다.
  650번 알람은 23:15:00에 예약대로 시작해 한 번 진동했다. 급행5번은 시작 진동 4초 뒤 도착 임박 진동이 한 번 울렸고,
  이후 약 3분 동안 다시 울리지 않았다. 소리 재생 기록은 없었다.
- 확인하지 않은 것: 실기기에서 느끼는 세기, 벨소리 무음·방해 금지 상태의 진동, 진동 알람의 재부팅 뒤 유지, 다음 버스 진동(단위 테스트만).
- 발견한 문제(수정 안 함): 운행 정보가 없는 노선을 추적하면 알림 제목이 "곧 도착"으로 표시된다. 80 이전부터 있던 동작이다.

## 2026-12-27: "곧 도착" 오표시와 추적 중지 뒤 알람 누락 수정, 1.0.4+81 다시 빌드

- 증상과 원인(문구): 남은 시간을 모르는 값(-1, 버스 없음)을 0분과 함께 처리해 알림이 "곧 도착"으로 나왔다. 급행·직행은
  13분이 남아도 한 정류장 전이라는 이유로 "곧 도착"이 됐고, 진동 알람의 도착 진동도 이때 울렸다.
- 수정(문구): `LiveUpdateText`로 모아 "도착 정보 확인 중", "도착 정보 없음", "출발 예정"을 구분했다. 한 정류장 전이라도
  5분 이상 남으면 남은 시간을 보여주고 도착 진동을 미룬다. "기점출발예정" 버스는 임박에서 제외했다.
- 증상과 원인(알람 누락): 추적 중지 뒤 `pendingAutoAlarms`에 노선이 남아, 앱이 살아 있으면 같은 노선의 다음 자동 알람이
  무시되고 포그라운드 시작 시간 초과로 앱이 종료됐다(1.0.3+59부터). 추적 등록이 끝나면 바로 지우도록 고쳤다.
- 검증: Kotlin 단위 테스트 34개 통과. Flutter 204개와 analyze 0건은 첫 수정 뒤 실행했고, 이후 Dart 변경은 없다.
  Android 16 가상 기기에서 인터넷을 끊고 시작한 직행2 알람이 "도착 정보 없음"으로 나왔고 도착 진동은 없었다. 복구 뒤
  4분에서 도착 진동이 한 번 울렸다. 추적 중지 뒤 같은 프로세스에서 같은 노선의 다음 알람이 정상으로 시작됐다.
- 확인하지 않은 것: 실기기. "출발 예정", "도착 정보 확인 중", 한 정류장 전 13분 표시는 단위 테스트만.
- 발견한 문제(수정 안 함): 승차 알람을 켜면 첫 조회 전 약 1초 동안 기본값인 "5분 후 도착"이 보인다.

## 2026-12-27: 1.0.4+81 S25 Ultra 확인, 추적 중지 직후 강제 종료 수정, 1.0.4+82

- S25 Ultra(Android 17, Play 설치본 81, 벨소리 진동 모드)에서 직행2 진동 알람을 확인했다. 예약대로 시작했고, 한 정류장 전에도
  "8분/6분/5분/13분 후 도착", 기점 대기 때 "출발 예정"으로 나왔다. 도착 진동은 "곧 도착"으로 바뀔 때 한 번 울렸다.
- 사용자가 도착 진동(2.7초)을 느끼지 못했고, 손에 쥐었을 때는 진동을 느꼈다. 세기 요청은 다른 앱의 알람과 같은 기본값이어서
  길이를 늘렸다. 길게 세 번씩 세 묶음(약 10초) 울리고 "추적 중지"를 누르면 바로 멈춘다.
- 증상(강제 종료): 추적을 중지하고 약 1초 뒤 같은 알람이 다시 시작되려다 거부됐고, 시스템이 앱을 응답 없음으로 종료했다.
- 원인: 목록 새로 고침이 알람 5분 전부터 같은 회차를 3초 뒤로 다시 예약했다. 또 중지 직후 시작을 거부하는 경로가
  `startForeground()`를 부르지 않았다.
- 수정: 이미 시작한 회차는 다음 회차로 예약한다(`StartedOccurrenceStore`). 추적 없이 끝나는 경로는 `acknowledgeForegroundStart()`로 응답한다.
- 검증: Kotlin 단위 테스트 35개, Flutter 테스트 204개 통과, analyze 0건. Android 16 가상 기기에서 중지 직후 시작 요청을 보내
  거부된 뒤 42초가 지나도 앱이 종료되지 않았다. 알람 5분 안에 앱을 다시 열어도 추적이 되살아나지 않고 다음 날로 예약됐다.
  중지하면 울리던 도착 진동이 4.2초에서 멈췄고, 이후 같은 노선이 정상으로 다시 시작됐다.
- 확인하지 않은 것: 82의 실기기 동작과 늘린 진동을 끝까지 울렸을 때의 체감, 진동 알람의 재부팅 뒤 유지, 방해 금지 상태.
- 산출물: `daegu-bus-1.0.4-82.aab`, 60,073,834바이트. `jar verified`, 인증서는 81과 같다. dataSync 없음. 업로드 전.

## 2026-12-27: 1.0.4+82 S25 Ultra 확인

- S25 Ultra(Android 17, Play 설치본 82, 벨소리 진동 모드)에서 501번 진동 알람으로 확인했다.
- 12:05 시작 뒤 12:05:50에 "추적 중지"를 눌렀다. 앱을 켜 둔 상태로 목록이 12:06:56과 12:08:56에 새로 고쳐졌지만
  두 번 모두 다음 날로 예약됐고, 추적이 되살아나거나 앱이 종료되지 않았다.
- 같은 프로세스에서 같은 노선 알람을 12:20으로 바꾸자 12:15:00에 정상으로 시작했다.
- 도착 진동은 6~3정류장 전에는 울리지 않고 2정류장 전(12:22:07)에 10.0초 동안 한 번 울렸다. 사용자가 길게 잘 느껴진다고 확인했다.
- 방해 금지("알람" 예외 허용)를 켠 상태에서 급행3번 알람을 확인했다. 12:30:00에 시작 진동, 2정류장 전인 12:32:35에
  도착 진동이 10.0초 울렸다. 시험 뒤 방해 금지를 끄고 테스트 알람을 지웠다.
- 확인하지 않은 것: 진동 알람의 재부팅 뒤 유지, 방해 금지에서 "알람" 예외를 뺀 상태, 실기기에서 중지 직후 3초 안에 시작이 거부되는 경우(가상 기기에서만 확인).
- 남은 점: 추적을 중지한 뒤 그 알람의 설정 시각 전에 자동 알람을 추가하거나 고치면, 예약을 모두 다시 하면서 시작 기록도
  지워져 중지한 알람이 다시 시작될 수 있다(코드로만 확인).
