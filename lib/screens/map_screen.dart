import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import '../services/api_service.dart';
import '../services/bus_api_service.dart';
import '../services/accubus_service.dart';
import '../services/precision_bus_positions.dart';
import '../widgets/precision_status.dart';
import '../models/bus_stop.dart';
import '../models/route_station.dart';
import '../models/precision_stop_focus.dart';
import '../models/bus_arrival.dart';
import '../models/bus_info.dart';
import 'map_widgets.dart';
import '../utils/debouncer.dart';
import '../utils/map_station_identity.dart';
import '../widgets/home_search_bar.dart';
import '../widgets/daegu_sample_button.dart';

const String _kakaoJsApiKeyFromDefine = String.fromEnvironment(
  'KAKAO_JS_API_KEY',
  defaultValue: '',
);
const String _kakaoNativeAppKeyFromDefine = String.fromEnvironment(
  'KAKAO_NATIVE_APP_KEY',
  defaultValue: '',
);

bool _looksLikeKakaoJsApiKey(String value) {
  final key = value.trim();
  if (key.isEmpty) return false;
  if (key.toLowerCase().contains('your_')) return false;
  if (key.length < 20) return false;
  return true;
}

class _TimedCacheEntry<T> {
  final T value;
  final DateTime timestamp;

  _TimedCacheEntry(this.value, this.timestamp);

  bool isExpired(Duration ttl) {
    return DateTime.now().difference(timestamp) > ttl;
  }
}

class StationMapActionCard extends StatelessWidget {
  final String stationName;
  final VoidCallback onShowOnHome;
  final VoidCallback onClose;

  const StationMapActionCard({
    super.key,
    required this.stationName,
    required this.onShowOnHome,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Card(
      margin: EdgeInsets.zero,
      elevation: 4,
      color: colorScheme.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        height: 48,
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                label: '$stationName 도착정보 보기',
                button: true,
                excludeSemantics: true,
                child: InkWell(
                  key: const Key('map_show_station_on_home_button'),
                  onTap: onShowOnHome,
                  child: SizedBox(
                    height: 48,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.home_rounded,
                            size: 20,
                            color: colorScheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '도착정보 보기',
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.fade,
                            style: Theme.of(context)
                                .textTheme
                                .labelLarge
                                ?.copyWith(
                                  color: colorScheme.onSurface,
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            VerticalDivider(
              width: 1,
              thickness: 1,
              indent: 10,
              endIndent: 10,
              color: colorScheme.outlineVariant,
            ),
            IconButton(
              constraints: const BoxConstraints.tightFor(
                width: 48,
                height: 48,
              ),
              onPressed: onClose,
              icon: Icon(
                Icons.close_rounded,
                size: 20,
                color: colorScheme.onSurfaceVariant,
              ),
              tooltip: '선택한 정류장 닫기',
            ),
          ],
        ),
      ),
    );
  }
}

class MapScreen extends StatefulWidget {
  final String? routeId;
  final bool precisionEnabled;
  final PrecisionStopFocus? stopFocus;
  final PrecisionBusTracker Function(String routeId)? trackerFactory;

  /// The stop row already fetched this sample; this view must not poll again.
  final BusPositionSnapshot? initialDaeguSample;
  final DateTime Function()? sampleClock;
  final List<RouteStation>? routeStations;
  final List<BusStop>? initialNearbyStations; // 홈화면에서 전달받은 주변 정류장
  final double bottomInset; // 하단 광고+네비게이션 높이 (버튼/축적도 겹침 방지)

  /// 홈 탭에 임베드된 경우 정류장을 홈에서 보여주기 위한 콜백.
  /// null이면 (다른 화면에서 push된 경우) BusStop을 결과로 pop한다.
  final ValueChanged<BusStop>? onShowStationOnHome;

  const MapScreen({
    super.key,
    this.routeId,
    this.precisionEnabled = true,
    this.stopFocus,
    this.trackerFactory,
    this.initialDaeguSample,
    this.sampleClock,
    this.routeStations,
    this.initialNearbyStations,
    this.bottomInset = 0.0,
    this.onShowStationOnHome,
  });

  @override
  State<MapScreen> createState() => _MapScreenState();

  static Future<String>? _kakaoMapHtmlFuture;
  static String? _cachedKakaoMapHtml;
  static String? _cachedKakaoMapKey;

  static Future<void> preloadKakaoMapHtml() async {
    await _loadKakaoMapHtml();
  }

  static Future<String> _loadKakaoMapHtml() {
    final kakaoApiKey = _resolveKakaoApiKey();
    if (kakaoApiKey == null || kakaoApiKey.isEmpty) {
      return Future.error(Exception('KAKAO_JS_API_KEY가 설정되지 않았습니다.'));
    }
    if (!_looksLikeKakaoJsApiKey(kakaoApiKey)) {
      return Future.error(Exception('KAKAO_JS_API_KEY 형식이 유효하지 않습니다.'));
    }

    if (_cachedKakaoMapHtml != null && _cachedKakaoMapKey == kakaoApiKey) {
      return Future.value(_cachedKakaoMapHtml!);
    }

    return _kakaoMapHtmlFuture ??=
        rootBundle.loadString('assets/kakao_map.html').then((htmlTemplate) {
      final html = htmlTemplate.replaceAll('YOUR_KAKAO_API_KEY', kakaoApiKey);
      _cachedKakaoMapHtml = html;
      _cachedKakaoMapKey = kakaoApiKey;
      debugPrint('[kakaoKey] Kakao 지도 HTML 캐시 완료 (${kakaoApiKey.length}자)');
      return html;
    }).whenComplete(() {
      _kakaoMapHtmlFuture = null;
    });
  }

  static String? _resolveKakaoApiKey() {
    final fromDotEnv = dotenv.env['KAKAO_JS_API_KEY']?.trim();
    if (fromDotEnv != null && fromDotEnv.isNotEmpty) {
      if (_looksLikeKakaoJsApiKey(fromDotEnv)) {
        debugPrint('[kakaoKey] source=dotenv');
        return fromDotEnv;
      }
    }

    final fromDartDefine = _kakaoJsApiKeyFromDefine.trim();
    if (_looksLikeKakaoJsApiKey(fromDartDefine)) {
      debugPrint('[kakaoKey] source=--dart-define');
      return fromDartDefine;
    }

    final fromNativeDotEnv = dotenv.env['KAKAO_NATIVE_APP_KEY']?.trim();
    if (_looksLikeKakaoJsApiKey(fromNativeDotEnv ?? '')) {
      debugPrint(
        '⚠️ KAKAO_JS_API_KEY가 없어 KAKAO_NATIVE_APP_KEY로 폴백합니다. '
        'JS 용 키가 있는 경우 KAKAO_JS_API_KEY로 교체하세요.',
      );
      return fromNativeDotEnv;
    }

    final fromNativeDefine = _kakaoNativeAppKeyFromDefine.trim();
    if (_looksLikeKakaoJsApiKey(fromNativeDefine)) {
      debugPrint(
        '⚠️ KAKAO_JS_API_KEY가 없어 KAKAO_NATIVE_APP_KEY(--dart-define)로 폴백합니다.',
      );
      return fromNativeDefine;
    }

    return null;
  }
}

class _MapScreenState extends State<MapScreen>
    with AutomaticKeepAliveClientMixin, WidgetsBindingObserver {
  @override
  bool get wantKeepAlive => true;
  static const double _defaultMapLat = 35.8714;
  static const double _defaultMapLng = 128.6014;
  static const Duration _nearbyCacheTtl = Duration(seconds: 90);
  static const Duration _stationInfoCacheTtl = Duration(seconds: 45);
  static const Duration _stationInfoRefreshGap = Duration(seconds: 8);
  static const int _nearbyCacheLimit = 12;
  static const int _stationInfoCacheLimit = 24;
  static const int _stationIdCacheLimit = 100;

  late WebViewController _webViewController;
  Position? _currentPosition;
  List<BusStop> _nearbyStations = [];
  List<RouteStation> _routeStations = [];
  Timer? _busPositionTimer;
  final _precisionBusPositions = PrecisionBusPositions();

  /// 이 지도에 띄운 노선 하나의 초정밀 차량 (대구시 버스정보 웹의 "초정밀 버스")
  PrecisionBusTracker? _precision;

  /// 처음 차량을 받았을 때 한 번만 차량들이 보이게 지도를 맞춘다.
  bool _precisionFitted = false;

  /// 초정밀 차량이 한 대라도 보이면 기존 BIS 마커 대신 이것만 그린다.
  bool get _precisionActive =>
      _precision != null && _precision!.buses.isNotEmpty;
  bool _busPositionLoading = false;
  late bool _precisionRequested;
  bool _positionSessionEnded = false;
  int _positionEpoch = 0;
  DateTime? _standardNextAt;
  bool get _sampleOnly => widget.initialDaeguSample != null;
  static const _example = kDebugMode &&
      bool.fromEnvironment('PRECISION_BUS_DEBUG_FIXTURE');

  // Only the separately gated debug replay uses a capture-relative clock.
  DateTime get _positionTime => _example && _sampleOnly && widget.sampleClock != null
      ? widget.sampleClock!()
      : DateTime.now();

  String get _manualLabel {
    if (!_example || !_sampleOnly) return '대구 초정밀 · 일부 차량';
    final stamp = _manual.buses.first.observedAt;
    if (stamp == null) return '623 · 기록 재생 (실시간 아님)';
    final kst = stamp.toUtc().add(const Duration(hours: 9));
    final time = kst.toIso8601String().substring(0, 19).replaceAll('T', ' ');
    return '623 · 기록 재생 (실시간 아님)\n$time KST';
  }

  BusPositionSnapshot _standard = BusPositionSnapshot.empty;
  BusPositionSnapshot _manual = BusPositionSnapshot.empty;
  Timer? _expiryTimer;
  Timer? _searchThrottleTimer;
  Timer? _mapLoadTimeout;
  bool _kakaoSdkLoaded = false;
  bool _mapInitRequested = false;
  int _webViewGeneration = 0;
  final Debouncer _mapSearchDebouncer =
      Debouncer(delay: const Duration(milliseconds: 350));
  final Map<String, Future<List<BusStop>>> _nearbyInFlight = {};
  final Map<String, _TimedCacheEntry<List<BusStop>>> _nearbyCache = {};
  final Map<String, Future<List<BusArrival>>> _stationInfoInFlight = {};
  final Map<String, _TimedCacheEntry<List<BusArrival>>> _stationInfoCache = {};
  final Map<String, String?> _stationIdCache = {};
  final Map<String, DateTime> _stationInfoLastRequestedAt = {};
  int _nearbyRequestSequence = 0;
  int _manualNearbyRequestSequence = 0;
  int _manualNearbyRequestPendingId = 0;
  int _stationInfoRequestSequence = 0;
  bool _isLoading = true;
  bool _mapReady = false;
  bool _isAppVisible = true;
  bool _gpsReady = false;
  bool _mapInitialized = false;
  bool _initializedWithFallbackPosition = false;
  bool _hasUserInteractedWithMap = false;
  bool _locationMarkerPlaced = false;
  String? _errorMessage;
  String? _htmlContent;
  String? _lastMapTraceId;

  /// 마지막으로 클릭한(도착정보 조회 가능한) 정류장 — 하단 액션 카드에 표시
  BusStop? _actionStation;
  double? _lastClickedLat;
  double? _lastClickedLng;
  double? _lastCenterLat;
  double? _lastCenterLng;
  double? _lastMpp; // Meters Per Pixel
  static const List<double> _defaultMapFallbackRadii = [
    500.0,
    1000.0,
    2000.0,
    4000.0,
    8000.0,
    20000.0,
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _isAppVisible = state == null || state == AppLifecycleState.resumed;
    _positionSessionEnded = !_isAppVisible;
    _precisionRequested = widget.precisionEnabled && _isAppVisible;
    _manual = widget.initialDaeguSample ?? BusPositionSnapshot.empty;
    debugPrint('[mapInit] MapScreen initState');
    _initializeMap();
  }

  @override
  void didHaveMemoryPressure() {
    _clearRuntimeCaches();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _isAppVisible = state == AppLifecycleState.resumed;
    if (_isAppVisible) {
      if (_sampleOnly && _mapInitialized) _paintBusPositions();
      return;
    }
    if (widget.routeId != null && !_sampleOnly) {
      ++_positionEpoch;
      _positionSessionEnded = true;
      _precisionRequested = false;
      _precision?.removeListener(_paintPrecisionBuses);
      _precision?.dispose();
      _precision = null;
      _busPositionTimer?.cancel();
      _busPositionTimer = null;
      _busPositionLoading = false;
      _expiryTimer?.cancel();
      _standard = BusPositionSnapshot.empty;
      if (_mapInitialized) {
        unawaited(_webViewController.runJavaScript("setPrecisionBuses('[]', 0); clearBusMarkers();")
            .catchError((Object _) {}));
      }
      if (mounted) setState(() {});
    }
    _clearRuntimeCaches();
  }

  void _reenablePositionSession() {
    // 사용자가 버튼을 눌렀다면 화면은 보이는 중이다(수명 주기 값이 늦게 남아 있어도).
    _isAppVisible = true;
    if (!_mapInitialized || _sampleOnly) return;
    setState(() {
      _positionSessionEnded = false;
      _precisionRequested = true;
    });
    _startBusPositionTracking();
  }

  void _trimOldest<K, V>(Map<K, V> cache, int limit) {
    while (cache.length > limit) {
      cache.remove(cache.keys.first);
    }
  }

  void _trimRuntimeCaches() {
    _trimOldest(_nearbyCache, _nearbyCacheLimit);
    _trimOldest(_stationInfoCache, _stationInfoCacheLimit);
    _trimOldest(_stationInfoLastRequestedAt, _stationInfoCacheLimit);
    _trimOldest(_stationIdCache, _stationIdCacheLimit);
  }

  void _clearRuntimeCaches() {
    _nearbyCache.clear();
    _stationInfoCache.clear();
    _stationInfoLastRequestedAt.clear();
    _stationIdCache.clear();
  }

  @override
  void didUpdateWidget(covariant MapScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final incomingStations = widget.initialNearbyStations;
    if (incomingStations == null || incomingStations.isEmpty) return;
    if (identical(incomingStations, oldWidget.initialNearbyStations)) return;

    setState(() {
      _nearbyStations = incomingStations;
    });
    if (_mapInitialized) {
      _addMarkers();
    }
  }

  Future<void> _initializeMap() async {
    final initTrace = 'map_init_${DateTime.now().millisecondsSinceEpoch}';
    debugPrint('[$initTrace] 지도 화면 초기화 시작');
    try {
      // 1. HTML 로드 (assets, 빠름)
      await _loadHtmlTemplate();
      if (!mounted) return;
      debugPrint('[$initTrace] HTML 템플릿 로드 완료');

      // 2. WebView 즉시 시작 → Kakao SDK 다운로드가 GPS 취득과 병렬로 진행됨
      _initializeWebView();
      setState(() {
        _isLoading = false;
      });
      debugPrint('[$initTrace] WebView 시작 - GPS 병렬 취득 시작');

      // 3. 노선 정류장 처리 (동기)
      if (widget.routeStations != null) {
        _routeStations = widget.routeStations!;
      }
      if (widget.initialNearbyStations != null &&
          widget.initialNearbyStations!.isNotEmpty) {
        _nearbyStations = widget.initialNearbyStations!;
        debugPrint('[$initTrace] 홈화면 주변 정류장 ${_nearbyStations.length}개 사용');
      }

      if (_sampleOnly || widget.stopFocus != null) {
        // A selected stop supplies a map origin; never request the rider's GPS here.
        // No phone GPS, station search or additional location requests.
        _gpsReady = true;
        _tryInitializeKakaoMap();
        return;
      }

      // 4. 마지막 위치만 빠르게 읽고, 지도 초기화는 GPS 실시간 취득을 기다리지 않음
      _currentPosition = await _getLastKnownPosition();
      if (_currentPosition != null) {
        debugPrint(
            '[$initTrace] 마지막 위치 사용: ${_currentPosition?.latitude}, ${_currentPosition?.longitude}');
      } else {
        debugPrint('[$initTrace] 마지막 위치 없음 - 대구 기본 좌표로 먼저 지도 표시');
      }

      // 5. 좌표 준비 완료 → SDK도 준비됐으면 즉시 initMap
      _gpsReady = true;
      if (mounted) setState(() {}); // 위치 버튼 표시
      _tryInitializeKakaoMap();
      unawaited(_refreshCurrentPosition(initTrace));
    } catch (e) {
      debugPrint('[$initTrace] 지도 화면 초기화 실패: $e');
      if (mounted && _isAppVisible) {
        setState(() {
          _errorMessage = '지도 초기화 중 오류가 발생했습니다: $e';
          _isLoading = false;
        });
      }
    }
  }

  Future<Position?> _getLastKnownPosition() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) return null;

      final permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return null;
      }

      return await Geolocator.getLastKnownPosition();
    } catch (e) {
      debugPrint('마지막 위치 조회 실패: $e');
      return null;
    }
  }

  Future<void> _refreshCurrentPosition(String initTrace) async {
    try {
      final position = await _getCurrentPosition();
      if (!mounted) return;

      final previous = _currentPosition;
      final hasMeaningfulChange = previous == null ||
          Geolocator.distanceBetween(
                previous.latitude,
                previous.longitude,
                position.latitude,
                position.longitude,
              ) >
              20;

      if (!hasMeaningfulChange) return;

      setState(() => _currentPosition = position);
      debugPrint(
          '[$initTrace] 현재 GPS 위치 갱신: ${position.latitude}, ${position.longitude}');

      if (!_mapReady) return;

      _locationMarkerPlaced = false;
      _addMarkers();

      if (_mapInitialized &&
          (_initializedWithFallbackPosition || !_hasUserInteractedWithMap)) {
        _webViewController.runJavaScript(
          'moveToLocation(${position.latitude}, ${position.longitude}, 3);',
        );
        _initializedWithFallbackPosition = false;
      }

      _scheduleNearbySearch(
        lat: position.latitude,
        lng: position.longitude,
        visibleOnly: false,
        isAuto: true,
      );
    } catch (e) {
      debugPrint('[$initTrace] 현재 GPS 위치 갱신 실패: $e');
    }
  }

  Future<void> _loadHtmlTemplate() async {
    try {
      _htmlContent = await MapScreen._loadKakaoMapHtml();
    } catch (e) {
      debugPrint('HTML 템플릿 로드 오류: $e');
      throw Exception('HTML 템플릿을 로드할 수 없습니다: $e');
    }
  }

  Future<Position> _getCurrentPosition() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw Exception('위치 서비스가 비활성화되어 있습니다.');
    }

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        throw Exception('위치 권한이 거부되었습니다.');
      }
    }

    if (permission == LocationPermission.deniedForever) {
      throw Exception('위치 권한이 영구적으로 거부되었습니다.');
    }

    return await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.low,
        timeLimit: Duration(seconds: 6),
      ),
    ).timeout(const Duration(seconds: 6));
  }

  // 카카오맵 API 검색 기능 제거됨

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Scaffold(
      body: Stack(
        children: [
          _buildBody(),
          // 지도 초기화 전 로딩 오버레이 (흰 화면 방지)
          if (!_isLoading && !_mapInitialized && _errorMessage == null)
            const ColoredBox(
              color: Colors.white,
              child: Center(child: CircularProgressIndicator()),
            ),
          // 지도 초기화 완료 후 버튼 표시
          if (_mapInitialized && _currentPosition != null)
            MapFloatingButtons(
              onSearchNearby: _searchNearbyStations,
              onMoveToCurrent: _moveToCurrentLocation,
              bottomInset: widget.bottomInset,
            ),
          if (_mapInitialized && widget.routeId != null)
            Positioned(
              left: 68,
              right: 12,
              top: 4,
              child: SafeArea(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (!_sampleOnly && _precisionBusPositions.canSample(widget.routeId))
                      DaeguSampleButton(
                        positions: _precisionBusPositions,
                        routeId: widget.routeId!,
                        onSample: (sample) {
                          _manual = sample;
                          _paintBusPositions();
                        },
                      ),
                    if (_manual.buses.isNotEmpty)
                      Chip(
                        avatar: const Icon(Icons.gps_fixed, size: 16, color: Color(0xFF5146BC)),
                        label: Text(_manualLabel),
                      ),
                    if (_sampleOnly && _manual.buses.isEmpty)
                      const Chip(
                        label: Text('위치 표시 시간이 끝났습니다'),
                      ),
                    if (!_sampleOnly && (!_precisionRequested || _positionSessionEnded))
                      FilledButton.tonalIcon(
                        onPressed: _reenablePositionSession,
                        icon: const Icon(Icons.my_location, size: 16),
                        label: const Text('초정밀 다시 켜기'),
                      ),
                    if (!_sampleOnly && _precisionRequested && _precision != null)
                      Chip(
                        avatar: Icon(Icons.gps_fixed, size: 16,
                            color: Theme.of(context).colorScheme.primary),
                        label: Text(precisionStatus(
                          enabled: true,
                          loaded: _precision!.loaded,
                          failed: _precision!.failed,
                          listed: _precision!.listedVehicleCount,
                          located: _precision!.buses.length,
                        )),
                      ),
                    if (_precisionRequested && widget.stopFocus != null)
                      Chip(
                        avatar: Icon(Icons.place, size: 16, color: Theme.of(context).colorScheme.primary),
                        label: Text(
                          _stopSelectionLabel,
                        ),
                      ),
                    if (!_precisionActive && _standard.buses.isNotEmpty)
                      Chip(
                        avatar: Icon(Icons.directions_bus, size: 16, color:
                          switch (_standard.source) {
                            BusPositionSource.city => const Color(0xFF5146BC),
                            BusPositionSource.national => const Color(0xFF087F8C),
                            _ => const Color(0xFFFF9800),
                          }),
                        label: Text(_standard.source.label),
                      ),
                  ],
                ),
              ),
            ),
          if (_actionStation != null) _buildStationActionCard(context),
          // push로 열린 경우(탭 임베드가 아님)에만 자체 뒤로가기 버튼 표시
          if (widget.onShowStationOnHome == null)
            Positioned(
              top: 0,
              left: 16,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: HeaderCircleButton(
                    icon: Icons.arrow_back_rounded,
                    semanticLabel: '뒤로가기',
                    semanticHint: '이전 화면으로 이동',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// 선택한 정류장을 홈에서 볼 수 있는 하단 액션 카드
  Widget _buildStationActionCard(BuildContext context) {
    return Positioned(
      left: 16,
      right: 72, // 우측 FAB(주변 검색/현재 위치)와 겹침 방지
      bottom: widget.bottomInset + 16,
      child: SafeArea(
        top: false,
        child: StationMapActionCard(
          stationName: _actionStation!.name,
          onShowOnHome: _showActionStationOnHome,
          onClose: () => setState(() => _actionStation = null),
        ),
      ),
    );
  }

  void _showActionStationOnHome() {
    final stop = _actionStation;
    if (stop == null) return;
    final callback = widget.onShowStationOnHome;
    if (callback != null) {
      callback(stop);
    } else {
      Navigator.of(context).pop(stop);
    }
  }

  Widget _buildBody() {
    if (_isLoading) {
      return MapLoadingView(hasPosition: _currentPosition != null);
    }

    if (_errorMessage != null) {
      return MapErrorView(
        message: _errorMessage!,
        onRetry: () {
          setState(() {
            _isLoading = true;
            _errorMessage = null;
          });
          _initializeMap();
        },
      );
    }

    return _buildKakaoMap();
  }

  Widget _buildKakaoMap() {
    if (_htmlContent == null) {
      return const Center(
        child: CircularProgressIndicator(),
      );
    }

    return WebViewWidget(
      controller: _webViewController,
    );
  }

  void _initializeWebView() {
    final webTrace = 'webview_${DateTime.now().millisecondsSinceEpoch}';
    debugPrint('[$webTrace] WebView 초기화 시작');
    final generation = ++_webViewGeneration;
    bool active() => mounted && generation == _webViewGeneration && _errorMessage == null;
    _mapReady = _kakaoSdkLoaded = _gpsReady = false;
    _mapInitRequested = _mapInitialized = _locationMarkerPlaced = false;
    _mapLoadTimeout?.cancel();
    _mapLoadTimeout = Timer(const Duration(seconds: 20), () {
      if (active() && !_mapInitialized) _showMapLoadError();
    });
    _webViewController = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setOnConsoleMessage((JavaScriptConsoleMessage msg) {
        if (msg.level == JavaScriptLogLevel.error) debugPrint('[$webTrace] WebView 스크립트 오류');
      })
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (String url) {
            debugPrint('[$webTrace] 페이지 로드 시작: $url');
          },
          onPageFinished: (String url) {
            debugPrint('[$webTrace] 페이지 로드 완료: $url');
            if (active()) _onMapReady();
          },
          onWebResourceError: (WebResourceError error) {
            debugPrint(
                '[$webTrace] WebView 오류: code=${error.errorCode}, type=${error.errorType}');
          },
        ),
      )
      ..addJavaScriptChannel(
        'mapEvent',
        onMessageReceived: (JavaScriptMessage message) {
          if (!active()) return;
          debugPrint(
              '지도 이벤트 수신(trace=${_lastMapTraceId ?? 'N/A'}): ${message.message}');
          _handleMapEvent(message.message);
        },
      );

    debugPrint('[$webTrace] HTML 콘텐츠 로드 중...');
    // 로컬 HTML의 등록된 출처만 유지. HTML의 CSP가 외부 리소스 요청을 HTTPS로 승격한다.
    _webViewController.loadHtmlString(
      _htmlContent!,
      baseUrl: 'http://localhost',
    );
  }

  void _showMapLoadError() {
    _mapLoadTimeout?.cancel();
    if (!mounted) return;
    _busPositionTimer?.cancel();
    _searchThrottleTimer?.cancel();
    _expiryTimer?.cancel();
    _precision?.stop();
    setState(() {
      _mapInitialized = _mapReady = false;
      _errorMessage = '카카오 지도를 불러오지 못했어요. 네트워크 연결을 확인하고 다시 시도해 주세요.';
    });
  }

  void _onMapReady() {
    _mapReady = true;
    _tryInitializeKakaoMap();
  }

  // SDK 콜백과 페이지 완료 이벤트의 순서는 서로 바뀔 수 있다.
  void _tryInitializeKakaoMap() {
    if (!mounted || _errorMessage != null || _mapInitRequested ||
        !_mapReady || !_kakaoSdkLoaded || !_gpsReady) {
      return;
    }
    _mapInitRequested = true;
    final first = _sampleOnly ? _manual.visibleAt(_positionTime).buses.firstOrNull : null;
    final stopPoint = _selectedStopCoordinates;
    final lat = first?.latitude ?? stopPoint?.$1 ?? _currentPosition?.latitude ?? _defaultMapLat;
    final lng = first?.longitude ?? stopPoint?.$2 ?? _currentPosition?.longitude ?? _defaultMapLng;
    _initializedWithFallbackPosition = _currentPosition == null;
    final generation = _webViewGeneration;
    unawaited(_webViewController.runJavaScript('initMap($lat, $lng, 3);').catchError((Object _) {
      if (mounted && generation == _webViewGeneration) _showMapLoadError();
    }));
  }

  (double, double)? get _selectedStopCoordinates => widget.stopFocus?.pointIn(_routeStations);

  String get _stopSelectionLabel {
    final focus = widget.stopFocus!;
    final selected = _precision?.buses.where((b) =>
        focus.matches(widget.routeId!, b.moveDir, b.crfId)).length ?? 0;
    final text = focus.vehicleIds.isEmpty ? '노선 전체' :
        selected == 0 ? '선택 차량 위치 미확인' : '선택 차량 $selected대';
    return '${focus.stop.name} · $text';
  }

  // 지도 객체 생성 확인 후에만 마커를 표시한다.
  void _onMapCreated() {
    if (!_mapInitRequested || _mapInitialized) return;
    _mapLoadTimeout?.cancel();
    setState(() => _mapInitialized = true);
    if (_sampleOnly) {
      _paintBusPositions(fitSample: true);
      return;
    }
    _startBusPositionTracking();
    _searchThrottleTimer?.cancel();
    _searchThrottleTimer = Timer(const Duration(milliseconds: 1000), () {
      if (!mounted) return;
      debugPrint('지연 후 마커 추가 시작');
      _addMarkers();
      _scheduleNearbySearch(visibleOnly: false, isAuto: true);
    });
  }

  void _scheduleNearbySearch({
    double? lat,
    double? lng,
    bool visibleOnly = false,
    bool isAuto = true,
  }) {
    // 1. 요청받은 좌표 우선
    // 2. 지도 중심좌표(드래그 등)
    // 3. 현재 GPS 좌표
    final searchLat = lat ?? _lastCenterLat ?? _currentPosition?.latitude;
    final searchLng = lng ?? _lastCenterLng ?? _currentPosition?.longitude;

    if (searchLat == null || searchLng == null) return;

    _mapSearchDebouncer.call(() {
      // 화면 너비의 약 절반 정도를 검색 반경으로 설정 (최소 1000m, 최대 15000m)
      double calculatedRadius = 1500.0;
      if (_lastMpp != null) {
        // 일반적인 스마트폰 화면 가로가 약 400~500dp, 픽셀로는 1200px 내외
        // 화면의 절반 정도를 커버하려면 약 600px * mpp
        calculatedRadius = (_lastMpp! * 600).clamp(1000.0, 15000.0);
      }

      _searchNearbyStationsFromCoords(
        searchLat,
        searchLng,
        isAuto: isAuto,
        allowFallback: true, // 항상 폴백 허용하여 검색 성공률 높임
        showMessage: !isAuto, // 자동 검색 시에는 메시지 숨김
        initialRadius: calculatedRadius,
        shouldMoveCamera: !isAuto, // 자동 드래그 검색 시에는 카메라 고정
      );
    });
  }

  void _addMarkers() {
    if (!_mapReady) {
      debugPrint('지도가 준비되지 않아서 마커를 추가할 수 없습니다');
      return;
    }

    // 위치 마커는 최초 1회만 추가 (드래그/줌 시 깜빡임 방지)
    if (!_locationMarkerPlaced) {
      _webViewController.runJavaScript('clearMarkers();');
      if (_currentPosition != null) {
        _webViewController.runJavaScript(
          'addCurrentLocationMarker(${_currentPosition!.latitude}, ${_currentPosition!.longitude});',
        );
      }
      _locationMarkerPlaced = true;
    }

    // 정류장 마커 목록 구성
    final List<Map<String, dynamic>> stationList = [];

    // 노선 정류장 (route 타입, 우선)
    final routeKeys = <String>{};
    final focus = widget.stopFocus;
    final point = _selectedStopCoordinates;
    if (focus != null && point != null) {
      final index = focus.indexIn(_routeStations);
      stationList.add({
        'lat':point.$1,'lng':point.$2,'name':focus.stop.name,'type':'route',
        'stationId':focus.stop.getEffectiveStationId(),'seq':index == null ? 0 : _routeStations[index].sequenceNo,
      });
      routeKeys.add([point.$1.toStringAsFixed(5),point.$2.toStringAsFixed(5)].join(','));
    }
    for (final station in _routeStations) {
      if (point != null && station.stationId == focus!.stop.getEffectiveStationId()) continue;
      if (PrecisionStopFocus.validStopPoint(station.latitude, station.longitude)) {
        stationList.add({
          'lat': station.latitude!,
          'lng': station.longitude!,
          'name': station.stationName,
          'type': 'route',
          'stationId': station.stationId,
          'seq': station.sequenceNo,
        });
        routeKeys.add(
            '${station.latitude!.toStringAsFixed(5)},${station.longitude!.toStringAsFixed(5)}');
      }
    }

    // 주변 정류장 (nearby, 노선 정류장과 중복 제거)
    for (final station in _nearbyStations) {
      if (PrecisionStopFocus.validStopPoint(station.latitude, station.longitude)) {
        final key =
            '${station.latitude!.toStringAsFixed(5)},${station.longitude!.toStringAsFixed(5)}';
        if (!routeKeys.contains(key)) {
          stationList.add({
            'lat': station.latitude!,
            'lng': station.longitude!,
            'name': station.name,
            'type': 'nearby',
            'stationId': station.getEffectiveStationId(),
            'seq': 0,
          });
          routeKeys.add(key);
        }
      }
    }

    // 배치 + 증분 업데이트: JS 1회 호출로 전체 처리
    _webViewController.runJavaScript(
        'setStationMarkers(${_toJsString(jsonEncode(stationList))});');
    debugPrint(
        '마커 업데이트: 노선 ${_routeStations.length}개 + 주변 ${_nearbyStations.length}개 → 총 ${stationList.length}개');
  }

  String _toJsString(Object? value) => jsonEncode(value ?? '');

  String _buildTraceId(String prefix, int requestId) {
    return '${prefix}_${requestId}_${DateTime.now().millisecondsSinceEpoch}';
  }

  String _stationCoordinateCacheKey(
      double latitude, double longitude, double radiusMeters) {
    // ~200m 격자 스냅: 인접 이동 시 캐시 히트율 향상 (1/500도 ≈ 222m)
    final snapLat = (latitude * 500).round() / 500.0;
    final snapLng = (longitude * 500).round() / 500.0;
    // 반경도 500m 단위로 스냅 (세밀한 변화에도 캐시 히트)
    final snapRadius = ((radiusMeters / 500).round() * 500).clamp(500, 15000);
    return '${snapLat.toStringAsFixed(3)}_${snapLng.toStringAsFixed(3)}_$snapRadius';
  }

  double? _toCoordinate(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();

    final normalized = value.toString().trim().replaceAll(',', '.');
    return double.tryParse(normalized);
  }

  String _typeLabel(Object? value) {
    return value == null ? 'null' : value.runtimeType.toString();
  }

  bool _isFiniteCoordinate(double? value) {
    return value != null && value.isFinite;
  }

  void _updateAnchorPosition(double lat, double lng, String traceId) {
    _lastClickedLat = lat;
    _lastClickedLng = lng;
    debugPrint(
      '[$traceId] 지도 클릭 기준 좌표 저장: lat=$lat, lng=$lng (anchor=$_lastClickedLat,$_lastClickedLng)',
    );
  }

  Future<List<BusStop>> _getNearbyStationsFromCache(
      double latitude, double longitude, double radiusMeters,
      {String? traceId}) async {
    final effectiveTraceId =
        traceId ?? _buildTraceId('cache', _nearbyRequestSequence + 1);
    final cacheKey =
        _stationCoordinateCacheKey(latitude, longitude, radiusMeters);
    debugPrint(
        '[$effectiveTraceId] findNearby cache check key=$cacheKey lat=$latitude lng=$longitude radius=$radiusMeters');

    final cached = _nearbyCache[cacheKey];
    if (cached != null && !cached.isExpired(_nearbyCacheTtl)) {
      debugPrint(
          '[$effectiveTraceId] findNearby cache hit key=$cacheKey size=${cached.value.length}');
      return cached.value;
    }

    final existing = _nearbyInFlight[cacheKey];
    if (existing != null) {
      debugPrint(
          '[$effectiveTraceId] findNearby cache in-flight join key=$cacheKey');
      return existing;
    }

    final future = ApiService.findNearbyStations(
      latitude,
      longitude,
      radiusMeters: radiusMeters,
      traceId: effectiveTraceId,
    ).then((stations) {
      debugPrint(
        '[$effectiveTraceId] findNearby native returned ${stations.length}개 (radius=$radiusMeters)',
      );
      if (mounted && _isAppVisible) {
        _nearbyCache[cacheKey] = _TimedCacheEntry(stations, DateTime.now());
        _trimRuntimeCaches();
      }
      return stations;
    }).catchError((Object error, StackTrace stackTrace) {
      debugPrint('[$effectiveTraceId] findNearby native call failed: $error');
      debugPrint('[$effectiveTraceId] findNearby stack: $stackTrace');
      throw error;
    }).whenComplete(() {
      _nearbyInFlight.remove(cacheKey);
    });

    _nearbyInFlight[cacheKey] = future;
    return future;
  }

  Future<List<BusStop>> _getNearbyStationsWithFallback(
    double latitude,
    double longitude, {
    bool allowFallback = false,
    double initialRadius = 500.0,
    String? traceId,
  }) async {
    final searchRadii = <double>{initialRadius};
    if (allowFallback) {
      for (final fallbackRadius in _defaultMapFallbackRadii) {
        // initialRadius보다 큰 반경만 폴백으로 추가 (작은 반경이 먼저 선택되는 버그 방지)
        if (fallbackRadius > initialRadius) {
          searchRadii.add(fallbackRadius);
        }
      }
    }
    final resolvedRadii = searchRadii.toList()..sort((a, b) => a.compareTo(b));
    final effectiveTraceId =
        traceId ?? _buildTraceId('fallback', _nearbyRequestSequence + 1);

    debugPrint(
      '[$effectiveTraceId] findNearby fallback radii 계획: ${resolvedRadii.join(", ")}',
    );
    for (var i = 0; i < resolvedRadii.length; i++) {
      final radius = resolvedRadii[i];
      debugPrint(
        '[$effectiveTraceId] findNearby fallback ${i + 1}/${searchRadii.length}: radius=$radius',
      );
      final stations = await _getNearbyStationsFromCache(
        latitude,
        longitude,
        radius,
        traceId: effectiveTraceId,
      );
      debugPrint(
          '[$effectiveTraceId] findNearby fallback radius=$radius result=${stations.length}');
      if (stations.isNotEmpty) return stations;
    }
    debugPrint('[$effectiveTraceId] findNearby fallback all failed');
    return const [];
  }

  Future<List<BusArrival>> _getStationInfoFromCache(String stationId) async {
    if (stationId.isEmpty) return [];

    final cache = _stationInfoCache[stationId];
    if (cache != null && !cache.isExpired(_stationInfoCacheTtl)) {
      return cache.value;
    }

    final existing = _stationInfoInFlight[stationId];
    if (existing != null) return existing;

    final lastRequestedAt = _stationInfoLastRequestedAt[stationId];
    if (lastRequestedAt != null &&
        DateTime.now().difference(lastRequestedAt) < _stationInfoRefreshGap) {
      return cache?.value ?? [];
    }

    _stationInfoLastRequestedAt[stationId] = DateTime.now();

    final future = ApiService.getStationInfo(stationId).then((arrivals) {
      if (mounted) {
        _stationInfoCache[stationId] =
            _TimedCacheEntry(arrivals, DateTime.now());
        _trimRuntimeCaches();
      }
      return arrivals;
    }).whenComplete(() {
      _stationInfoInFlight.remove(stationId);
    });

    _stationInfoInFlight[stationId] = future;
    return future;
  }

  void _sendStationBusInfoToMap({
    required String stationName,
    required String stationType,
    required String busInfo,
  }) {
    if (!_mapReady) return;
    _webViewController.runJavaScript(
      'updateStationBusInfo(${_toJsString(stationName)}, ${_toJsString(stationType)}, ${_toJsString(busInfo)});',
    );
  }

  void _handleMapEvent(String message) {
    try {
      final preview =
          message.length > 240 ? '${message.substring(0, 240)}…' : message;
      debugPrint('WebView 원본 메시지: $preview');

      final decoded = jsonDecode(message);
      if (decoded is! Map<String, dynamic>) {
        debugPrint(
            '지도 이벤트 형식 오류: payload는 Map이 아닙니다. type=${decoded.runtimeType}');
        return;
      }

      final data = decoded;
      final type = data['type']?.toString();
      final eventData = (data['data'] is Map)
          ? Map<String, dynamic>.from(data['data'] as Map)
          : const <String, dynamic>{};
      if (_sampleOnly && type != 'mapLoaded' && type != 'mapReady' && type != 'mapError') return;
      _lastMapTraceId = type?.toString();

      debugPrint('웹뷰 메시지 수신: $type, 데이터: $eventData');

      switch (type) {
        case 'mapLoaded':
          debugPrint('카카오 SDK 로드 완료');
          _kakaoSdkLoaded = true;
          _tryInitializeKakaoMap();
          break;
        case 'mapReady':
          if (!_mapInitRequested || _mapInitialized) return;
          debugPrint('지도 초기화 완료 → relayout 및 인셋 적용');
          // map 객체가 생성된 시점이므로 adjustMapInset(relayout 포함) 또는 relayout 단독 호출
          if (widget.bottomInset > 0) {
            _webViewController
                .runJavaScript('adjustMapInset(${widget.bottomInset});');
          } else {
            _webViewController.runJavaScript('if(map) map.relayout();');
          }
          _onMapCreated();
          break;
        case 'zoomChanged':
          final lvl = eventData['level'];
          final mpp = eventData['metersPerPixel'];
          final dpr = eventData['dpr'];
          debugPrint(
              '줌 변경: level=$lvl, m/px=${mpp?.toStringAsFixed(3)}, dpr=$dpr');
          if (mpp is num) _lastMpp = mpp.toDouble();
          break;
        case 'mapMetrics':
          final lvl = eventData['level'];
          final mpp = eventData['metersPerPixel'];
          final lat = _toCoordinate(eventData['centerLat']);
          final lng = _toCoordinate(eventData['centerLng']);
          final dpr = eventData['dpr'];
          debugPrint(
              '맵 메트릭스: level=$lvl, m/px=${mpp?.toStringAsFixed(3)}, center=($lat,$lng), dpr=$dpr');

          if (mpp is num) _lastMpp = mpp.toDouble();

          if (_isFiniteCoordinate(lat) && _isFiniteCoordinate(lng)) {
            _lastCenterLat = lat;
            _lastCenterLng = lng;

            // 지도 드래그/이동 멈춤 시 자동 검색 (500ms 디바운스 적용됨)
            _scheduleNearbySearch(
              lat: lat,
              lng: lng,
              visibleOnly: true, // 너무 넓지 않게
              isAuto: true,
            );
          }
          break;
        case 'mapError':
          _showMapLoadError();
          break;
        case 'mapClick':
          _hasUserInteractedWithMap = true;
          // 빈 지도를 클릭하면 정류장 액션 카드 닫기
          if (_actionStation != null) {
            setState(() => _actionStation = null);
          }
          final rawTraceId = eventData['traceId'];
          final source = eventData['source']?.toString() ?? 'unknown';
          final traceId = rawTraceId is String && rawTraceId.trim().isNotEmpty
              ? rawTraceId
              : null;
          final eventLabel = traceId ??
              _buildTraceId('manualClick', _nearbyRequestSequence + 1);
          _lastMapTraceId = eventLabel;
          debugPrint(
              '[$eventLabel] mapClick 처리 시작 source=$source trace=$eventLabel');
          final rawLat = eventData['latitude'];
          final rawLng = eventData['longitude'];
          final lat = _toCoordinate(rawLat);
          final lng = _toCoordinate(rawLng);
          debugPrint(
            'mapClick raw payload trace=$eventLabel source=$source rawLat=$rawLat(${rawLat?.runtimeType}), rawLng=$rawLng(${rawLng?.runtimeType}), mapReady=$_mapReady, currentPosition=$_currentPosition',
          );
          final normalizedLat =
              lat != null ? double.tryParse(lat.toStringAsFixed(6)) : null;
          final normalizedLng =
              lng != null ? double.tryParse(lng.toStringAsFixed(6)) : null;
          debugPrint(
            'mapClick trace=$eventLabel rawLat=$rawLat(${_typeLabel(rawLat)}), rawLng=$rawLng(${_typeLabel(rawLng)}), '
            'parsed=($normalizedLat, $normalizedLng)',
          );
          if (!_isFiniteCoordinate(lat) ||
              !_isFiniteCoordinate(lng) ||
              normalizedLat == null ||
              normalizedLng == null) {
            debugPrint('지도 클릭 좌표 파싱 실패 trace=$eventLabel data=$data');
            if (_currentPosition != null) {
              debugPrint('지도 클릭 좌표 파싱 실패 후 현재 위치로 fallback trace=$eventLabel');
              _searchNearbyStationsFromCoords(
                _currentPosition!.latitude,
                _currentPosition!.longitude,
                isAuto: false,
                showMessage: true,
                allowFallback: true,
                initialRadius: 1000.0,
                traceId: '${eventLabel}_fallback_current',
              );
            }
            break;
          }
          _updateAnchorPosition(normalizedLat, normalizedLng, eventLabel);
          debugPrint(
            '지도 클릭: $lat, $lng → 클릭 위치 기준 주변 정류장 검색(trace=$eventLabel, source=$source)',
          );
          if (!_mapReady) {
            debugPrint('지도 클릭 수신 후 지도 미준비 상태, trace=$eventLabel');
          }
          debugPrint(
            '지도 클릭 검색 실행 trace=$eventLabel, allowFallback=true, initialRadius=500.0',
          );
          _searchNearbyStationsFromCoords(
            normalizedLat,
            normalizedLng,
            isAuto: false,
            showMessage: true,
            allowFallback: true,
            initialRadius: 1000.0,
            traceId: eventLabel,
          );
          break;
        case 'stationClick':
          final stationData = eventData;
          debugPrint('정류장 클릭 상세 데이터: $stationData');
          debugPrint(
              '정류장 클릭: ${stationData['name']} (타입: ${stationData['type']})');
          // App-owned markers round-trip their BIS id. Do not let a stale
          // marker or a namesake select a different stop (including for alarms).
          final markerId = stationData['stationId']?.toString() ?? '';
          if (_isValidStationId(markerId)) {
            final selected = resolveMapStationId(
              markerId,
              route: _routeStations,
              nearby: [if (widget.stopFocus != null) widget.stopFocus!.stop, ..._nearbyStations],
            );
            setState(() => _actionStation = selected);
            if (selected == null) {
              ++_stationInfoRequestSequence;
              _sendStationBusInfoToMap(
                stationName: stationData['name']?.toString() ?? '',
                stationType: stationData['type']?.toString() ?? 'nearby',
                busInfo: '정류장 정보를 찾을 수 없습니다',
              );
            } else {
              _updateStationInfoInMap(stationData, markerStop: selected);
            }
            break;
          }
          _showStationBusInfo(stationData);
          // 정류장 클릭 시 버스 도착 정보를 HTML로 전달
          _updateStationInfoInMap(stationData);
          break;
        default:
          debugPrint('알 수 없는 메시지 타입: $type');
          break;
      }
    } catch (e, st) {
      debugPrint('지도 이벤트 처리 오류: $e');
      debugPrint('지도 이벤트 처리 오류(스택): $st');
      debugPrint('원본 메시지: $message');
    }
  }

  void _showStationBusInfo(Map<String, dynamic> stationData) {
    final stationName = stationData['name'] as String;
    final stationType = stationData['type'] as String?;
    final latitude = _toCoordinate(stationData['latitude']);
    final longitude = _toCoordinate(stationData['longitude']);

    // 정류장 이름으로 BusStop 객체 찾기
    BusStop? selectedStation;

    // 카카오맵 기본 버스정류장인 경우
    if (stationType == 'kakao') {
      debugPrint('카카오맵 버스정류장 처리: $stationName at ($latitude, $longitude)');

      // 근처 실제 정류장 찾기 시도
      if (latitude != null && longitude != null) {
        final nearestStation = _findNearestStation(latitude, longitude);
        if (nearestStation != null) {
          debugPrint('근처 실제 정류장 발견: ${nearestStation.name}');
          selectedStation = nearestStation;
        } else {
          debugPrint('근처 실제 정류장 없음, 카카오맵 정류장으로 처리');
          // 카카오맵에서 제공한 좌표로 BusStop 객체 생성
          selectedStation = BusStop(
            id: 'kakao_${stationName.hashCode}',
            stationId: 'kakao_station', // 임시 ID
            name: stationName,
            latitude: latitude,
            longitude: longitude,
          );
        }
      }
    } else {
      // 기존 로직: 노선 정류장에서 찾기
      for (final station in _routeStations) {
        if (station.stationName == stationName) {
          selectedStation = BusStop(
            id: station.stationId,
            stationId: station.stationId,
            name: stationName,
            latitude: station.latitude,
            longitude: station.longitude,
          );
          break;
        }
      }

      // 주변 정류장에서 찾기 (더 정확한 매칭)
      if (selectedStation == null) {
        for (final station in _nearbyStations) {
          if (station.name == stationName ||
              (latitude != null &&
                  longitude != null &&
                  station.latitude != null &&
                  station.longitude != null &&
                  _calculateDistance(latitude, longitude, station.latitude!,
                          station.longitude!) <
                      0.01)) {
            selectedStation = station;
            break;
          }
        }
      }
    }

    if (selectedStation != null) {
      debugPrint(
          '정류장 정보 표시: ${selectedStation.name} (ID: ${selectedStation.stationId})');
      if (_isValidStationId(selectedStation.getEffectiveStationId())) {
        setState(() => _actionStation = selectedStation);
      }
    } else {
      debugPrint('정류장 정보를 찾을 수 없음: $stationName');

      // 카카오맵 정류장인 경우 특별 처리
      if (stationType == 'kakao') {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                '$stationName 정류장의 실시간 버스 정보를 찾을 수 없습니다.\n근처 다른 정류장을 이용해주세요.'),
            duration: const Duration(seconds: 4),
            action: SnackBarAction(
              label: '근처 검색',
              onPressed: () {
                if (latitude != null && longitude != null) {
                  _searchNearbyStationsFromCoords(
                    latitude,
                    longitude,
                    isAuto: false,
                    showMessage: true,
                    allowFallback: true,
                    initialRadius: 500.0,
                  );
                }
              },
            ),
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('$stationName 정류장 정보를 찾을 수 없습니다.'),
            action: SnackBarAction(
              label: '근처 정류장 검색',
              onPressed: () {
                if (latitude != null && longitude != null) {
                  _searchNearbyStationsFromCoords(
                    latitude,
                    longitude,
                    isAuto: false,
                    showMessage: true,
                    allowFallback: true,
                    initialRadius: 500.0,
                  );
                }
              },
            ),
          ),
        );
      }
    }
  }

  // 좌표 기반으로 가장 가까운 정류장 찾기
  BusStop? _findNearestStation(double lat, double lng) {
    BusStop? nearest;
    double minDistance = double.infinity;

    // 노선 정류장에서 찾기
    for (final station in _routeStations) {
      if (station.latitude != null && station.longitude != null) {
        final distance =
            _calculateDistance(lat, lng, station.latitude!, station.longitude!);
        if (distance < minDistance && distance < 0.1) {
          // 100m 이내
          minDistance = distance;
          nearest = BusStop(
            id: station.stationId,
            stationId: station.stationId,
            name: station.stationName,
            latitude: station.latitude,
            longitude: station.longitude,
          );
        }
      }
    }

    // 주변 정류장에서 찾기
    for (final station in _nearbyStations) {
      if (station.latitude != null && station.longitude != null) {
        final distance =
            _calculateDistance(lat, lng, station.latitude!, station.longitude!);
        if (distance < minDistance && distance < 0.1) {
          // 100m 이내
          minDistance = distance;
          nearest = station;
        }
      }
    }

    return nearest;
  }

  // 두 좌표 간 거리 계산 (km 단위)
  double _calculateDistance(
      double lat1, double lng1, double lat2, double lng2) {
    const double earthRadius = 6371; // 지구 반지름 (km)
    final double dLat = (lat2 - lat1) * (pi / 180);
    final double dLng = (lng2 - lng1) * (pi / 180);
    final double a = sin(dLat / 2) * sin(dLat / 2) +
        cos(lat1 * (pi / 180)) *
            cos(lat2 * (pi / 180)) *
            sin(dLng / 2) *
            sin(dLng / 2);
    final double c = 2 * atan2(sqrt(a), sqrt(1 - a));
    return earthRadius * c;
  }

  Future<void> _searchNearbyStationsFromCoords(
    double lat,
    double lng, {
    bool isAuto = true,
    bool allowFallback = true,
    bool showMessage = false,
    double initialRadius = 500.0,
    String? traceId,
    bool shouldMoveCamera = true,
  }) async {
    if (_sampleOnly) return;
    final requestId = ++_nearbyRequestSequence;
    final normalizedLat = double.tryParse(lat.toStringAsFixed(6)) ?? lat;
    final normalizedLng = double.tryParse(lng.toStringAsFixed(6)) ?? lng;
    final eventTraceId = traceId ?? _buildTraceId('search', requestId);
    if (!isAuto) {
      _manualNearbyRequestSequence = requestId;
      _manualNearbyRequestPendingId = requestId;
    }

    debugPrint(
      '[$eventTraceId] 좌표 기반 정류장 검색 시작: $normalizedLat, $normalizedLng (auto=$isAuto, fallback=$allowFallback, radius=$initialRadius, request=$requestId, pendingManual=$_manualNearbyRequestPendingId, shouldMoveCamera=$shouldMoveCamera)',
    );

    try {
      if (!isAuto && showMessage) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Row(
              children: [
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 16),
                Text('근처 정류장을 검색하고 있습니다...'),
              ],
            ),
            duration: Duration(seconds: 2),
          ),
        );
      }

      final stations = await _getNearbyStationsWithFallback(
        normalizedLat,
        normalizedLng,
        initialRadius: initialRadius,
        allowFallback: allowFallback,
        traceId: eventTraceId,
      );

      if (!mounted) {
        debugPrint(
          '[$eventTraceId] 좌표 기반 정류장 검색 스킵: requestId mismatch 또는 unmounted '
          '(mounted=$mounted, isAuto=$isAuto, currentRequest=$_nearbyRequestSequence, manualRequest=$_manualNearbyRequestSequence, finishedRequest=$requestId)',
        );
        return;
      }
      if (isAuto && _manualNearbyRequestPendingId > 0) {
        debugPrint(
          '[$eventTraceId] 좌표 기반 정류장 검색 스킵: 수동 검색이 진행 중임 (pendingManual=$_manualNearbyRequestPendingId) '
          '(currentRequest=$requestId, isAuto=$isAuto)',
        );
        return;
      }
      if (isAuto && _manualNearbyRequestSequence > requestId) {
        debugPrint(
          '[$eventTraceId] 좌표 기반 정류장 검색 스킵: 수동 요청($_manualNearbyRequestSequence)이 더 최신임 '
          '(currentRequest=$requestId)',
        );
        return;
      }
      if (!isAuto && requestId != _manualNearbyRequestSequence) {
        debugPrint(
          '[$eventTraceId] 좌표 기반 정류장 검색 스킵: 수동 요청 순서 불일치 '
          '(expected=$_manualNearbyRequestSequence, finished=$requestId)',
        );
        return;
      }
      debugPrint(
          '[$eventTraceId] findNearby request#$requestId result count=${stations.length}');
      if (!stations.isNotEmpty && !isAuto && showMessage) {
        debugPrint('[$eventTraceId] 지도 클릭 수동 검색 결과 0개');
      }
      if (stations.isNotEmpty) {
        final preview = stations
            .take(6)
            .map((station) =>
                '${station.name}(${station.distance?.toStringAsFixed(0)}m)')
            .toList();
        debugPrint(
            '[$eventTraceId] findNearby request#$requestId preview=${preview.join(' | ')}');
      }

      setState(() {
        _nearbyStations = stations;
      });

      if (_mapReady) {
        _addMarkers();
        if (shouldMoveCamera) {
          _webViewController.runJavaScript(
            'moveToLocation($normalizedLat, $normalizedLng, 3);',
          );
        }
      }

      if (!isAuto && mounted && showMessage) {
        if (stations.isNotEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('근처 ${stations.length}개 정류장을 찾았습니다.'),
              duration: const Duration(seconds: 2),
            ),
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text('해당 지역 근처에 대구 버스 정류장이 없습니다.'),
              backgroundColor: Colors.orange,
              duration: const Duration(seconds: 3),
              action: SnackBarAction(
                label: '내 위치로',
                textColor: Colors.white,
                onPressed: _moveToCurrentLocation,
              ),
            ),
          );
        }
      }
    } catch (e, st) {
      debugPrint('[$eventTraceId] 좌표 기반 정류장 검색 실패: $e');
      debugPrint('[$eventTraceId] 좌표 기반 정류장 검색 실패 스택: $st');
      if (mounted && !isAuto && showMessage) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('근처 정류장 검색 중 오류가 발생했습니다: $e'),
            backgroundColor: Colors.red,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } finally {
      if (!isAuto && _manualNearbyRequestPendingId == requestId) {
        _manualNearbyRequestPendingId = 0;
        debugPrint(
            '[$eventTraceId] 수동 주변 정류장 검색 완료 처리: pendingId=$requestId 초기화');
      }
    }
  }

  // _showBusInfoBottomSheet 함수와 관련 위젯, 그리고 563라인의 _showBusInfoBottomSheet(selectedStation); 호출을 모두 삭제

  void _moveToCurrentLocation() {
    if (_mapReady && _currentPosition != null) {
      _hasUserInteractedWithMap = true;
      _webViewController.runJavaScript(
          'moveToLocation(${_currentPosition!.latitude}, ${_currentPosition!.longitude}, 3);');
    }
  }

  // 정류장 클릭 시 버스 도착 정보를 HTML로 전달
  Future<void> _updateStationInfoInMap(
    Map<String, dynamic> stationData, {
    BusStop? markerStop,
  }) async {
    final requestId = ++_stationInfoRequestSequence;
    final stationName = stationData['name']?.toString() ?? '';
    final stationType = stationData['type']?.toString() ?? 'nearby';
    final latitude = _toCoordinate(stationData['latitude']);
    final longitude = _toCoordinate(stationData['longitude']);

    try {
      BusStop? selectedStation = markerStop;

      if (selectedStation == null && stationType == 'route') {
        RouteStation? routeStation;
        for (final station in _routeStations) {
          if (station.stationName == stationName) {
            routeStation = station;
            break;
          }
        }

        if (routeStation != null) {
          selectedStation = BusStop(
            id: routeStation.stationId,
            stationId: routeStation.stationId,
            name: routeStation.stationName,
            latitude: routeStation.latitude,
            longitude: routeStation.longitude,
          );
        }
      } else if (selectedStation == null && stationType == 'nearby') {
        for (final station in _nearbyStations) {
          if (station.name == stationName) {
            selectedStation = station;
            break;
          }
        }
      }

      selectedStation ??= _findNearestStationByNameOrDistance(
        stationName: stationName,
        latitude: latitude,
        longitude: longitude,
        preferNearby: stationType != 'route',
      );

      var stationId = selectedStation?.getEffectiveStationId() ??
          _stationIdCache[stationName];

      if (!_isValidStationId(stationId)) {
        stationId = null;
      }

      if (stationId == null) {
        debugPrint('정류장 ID 직접 매칭 실패, 이름 검색 재시도: $stationName');
        final searchResults = await ApiService.searchStations(stationName);
        if (searchResults.isNotEmpty) {
          BusStop? chosen;
          if (latitude != null && longitude != null) {
            for (final station in searchResults) {
              final stationLat = station.latitude;
              final stationLng = station.longitude;
              if (stationLat == null || stationLng == null) {
                continue;
              }
              if (_calculateDistance(
                    latitude,
                    longitude,
                    stationLat,
                    stationLng,
                  ) <
                  0.01) {
                chosen = station;
                break;
              }
            }
          }

          chosen ??= searchResults.firstWhere(
            (station) => station.name == stationName,
            orElse: () => searchResults.first,
          );

          final resolvedStationId = chosen.getEffectiveStationId();
          if (_isValidStationId(resolvedStationId)) {
            stationId = resolvedStationId;
            selectedStation = chosen;
            _stationIdCache[stationName] = stationId;
            _trimRuntimeCaches();
          }
        }
      }

      if (!_isValidStationId(stationId)) {
        _sendStationBusInfoToMap(
          stationName: stationName,
          stationType: stationType,
          busInfo: '정류장 정보를 찾을 수 없습니다',
        );
        return;
      }

      final arrivals = await _getStationInfoFromCache(stationId!);
      if (!mounted || requestId != _stationInfoRequestSequence) return;

      // API 검색 fallback까지 거쳐 확정된 정류장을 액션 카드에 반영
      if (selectedStation != null) {
        setState(() {
          _actionStation = selectedStation!.copyWith(stationId: stationId);
        });
      }

      final busInfoText =
          arrivals.isNotEmpty ? _formatBusInfoForMap(arrivals) : '도착 예정 버스 없음';
      _sendStationBusInfoToMap(
        stationName: stationName,
        stationType: stationType,
        busInfo: busInfoText,
      );
    } catch (e) {
      debugPrint('정류장 버스 정보 업데이트 오류: $e');
      if (mounted && requestId == _stationInfoRequestSequence) {
        _sendStationBusInfoToMap(
          stationName: stationName,
          stationType: stationType,
          busInfo: '버스 정보 조회 실패: $e',
        );
      }
    }
  }

  BusStop? _findNearestStationByNameOrDistance({
    required String stationName,
    double? latitude,
    double? longitude,
    bool preferNearby = true,
  }) {
    if (stationName.isEmpty) return null;

    if (preferNearby) {
      for (final station in _nearbyStations) {
        if (station.name == stationName) {
          return station;
        }
      }
    }

    if (latitude != null && longitude != null) {
      final nearest = _findNearestStation(latitude, longitude);
      if (nearest != null) {
        return nearest;
      }
    }

    for (final station in _routeStations) {
      if (station.stationName == stationName) {
        return BusStop(
          id: station.stationId,
          stationId: station.stationId,
          name: station.stationName,
          latitude: station.latitude,
          longitude: station.longitude,
        );
      }
    }

    return null;
  }

  bool _isValidStationId(String? stationId) {
    if (stationId == null || stationId.isEmpty) return false;
    return !stationId.startsWith('temp_') &&
        stationId != 'temp_station' &&
        !stationId.startsWith('kakao_');
  }

  // 버스 도착 정보를 지도용 Grid Layout HTML로 포맷 (노선별 중복 제거)

  String _formatBusInfoForMap(List<BusArrival> arrivals) {
    if (arrivals.isEmpty) {
      return '<span>도착 예정 버스 없음</span>';
    }

    // 노선 번호별로 가장 빠른 도착 정보만 필터링
    final Map<String, BusInfo> bestArrivals = {};
    for (final arrival in arrivals) {
      if (arrival.busInfoList.isNotEmpty) {
        final currentBest = bestArrivals[arrival.routeNo];
        final newCandidate = arrival.busInfoList.first;

        if (currentBest == null ||
            _parseTimeToMinutes(newCandidate.estimatedTime) <
                _parseTimeToMinutes(currentBest.estimatedTime)) {
          bestArrivals[arrival.routeNo] = newCandidate;
        }
      }
    }

    if (bestArrivals.isEmpty) {
      return '<span>도착 예정 버스 없음</span>';
    }

    // HTML 생성을 위해 정보 가공
    final busInfoList = bestArrivals.entries.map((entry) {
      final routeNo = entry.key;
      final busInfo = entry.value;
      String timeInfo =
          busInfo.isOutOfService ? '운행 종료' : busInfo.estimatedTime;
      return '$routeNo - $timeInfo';
    }).toList();

    // 정렬 (한글, 숫자, 영어 순으로)
    busInfoList.sort();

    final buffer = StringBuffer();
    for (final info in busInfoList) {
      // 각 정보를 div로 감싸서 CSS가 스타일을 적용하도록 함
      buffer.write('<div>$info</div>');
    }

    return buffer.toString();
  }

  // 시간 문자열을 분 단위로 변환하는 헬퍼 함수
  int _parseTimeToMinutes(String timeStr) {
    if (timeStr.isEmpty ||
        timeStr == '운행종료' ||
        timeStr == '운행 종료' ||
        timeStr == '-') {
      return 999; // 매우 큰 값으로 설정하여 우선순위 낮춤
    }

    // "곧 도착", "출발예정" 등의 특수 케이스
    if (timeStr.contains('곧') || timeStr.contains('출발예정')) {
      return 0;
    }

    // 숫자만 추출 (예: "3분 후" -> 3)
    final regex = RegExp(r'(\d+)');
    final match = regex.firstMatch(timeStr);
    if (match != null) {
      return int.tryParse(match.group(1) ?? '999') ?? 999;
    }

    return 999; // 파싱 실패 시 큰 값 반환
  }

  // 주변 정류장 검색 기능
  Future<void> _searchNearbyStations() async {
    final seedLat = _lastClickedLat ?? _currentPosition?.latitude;
    final seedLng = _lastClickedLng ?? _currentPosition?.longitude;
    if (seedLat == null || seedLng == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('현재 위치를 가져올 수 없습니다.')),
      );
      return;
    }

    await _searchNearbyStationsFromCoords(
      seedLat,
      seedLng,
      isAuto: false,
      allowFallback: false,
      showMessage: true,
      initialRadius: 2000.0,
    );
  }

  void _startBusPositionTracking() {
    if (_sampleOnly || _positionSessionEnded) return;
    if (widget.routeId == null || !_mapInitialized || !_isAppVisible) return;
    if (_precisionRequested) {
      _precision ??= (widget.trackerFactory?.call(widget.routeId!) ??
          PrecisionBusTracker(widget.routeId!))
        ..addListener(_paintPrecisionBuses);
      _precision!.start();
    }
    _syncStandardFallback();
  }

  bool get _standardNeeded {
    if (_sampleOnly || !_isAppVisible || _positionSessionEnded || !_mapInitialized) return false;
    final t = _precision;
    return needsStandardPositionFallback(
      precisionEnabled:_precisionRequested, loaded:t?.loaded ?? false,
      failed:t?.failed ?? false, listed:t?.listedVehicleCount ?? 0, located:t?.buses.length ?? 0,
    );
  }

  void _syncStandardFallback() {
    if (!mounted || !_standardNeeded) {
      _busPositionTimer?.cancel();
      _busPositionTimer = null;
      _standard = BusPositionSnapshot.empty;
      return;
    }
    if (_busPositionLoading || _busPositionTimer != null) return;
    final wait = _standardNextAt?.difference(DateTime.now()) ?? Duration.zero;
    if (wait > Duration.zero) {
      _busPositionTimer = Timer(wait, () {
        _busPositionTimer = null;
        if (mounted && _standardNeeded) unawaited(_pollStandard());
      });
    } else {
      unawaited(_pollStandard());
    }
  }

  Future<void> _pollStandard() async {
    if (!_standardNeeded || _busPositionLoading) return;
    final epoch = _positionEpoch;
    _standardNextAt = DateTime.now().add(_standard.interval);
    await _updateBusPositions();
    if (epoch != _positionEpoch || !mounted || !_standardNeeded) return;
    _standardNextAt = DateTime.now().add(_standard.interval);
    _syncStandardFallback();
  }

  Future<void> _updateBusPositions() async {
    final routeId = widget.routeId;
    if (!mounted || routeId == null || !_mapInitialized || !_isAppVisible ||
        ModalRoute.of(context)?.isCurrent == false || _busPositionLoading) {
      return;
    }
    _busPositionLoading = true;
    final epoch = _positionEpoch;
    try {
      final snapshot = await _precisionBusPositions.load(
        routeId, BusApiService().getBusPositionInfo,
      );
      if (epoch != _positionEpoch || !_standardNeeded || !mounted || !_mapInitialized || !_isAppVisible ||
          widget.routeId != routeId || ModalRoute.of(context)?.isCurrent == false) {
        return;
      }
      _standard = snapshot;
      _paintBusPositions();
    } finally {
      if (epoch == _positionEpoch) _busPositionLoading = false;
    }
  }

  // Local expiry removes old observations without fetching a new sample.
  void _paintBusPositions({bool fitSample = false}) {
    final id = widget.routeId;
    if (!mounted || !_mapInitialized || id == null) return;
    _expiryTimer?.cancel();
    final now = _positionTime;
    setState(() {
      _manual = _manual.visibleAt(now);
      _standard = _standard.visibleAt(now);
    });
    DateTime? earliest;
    final script = StringBuffer('clearBusMarkers();');
    for (final layer in [if (!_precisionActive) _standard, _manual]) {
      for (final bus in layer.buses) {
        final expiry = bus.expiresAt;
        if (expiry != null && (earliest == null || expiry.isBefore(earliest))) {
          earliest = expiry;
        }
        script.write(
          'addBusMarker(${bus.latitude}, ${bus.longitude}, '
          '${jsonEncode(bus.label)}, ${jsonEncode(id)}, ${jsonEncode(layer.source.wire)});',
        );
      }
    }
    if (fitSample && _manual.buses.length > 1) {
      script.write('(function(){const bounds=new kakao.maps.LatLngBounds();');
      for (final point in _manual.buses) {
        script.write('bounds.extend(new kakao.maps.LatLng('
            '${point.latitude},${point.longitude}));');
      }
      script.write('map.setBounds(bounds,96,48,64,48);})();');
    }
    if (earliest != null) {
      _expiryTimer = Timer(earliest.difference(now), _paintBusPositions);
    }
    unawaited(_webViewController.runJavaScript(script.toString()).catchError((Object _) {
      if (!mounted) return;
      setState(() {
        _manual = BusPositionSnapshot.empty;
        _standard = BusPositionSnapshot.empty;
      });
    }));
  }

  /// 초정밀 차량을 지도에 그린다. 지난 갱신 뒤로 지나간 도로 점들을 갱신 간격 동안
  /// 따라가게 해서 시 웹처럼 버스가 도로 위를 미끄러지듯 움직인다.
  void _paintPrecisionBuses() {
    final tracker = _precision;
    if (!mounted || !_mapInitialized || tracker == null) return;
    final buses = tracker.buses;
    final focus = widget.stopFocus;
    bool selected(PrecisionBus bus) => focus?.matches(
      tracker.routeId, bus.moveDir, bus.crfId,
    ) ?? false;
    final payload = [
      for (final bus in buses)
        {
          'id': bus.crfId,
          'selected': selected(bus),
          'label': bus.vehicleNo,
          'lat': bus.fix.latitude,
          'lng': bus.fix.longitude,
          'speed': bus.fix.speedKmh,
          'positionKey': bus.fix.posNo.toString(),
          'path': _thin(bus.recentPath, 80)
              .map((p) => [p.latitude, p.longitude])
              .toList(),
        },
    ];
    final duration = tracker.interval.inMilliseconds;
    final script = StringBuffer(
        'setPrecisionBuses(${jsonEncode(jsonEncode(payload))}, $duration);');
    final fitBuses = focus == null ? buses : buses.where(selected).toList();
    if (!_precisionFitted && fitBuses.isNotEmpty && !_hasUserInteractedWithMap) {
      _precisionFitted = true;
      script.write('(function(){const b=new kakao.maps.LatLngBounds();');
      final stop = _selectedStopCoordinates;
      if (stop != null) {
        script.write('b.extend(new kakao.maps.LatLng(${stop.$1},${stop.$2}));');
      }
      for (final bus in fitBuses) {
        script.write('b.extend(new kakao.maps.LatLng(${bus.fix.latitude},${bus.fix.longitude}));');
      }
      script.write('map.setBounds(b,120,60,140,60);})();');
    }
    unawaited(_webViewController
        .runJavaScript(script.toString())
        .catchError((Object _) {}));
    // Query the fallback only when it can actually be shown.
    _syncStandardFallback();
    _paintBusPositions();
  }

  static List<AccubusPoint> _thin(List<AccubusPoint> points, int max) {
    if (points.length <= max) return points;
    final step = points.length / max;
    return [
      for (var i = 0; i < max - 1; i++) points[(i * step).floor()],
      points.last,
    ];
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _precision?.removeListener(_paintPrecisionBuses);
    _precision?.dispose();
    _busPositionTimer?.cancel();
    _expiryTimer?.cancel();
    _searchThrottleTimer?.cancel();
    _mapLoadTimeout?.cancel();
    _mapSearchDebouncer.dispose();
    _clearRuntimeCaches();
    super.dispose();
  }
}
