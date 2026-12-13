# 지도: 대구시 차량 일부 조회와 정기 위치 레이어

## 선택한 노선 초정밀 위치 (accubus 직접 조회, 기본 켜짐)

- **노선도 → 노선 선택**: 정류장 목록 위 "초정밀 버스 위치" 스위치(기본 켜짐). 차량이 정류장 사이
  해당 위치에 보라색 행(차량번호 · 속도 또는 정차 중 · 다음 정류장까지 거리 · N초 전)으로 들어간다.
- **노선도 → 지도 버튼**: 같은 노선 차량만 보라색 마커(차량번호 라벨)로 표시하고, 이때 일반 위치 마커는 숨긴다.
- 출처: `https://accubus.daegu.go.kr:8095/dbms_web_api` (시 웹과 같은 공개 응답, 프록시 없음).
  - `GET /realtime/pos/{routeId}`: 노선 운행 차량 목록, 30초마다(최대 40대).
  - `GET /realtime/vhcPos/{crfId}?posNo=&linkId=&linkSeq=&vertexSeq=`: 차량별 위치, 5초마다.
    직전 응답의 마지막 꼭짓점을 커서로 보내 그 뒤 지나간 도로 좌표(약 1m 간격)를 받는다.
- 화면이 보일 때(앱 포그라운드, 노선도 탭 선택, 지도가 덮지 않음)만 조회한다.
- GPS 시각이 90초보다 오래되었거나 60초 넘게 미래인 차량은 버린다.
- 지도 애니메이션(`assets/kakao_map.html` `setPrecisionBuses`): 받은 도로 좌표를 대기열에 쌓고,
  다음 응답 예상 시점(주기 × 1.3)까지 남은 좌표를 소진하는 속도로 따라 이동한다. 경로 없이 멀리 튄 경우만 즉시 옮긴다.
- TLS: 서버가 체인에 코드 서명용 중간 인증서를 잘못 보내 Android 앱에서 `CERTIFICATE_VERIFY_FAILED`.
  실제 발급자 GlobalSign GCC R3 DV TLS CA 2020(2029-03-18 만료)을 이 클라이언트 신뢰 목록에만 추가한다.
  검증·호스트 이름 확인은 끄지 않는다. 인증서 교체 시 `accubus_service.dart` 상수를 갱신한다.
- 기본 curl UA는 HTTP 400을 받는다. 앱은 `DaeguBusApp` UA를 쓴다.
- 코드: `lib/services/accubus_service.dart`, `lib/utils/precision_bus_placement.dart`,
  `lib/widgets/precision_bus_row.dart`, `route_map_screen.dart`, `map_screen.dart`. 테스트 `test/accubus_service_test.dart`.


## 623번 수동 조회 (기본 꺼짐)

- **홈 → 정류장 → 623번 도착 행 → 초정밀**: 방향별 행이 여러 개여도 검증한 노선 ID가
  일치할 때 버튼을 하나만 표시한다. 누르면 받은 위치로 내부 지도를 바로 열며, 이 화면은
  별도 차량 재조회, 정류장 자동 검색 또는 휴대폰 GPS 요청 없이 좌표를 표시한다.
- **노선 상세 → 지도 → 대구 초정밀 · 일부 조회**: 기존 일반 지도에 일부 위치를 함께 표시한다.

두 진입점 모두 시 웹 지도에서 사용하는 위치 응답을
서버가 한 번 읽어 보라색 마커로 표시한다. 앱에서 외부 페이지를 열지 않는다.
이 기능은 공공데이터포털 BIS와 별개이며 문서화된 공개 초정밀 API나 서비스 보장이 아니다.
운영자는 자동 처리·재표시 허용 범위와 배포 서버의 정상 TLS 검증을 확인한 후에만 켠다.
TLS 실패, 응답 형식 변경 또는 위치 없음은 기존 지도 유지로 처리한다.

- 앱: 기존 HTTPS PRECISION_BUS_PROXY_URL의 경로가 /api/precision/positions인 경우에만
  --dart-define=PRECISION_BUS_DAEGU_MANUAL=true 로 버튼을 표시한다.
- 서버: PRECISION_BUS_DAEGU_MANUAL=1. 별도의 POST /api/precision/daegu-sample만
  접근 제어된 HTTPS 프록시로 연결하고 인증/사용량 제한을 적용한다. 앱의 액션 헤더는
  GET 및 브라우저의 우발적 요청을 막기 위한 구분값일 뿐 인증 수단이 아니다.
  앱 기본 지도 갱신, 화면 재개, 대기 종료와 마커 만료는 이 POST를 호출하지 않는다.
- 대상은 623번(3000623002) 하나다. 동시에 누른 요청은 합친다. 한 번에 노선 목록 1회와
  중복을 제거한 최대 2대의 위치만 요청한다. 재시도·리디렉션·외부 페이지 위장 없음.
  서버 한 프로세스 기준 전체 이용자 합산 5분 간격, 한국시간 하루 최대 24건(목록 포함).
  재시작 및 다중 인스턴스를 고려해 앞단에서도 합산 제한을 적용해야 한다.
- 시간은 관측 HHmmss를 한국시간 자정 경계에 맞춰 해석한다. 시각에 날짜가 없으므로
  전날 같은 시각의 데이터를 완전히 감별할 수 없다. 90초 이상 또는 미래 값은 버린다.
  화면에 있는 마커도 관측 후 90초에 만료된다. 보간·추정값이나 차량번호는 쓰지 않는다.
  기존 지도와 일부 조회를 따로 표시하므로 마커 합계는 고유 차량 대수가 아니다.

### 시 웹 지도와 같은 초기 표시점

- [대구시 623번 지도](https://businfo.daegu.go.kr:8095/dbms_web/map?mapMode=0&searchText=623)의
  노선 목록에서 노선·방향·차량 참조를 확인한다. 목록의 시각이나 NGIS 좌표를 쓰지 않는다.
  같은 차량·노선·방향의 상세 응답에서만 관측 시각(gpsTm)을 읽는다.
- 웹은 순서대로 vertexList를 순회한 뒤 마지막 꼭짓점으로 초기 차량 마커를 만든다.
  서버는 해당 점만 사용한다. WGS84 xPos는 경도, yPos는 위도이며 카카오 지도에는
  LatLng(yPos, xPos)로 전달한다. 목록이나 마지막 점이 없거나 유효하지 않으면 표시하지 않는다.
  원시 GPS, 첫 점, 앞선 유효 점으로 대체하지 않는다. 수동 결과의 coordinateSource가
  WEB_LAST_VERTEX가 아니면 앱도 거부하므로 서버를 먼저 업데이트한다.
- 2026-12-13 12:51:42 KST 623번 0방향 한 건(수신 12:51:44.382)의 원시 위·경도
  35.90172, 128.596608과 웹 표시점 35.901882915601036, 128.59657596970234는
  약 18.3m 떨어져 있다. 이 차이는 이전 디버그 빌드의 임의 좌표 두 건과 별개다.
  한 번의 스냅샷으로 시 웹의 이후 애니메이션을 재현하거나 새 위치를 추정하지 않는다.

## 정기 위치: 별도 데이터 원본

수동 조회는 정기 조회에 참여하지 않는다. 일반 GET은 운영자가 설정한 원본 중 한 가지를
선택한다. 대구 파일 → 전국 GNSS → 공공 BIS 정류장 기준 순이다. 모두 없으면 기존 앱
BIS로 돌아간다. 유효한 파일·전국 GNSS는 20초, 그 외는 90초 뒤 재조회한다.
모든 추가 설정은 선택 사항이다. 알람, 승하차 판정 및 휴대폰 위치 처리는 변경하지 않는다.

### 선택: 승인된 운영자 파일

PRECISION_BUS_DAEGU_FILE은 서버 내부의 신뢰하는 절대 경로다. 운영자가 비공개 디렉터리에
일반 파일(0600, 512KiB 이내)을 임시로 쓴 후 같은 볼륨에서 원자적으로 교체한다.
PRECISION_BUS_DAEGU_ROUTES 예: {"3000623002":{"routeNo":"623","moveDirs":["0"]}}.
확인한 방향만 등록한다. 아래는 **실제 차량과 무관한 예시**이며 이 코드가 파일을 만들거나
시 사이트를 주기적으로 읽지 않는다. 날짜 포함 UTC 원 관측 시각과 임시 참조만 사용한다.

    {"source":"DAEGU_ACCUBUS","positions":[{"routeId":"3000623002","moveDir":"0","vehicleRef":"demo-A","observedAt":"2026-12-13T02:27:38Z","xPos":128.6,"yPos":35.87}]}

### 선택: 대구시 공공데이터포털 BIS (초정밀 아님)

[공식 대구 BIS 15139134](https://www.data.go.kr/data/15139134/openapi.do) getPos02
승인 키가 있는 경우에만 Node.js 22.13+의 서버 환경에 다음 세 항목을 별도로 설정한다.

- PRECISION_BUS_BIS_SERVICE_KEY: 대구 BIS 전용 키. 전국 API 키를 전용하지 않는다.
- PRECISION_BUS_BIS_ROUTES: 예 {"3000623002":"623"}. 검증한 노선만 등록한다.
- PRECISION_BUS_BIS_STOPS_DB: android/app/src/main/assets/bus_stops.db의 서버 내부 절대 경로.
  신뢰할 수 있는 사본을 읽기 전용으로 연다. 앱 내부 DB의 station_id(10자리)와 응답의 bsId,
  노선 번호가 일치하는 경우에만 정류장 위치로 표시한다. 응답에 좌표가 있더라도 추정하지
  않는다. fetchedAt은 서버 조회 시각이지 차량 GPS 관측 시각이 아니다.

공공 BIS는 노선별 90초 캐시(실패 포함), 하루 최대 900회/프로세스. 실제 응답 스키마와
조회 한도는 해당 승인 계정으로 배포 전에 확인한다. 테스트는 예시 응답만 사용한다.

## 선택: 전국 GNSS (KLID)

## 데이터 경계

- 원본: [공공데이터포털 15157601](https://www.data.go.kr/data/15157601/openapi.do).
  서버 어댑터는 노선 기본 정보(mst_info)와 실시간 위치(rtm_loc_info)를 사용한다.
- 같은 번호라도 지역·방향이 다를 수 있고 실시간 위치의 rteNo가 비어 있을 수 있다.
  번호만 보고 합치지 않는다. 대구 앱 노선 ID를 같은 지역의 검증된 전국 노선 ID에
  대응시켜야 한다. 실제 응답의 지역과 노선 ID가 일치하는 차량만 통과한다.
- 90초보다 오래된 좌표, 미래 10초 초과 오차, 수집 시각 누락, 위·경도 범위 이상, GNSS가
  아닌 데이터는 제외한다. 90초는 앱에서 정한 상한이지 공급자의 갱신 보장이 아니다.
- 노선도가 보일 때만 조회한다. 앱은 서버로 공개 노선 ID만 보내고, 휴대폰 좌표나 휴무일은
  보내지 않는다. 전국 API 키는 서버 환경 변수에만 둔다.
- 승차 알림의 시간은 기존 대구 BIS 도착 정보로 판단한다. 하차 알림과 탑승 판정은 기존
  휴대폰 GPS/수동 탑승 확인을 유지한다. 차량 좌표만으로 탑승을 추정하거나 자동 발화하지 않는다.

## 전국 API 운영자 설정

1. 공공데이터포털에서 API 활용 신청 후 발급한 키를 **서버 비밀 변수**
   PRECISION_BUS_SERVICE_KEY로 등록한다. 키는 채팅·Git·.env.json 또는 APK에 넣지 않는다.
2. Node.js 20+에서 node scripts/precision_bus_proxy.mjs --probe 2700000000 623 을 실행한다.
   대구 광역 코드는 조회 후보이며, 응답이 없으면 제공 범위 및 지역 필터를 확인한다.
   결과의 기·종점과 노선 ID를 대구 BIS 노선과 대조한다. 위치 결과가 없으면 운행 시간에 다시
   확인한다. 결과는 차량번호나 인증키 대신 후보 노선과 최신 GNSS 차량 수만 출력한다.
3. 서버 비밀·환경 설정에서 PRECISION_BUS_ROUTE_MAP에 JSON으로 검증된 매핑을 지정한다.
   예: {"3000623002":{"stdgCd":"2700000000","routeIds":["검증된_전국_노선ID"],"routeNo":"623"}}.
   이 예의 값은 자리표시자이며 실제 전국 노선 ID로 교체한다. 반대 방향 ID를 넣지 않는다.
4. node scripts/precision_bus_proxy.mjs 로 실행한다. 기본 127.0.0.1:8081이며
   PRECISION_BUS_PORT로 변경할 수 있다. 기존 API 서버의 HTTPS 리버스 프록시에서
   /api/precision/positions 만 노출하고 인입 제한을 둔다.
5. 앱 빌드 시 --dart-define=PRECISION_BUS_PROXY_URL=https://내-서버/api/precision/positions 를
   넘긴다. 릴리스 스크립트는 이미 .env.json의 dart-define을 읽으므로 URL 값만 넣어도 된다.
   URL 미설정 또는 확인된 매핑이 없으면 앱은 이전과 똑같이 대구 BIS를 쓴다.

공급자와 앱 서버 사이에는 지역별 20초 공유 캐시, 동시 요청 합치기, 최대 페이지 수, 1일
호출 상한을 둔다. 상한은 프로세스 단위다. 여러 인스턴스에서 운영할 때는 별도 공유 쿼터가 필요하다.

## 검증

- node --test scripts/precision_bus_proxy.test.mjs scripts/daegu_positions.test.mjs
- flutter test test/precision_bus_positions_test.dart test/daegu_sample_test.dart
- 실제 서비스 승인 후 623번 노선에서 지역·방향·수집 시각·새 좌표를 확인하고, 서버를 종료해
  기존 마커로 전환되는지 확인한다. 실기기 데이터 확인 전에는 알람에 차량 위치를 쓰지 않는다.

### 기기 UI 전용 기록 재생 빌드

실제 앱의 홈 정류장 선택·도착 행·조회 버튼·내부 지도 컴포넌트를 별도 디버그 진입점에서
연결한다. 도착 정보는 예시이고, 위치는 위의 웹 표시점 1건이다. 버스 서버를 호출하지 않는다. 배경지도는
카카오 JS 클라이언트 설정과 네트워크가 필요하다. 일반 앱 진입점에서 예시를 사용하지 않는다.
두 플래그를 모두 명시한 디버그 모드에서만 시작된다. 아래 설정 파일에는 앱에 포함 가능한
클라이언트 설정만 사용하고 서비스 인증키나 서명 키는 절대 포함하지 않는다.

    flutter build apk --debug --target-platform android-arm64 --target=lib/main_precision_fixture.dart --dart-define-from-file=.env.json --dart-define=PRECISION_BUS_DAEGU_MANUAL=true --dart-define=PRECISION_BUS_DEBUG_FIXTURE=true
    flutter test test/home_precision_entry_test.dart
    flutter test --dart-define=PRECISION_BUS_DAEGU_MANUAL=true --dart-define=PRECISION_BUS_DEBUG_FIXTURE=true test/home_precision_entry_test.dart

확인 경로: 홈 · 623번 기록 재생 → 경대교건너 → 623번 초정밀 → 623 · 기록 재생 (실시간 아님).
원래 관측 시각을 표시하고 수신 시점부터 경과 시간을 더해 90초 만료를 재현한다.
실제 운영 연결이나 동일 시각의 움직이는 차량을 실시간으로 대조하는 빌드는 아니다.
