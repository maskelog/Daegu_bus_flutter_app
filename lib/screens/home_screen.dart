import 'dart:async';
import 'dart:ui';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import '../main.dart' show logMessage, LogLevel;
import 'package:daegu_bus_app/widgets/home_search_bar.dart';

import 'package:daegu_bus_app/screens/alarm_screen.dart';
import 'package:daegu_bus_app/screens/map_screen.dart';
import 'package:daegu_bus_app/screens/route_map_screen.dart';
import 'package:flutter/material.dart';
import '../models/bus_stop.dart';
import '../models/bus_arrival.dart';
import '../services/api_service.dart';
import 'search_screen.dart';
import 'package:provider/provider.dart';
import '../services/alarm_service.dart';
import 'settings_screen.dart';
import 'favorites_screen.dart';
import '../models/auto_alarm.dart';
import '../models/bus_route.dart';
import '../widgets/station_loading_widget.dart';
import '../models/favorite_bus.dart';
import '../utils/favorite_bus_store.dart';
import '../utils/boarding_alarm_actions.dart';
import '../utils/favorite_stop_store.dart';
import '../utils/route_branding.dart';
import '../utils/home_search_result_sync.dart';
import 'package:permission_handler/permission_handler.dart';
import '../services/permission_service.dart';
import 'home_widgets.dart';
import '../widgets/commute_section.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late TabController _tabController;
  final TextEditingController _searchController = TextEditingController();
  bool _isLoading = true;
  String? _errorMessage;
  Timer? _refreshTimer;
  final List<BusStop> _favoriteStops = [];
  List<BusStop> _nearbyStops = [];

  /// 당겨서 새로고침할 때 출퇴근 카드의 도착 정보도 다시 불러오게 한다.
  int _commuteRefreshToken = 0;
  BusStop? _selectedStop;
  List<BusArrival> _busArrivals = [];
  int _arrivalGeneration = 0;
  final Map<String, List<BusArrival>> _stationArrivals = {};
  // 선택 정류장 외 근처·즐겨찾기 정류장은 이 간격보다 오래된 것만 다시 조회한다.
  // 60초 자동 갱신마다 정류장 전체를 조회하지 않게 한다.
  static const Duration _otherStationRefreshInterval = Duration(minutes: 5);
  final Map<String, DateTime> _otherStationLoadedAt = {};
  bool _isInForeground = true;
  final Map<String, BusRouteType> _routeTypeCache = {};
  List<FavoriteBus> _favoriteBuses = [];
  bool _mapPermissionGranted = false;
  bool _isCheckingMapPermission = true;
  BannerAd? _bannerAd;
  bool _isBannerAdLoaded = false;
  static const Set<String> _adMobKnownTestIds = {
    'ca-app-pub-3940256099942544~3347511713',
    'ca-app-pub-3940256099942544/6300978111',
    'ca-app-pub-3940256099942544/2934735716',
    'ca-app-pub-3940256099942544/2247696110',
  };

  // 실제 배포 전 ADMOB_BANNER_AD_UNIT_ID 값을 --dart-define로 전달하세요.
  static const String _bannerAdUnitId = String.fromEnvironment(
    'ADMOB_BANNER_AD_UNIT_ID',
    defaultValue: '',
  );
  static String get _resolvedBannerAdUnitId {
    final fromDotEnv = dotenv.env['ADMOB_BANNER_AD_UNIT_ID']?.trim();
    if (fromDotEnv != null && fromDotEnv.isNotEmpty) {
      return fromDotEnv;
    }
    return _bannerAdUnitId;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tabController = TabController(
        length: 4, vsync: this, initialIndex: 2); // 4 tabs: 지도, 노선도, 홈, 알람
    final alarmService = Provider.of<AlarmService>(context, listen: false);
    alarmService.initialize();
    alarmService.addListener(_onAlarmChanged);
    _initializeData();
    _checkMapPermission();
    _loadBannerAd();
  }

  void _loadBannerAd() {
    final adUnitId = _resolvedBannerAdUnitId;
    if (adUnitId.isEmpty) {
      debugPrint('AdMob 배너 ID가 설정되지 않았습니다.');
      return;
    }

    if (_adMobKnownTestIds.contains(adUnitId)) {
      debugPrint('AdMob 테스트 ID 감지됨: 배포 빌드에서 테스트 ID를 교체하세요.');
      return;
    }

    _bannerAd = BannerAd(
      adUnitId: adUnitId,
      size: AdSize.banner,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (_) {
          if (mounted) setState(() => _isBannerAdLoaded = true);
        },
        onAdFailedToLoad: (ad, error) {
          debugPrint('AdMob 배너 로드 실패: ${error.message} (code: ${error.code})');
          ad.dispose();
          _bannerAd = null;
        },
      ),
    )..load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tabController.dispose();
    Provider.of<AlarmService>(context, listen: false)
        .removeListener(_onAlarmChanged);
    _searchController.dispose();
    _refreshTimer?.cancel();
    _bannerAd?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 백그라운드에서는 자동 갱신을 멈추고, 돌아오면 바로 새로 조회한다.
    final wasInForeground = _isInForeground;
    _isInForeground = state == AppLifecycleState.resumed;
    if (!_isInForeground) {
      _refreshTimer?.cancel();
      _refreshTimer = null;
    } else if (!wasInForeground) {
      _loadBusArrivals();
    }
  }

  void _onAlarmChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _checkMapPermission() async {
    final granted = await Permission.locationWhenInUse.isGranted;
    if (!mounted) return;
    setState(() {
      _mapPermissionGranted = granted;
      _isCheckingMapPermission = false;
    });
  }

  Future<void> _initializeData() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _commuteRefreshToken++;
    });
    try {
      await _loadFavoriteBuses();
      await _loadBusArrivals();
      _setupPeriodicRefresh();
    } catch (e) {
      setState(() => _errorMessage = '버스 정보를 불러오는 데 실패했습니다: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  void _onNearbyStopsLoaded(List<BusStop> nearbyStops) {
    setState(() {
      _nearbyStops = nearbyStops;
    });
  }

  void _onFavoriteStopsLoaded(List<BusStop> favoriteStops) {
    setState(() {
      _favoriteStops.clear();
      _favoriteStops.addAll(favoriteStops);
    });
  }

  void _onSelectedStopChanged(BusStop? selectedStop) {
    setState(() {
      _selectedStop = selectedStop;
    });
    if (selectedStop != null) {
      _loadBusArrivals();
    } else {
      _busArrivals = [];
    }
  }

  void _clearSelectedStop() {
    if (!mounted) return;
    setState(() {
      _selectedStop = null;
      _busArrivals = [];
      _errorMessage = null;
    });
    _setupPeriodicRefresh();
  }

  bool _isFavoriteStop(BusStop stop) =>
      _favoriteStops.any((item) => item.id == stop.id);

  Future<void> _toggleFavoriteStop(BusStop stop) async {
    if (_isFavoriteStop(stop)) {
      await _removeFavoriteStop(stop);
      return;
    }
    try {
      final updatedStops = [..._favoriteStops, stop.copyWith(isFavorite: true)];
      await FavoriteStopStore.save(updatedStops);

      if (!mounted) return;
      setState(() {
        _favoriteStops
          ..clear()
          ..addAll(updatedStops);
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${stop.name} 즐겨찾기에 추가되었습니다'),
          action: SnackBarAction(
            label: '확인',
            onPressed: () {},
          ),
        ),
      );
    } catch (e) {
      logMessage('즐겨찾기 추가 오류: $e', level: LogLevel.error);
    }
  }

  Future<void> _removeFavoriteStop(BusStop stop) async {
    try {
      final updatedStops =
          _favoriteStops.where((item) => item.id != stop.id).toList();
      await FavoriteStopStore.save(updatedStops);

      if (!mounted) return;
      setState(() {
        _favoriteStops
          ..clear()
          ..addAll(updatedStops);
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${stop.name} 즐겨찾기가 해제되었습니다'),
          action: SnackBarAction(
            label: '확인',
            onPressed: () {},
          ),
        ),
      );
    } catch (e) {
      logMessage('즐겨찾기 제거 오류: $e', level: LogLevel.error);
    }
  }

  Future<void> _loadFavoriteBuses() async {
    final loaded = await FavoriteBusStore.load();
    if (!mounted) return;
    setState(() {
      _favoriteBuses = loaded;
    });
    _loadFavoriteBusArrivals();
  }

  Future<void> _loadFavoriteBusArrivals() async {
    final stationIds = _favoriteBuses
        .map((bus) => bus.stationId)
        .where((id) => id.isNotEmpty)
        .toSet();
    for (final stationId in stationIds) {
      if (_stationArrivals.containsKey(stationId)) {
        continue;
      }
      try {
        final arrivals = await ApiService.getStationInfo(stationId);
        if (mounted) {
          setState(() => _stationArrivals[stationId] = arrivals);
        }
      } catch (e) {
        if (mounted) {
          setState(() => _stationArrivals[stationId] = <BusArrival>[]);
        }
      }
    }
  }

  bool _isFavoriteBus(FavoriteBus bus) {
    return _favoriteBuses.any((item) => item.key == bus.key);
  }

  Future<void> _toggleFavoriteBus(BusStop stop, BusArrival arrival) async {
    final stationId = stop.stationId ?? stop.id;
    final favorite = FavoriteBus(
      stationId: stationId,
      stationName: stop.name,
      routeId: arrival.routeId,
      routeNo: arrival.routeNo,
    );
    final isAlreadyFavorite = _isFavoriteBus(favorite);
    final updated = FavoriteBusStore.toggle(_favoriteBuses, favorite);
    await FavoriteBusStore.save(updated);
    if (!mounted) return;
    setState(() {
      _favoriteBuses = updated;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(isAlreadyFavorite
            ? '${favorite.routeNo}번 버스 즐겨찾기를 해제했습니다.'
            : '${favorite.routeNo}번 버스를 즐겨찾기에 추가했습니다.'),
      ),
    );
  }

  Future<void> _loadBusArrivals() async {
    // 근처 정류장 자동 선택·검색·알람 칩 등 어느 경로로 정류장이 정해져도
    // 60초 자동 갱신이 돌게 한다. 정류장이 없으면 타이머를 멈춘다.
    _setupPeriodicRefresh();
    if (!mounted) return;
    final generation = ++_arrivalGeneration;
    final stop = _selectedStop;
    if (stop == null) {
      setState(() {
        _busArrivals = [];
        _isLoading = false;
      });
      return;
    }
    // A → B → A 또는 당겨서 새로고침 중에도 최신 정류장 요청만 반영한다.
    bool isCurrent() => mounted && generation == _arrivalGeneration &&
        identical(stop, _selectedStop);
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final arrivals = await ApiService.getStationInfo(stop.stationId ?? stop.id);
      if (!isCurrent()) return;
      setState(() {
        _stationArrivals[stop.id] = arrivals;
        _busArrivals = arrivals;
        _isLoading = false;
      });
      _loadRouteDetailsInBackground(arrivals);
      _loadOtherStationsInBackground();
    } catch (e) {
      if (!isCurrent()) return;
      setState(() {
        _isLoading = false;
        _errorMessage = '버스 도착 정보를 불러오는 데 실패했습니다: $e';
      });
    }
  }

  Future<void> _loadRouteDetailsInBackground(List<BusArrival> arrivals) async {
    try {
      final routeIds = arrivals.map((a) => a.routeId).toSet();
      final missingRouteIds =
          routeIds.where((id) => !_routeTypeCache.containsKey(id)).toList();

      if (missingRouteIds.isEmpty) return;

      const routeBatchSize = 5;
      final List<MapEntry<String, BusRouteType>?> results = [];
      for (int i = 0; i < missingRouteIds.length; i += routeBatchSize) {
        final batch = missingRouteIds.skip(i).take(routeBatchSize);
        final batchResults = await Future.wait(
          batch.map((id) async {
            try {
              final route = await ApiService.getBusRouteDetails(id);
              return route != null ? MapEntry(id, route.getRouteType()) : null;
            } catch (e) {
              return null;
            }
          }),
        );
        results.addAll(batchResults);
        if (i + routeBatchSize < missingRouteIds.length) {
          await Future.delayed(const Duration(milliseconds: 100));
        }
      }

      final newTypes = <String, BusRouteType>{};
      for (final entry in results) {
        if (entry != null) newTypes[entry.key] = entry.value;
      }
      if (newTypes.isNotEmpty && mounted) {
        setState(() {
          _routeTypeCache.addAll(newTypes);
        });
      }
    } catch (e) {
      logMessage('백그라운드 로드 실패: $e', level: LogLevel.error);
    }
  }

  void _loadOtherStationsInBackground() {
    Future.microtask(() async {
      final allStops = [..._nearbyStops, ..._favoriteStops];
      final now = DateTime.now();
      final otherStops = allStops
          .where(
              (stop) => _selectedStop == null || stop.id != _selectedStop!.id)
          .where((stop) {
        final loadedAt = _otherStationLoadedAt[stop.id];
        return loadedAt == null ||
            now.difference(loadedAt) >= _otherStationRefreshInterval;
      }).toList();
      const batchSize = 5;
      for (int i = 0; i < otherStops.length; i += batchSize) {
        final batch = otherStops.skip(i).take(batchSize);
        await Future.wait(batch.map((stop) async {
          try {
            final stationId = stop.stationId ?? stop.id;
            if (stationId.isNotEmpty) {
              final arrivals = await ApiService.getStationInfo(stationId);
              _otherStationLoadedAt[stop.id] = DateTime.now();
              if (mounted) {
                setState(() => _stationArrivals[stop.id] = arrivals);
              }
            }
          } catch (e) {
            if (mounted) {
              setState(() => _stationArrivals[stop.id] = <BusArrival>[]);
            }
          }
        }));
        await Future.delayed(const Duration(milliseconds: 150));
      }
    });
  }

  void _setupPeriodicRefresh() {
    if (_selectedStop == null || !_isInForeground) {
      _refreshTimer?.cancel();
      _refreshTimer = null;
      return;
    }
    // 타이머 콜백도 _loadBusArrivals를 부르므로, 돌고 있는 타이머는 그대로 둔다.
    if (_refreshTimer?.isActive ?? false) return;
    _refreshTimer = Timer.periodic(
        const Duration(seconds: 60), (timer) => _loadBusArrivals());
  }

  Color _getBusColor(
      BuildContext context, BusArrival arrival, bool isLowFloor) {
    final branding = resolveRouteBranding(routeNo: arrival.routeNo);
    if (branding != null) {
      return branding.backgroundColor;
    }

    final routeType = _routeTypeCache[arrival.routeId];
    if (routeType == BusRouteType.express) {
      return const Color(0xFFE60012);
    }
    if (isLowFloor) {
      return const Color(0xFF2196F3);
    }
    return Theme.of(context).colorScheme.primary;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    const bannerHeight = 50.0; // AdSize.banner 표준 높이 - 광고 미표시 시에도 공간 유지
    const navBottomOffset = bannerHeight + 8.0;

    return Scaffold(
      backgroundColor: colorScheme.surface,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: HomeSearchBar(
                hintText:
                    _tabController.index == 1 ? '버스 노선 번호 검색' : '버스 또는 정류장 검색',
                onSearchTap: () async {
                  HapticFeedback.lightImpact();
                  final isRouteTab = _tabController.index == 1;
                  final result = await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => SearchScreen(
                        favoriteStops: _favoriteStops,
                        routesOnly: isRouteTab,
                      ),
                    ),
                  );
                  if (!mounted) return;

                  final syncData = await HomeSearchResultSync.resolve(result);
                  if (!mounted) return;

                  setState(() {
                    _favoriteStops
                      ..clear()
                      ..addAll(syncData.favoriteStops);
                    if (syncData.selectedStop != null) {
                      _selectedStop = syncData.selectedStop;
                    }
                  });

                  if (syncData.selectedStop != null) {
                    _loadBusArrivals();
                  }
                },
                onSettingsTap: () {
                  HapticFeedback.lightImpact();
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const SettingsScreen(),
                    ),
                  );
                },
                onFavoritesEditTap: () {
                  HapticFeedback.lightImpact();
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => FavoritesScreen(
                        favoriteBuses: _favoriteBuses,
                        onFavoritesUpdated: (updated) {
                          if (!mounted) return;
                          setState(() {
                            _favoriteBuses = updated;
                          });
                        },
                      ),
                    ),
                  );
                },
              ),
            ),
            Expanded(
              child: Stack(
                children: [
                  AnimatedBuilder(
                    animation: _tabController,
                    builder: (context, _) => IndexedStack(
                      index: _tabController.index,
                      children: [
                        _tabController.index == 0
                            ? _buildMapScreen()
                            : const SizedBox.shrink(),
                        _tabController.index == 1
                            ? _buildMapTab()
                            : const SizedBox.shrink(),
                        _buildHomeTab(),
                        _buildAlarmTab(),
                      ],
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: navBottomOffset,
                    child: Center(
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 16),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(28),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withAlpha(38),
                              blurRadius: 20,
                              offset: const Offset(0, 8),
                            ),
                            BoxShadow(
                              color: colorScheme.primary.withAlpha(26),
                              blurRadius: 30,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(28),
                          child: BackdropFilter(
                            filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 5, vertical: 5),
                              decoration: BoxDecoration(
                                color: colorScheme.surface.withAlpha(242),
                                borderRadius: BorderRadius.circular(28),
                                border: Border.all(
                                  color: colorScheme.outline.withAlpha(51),
                                  width: 1,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _buildNavItem(
                                    icon: Icons.map_rounded,
                                    label: '지도',
                                    index: 0,
                                    colorScheme: colorScheme,
                                  ),
                                  _buildNavItem(
                                    icon: Icons.route_rounded,
                                    label: '노선도',
                                    index: 1,
                                    colorScheme: colorScheme,
                                  ),
                                  _buildNavItem(
                                    icon: Icons.home_rounded,
                                    label: '홈',
                                    index: 2,
                                    colorScheme: colorScheme,
                                  ),
                                  _buildNavItem(
                                    icon: Icons.notifications_active_rounded,
                                    label: '알람',
                                    index: 3,
                                    colorScheme: colorScheme,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: SizedBox(
                      height: bannerHeight,
                      child: (_isBannerAdLoaded && _bannerAd != null)
                          ? AdWidget(ad: _bannerAd!)
                          : Container(
                              color: Theme.of(context)
                                  .colorScheme
                                  .surfaceContainerHighest,
                              child: Center(
                                child: Text(
                                  'AD',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant
                                        .withAlpha(128),
                                    letterSpacing: 1.5,
                                  ),
                                ),
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHomeTab() {
    final alarms = Provider.of<AlarmService>(context).activeAlarms;
    final colorScheme = Theme.of(context).colorScheme;
    return RefreshIndicator(
      onRefresh: _initializeData,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          _buildAutoAlarmChips(alarms),
          const SizedBox(height: 8),
          HomeSectionHeader(
            title: '출퇴근',
            icon: Icons.commute_rounded,
            iconColor: colorScheme.primary,
          ),
          const SizedBox(height: 8),
          CommuteSection(
            suggestions: [
              for (final stop in _favoriteStops) stop.copyWith(isFavorite: true),
              ..._nearbyStops,
            ],
            nearestStop: _nearbyStops.isNotEmpty ? _nearbyStops.first : null,
            refreshToken: _commuteRefreshToken,
          ),
          const SizedBox(height: 12),
          StationLoadingWidget(
            onNearbyStopsLoaded: _onNearbyStopsLoaded,
            onFavoriteStopsLoaded: _onFavoriteStopsLoaded,
            onSelectedStopChanged: _onSelectedStopChanged,
            selectedStop: _selectedStop,
            favoriteStops: _favoriteStops,
            showSelectors: false,
          ),
          const SizedBox(height: 12),
          // Nearby \uac1c\uc18c\uc804 section with improved design
          HomeSectionHeader(
            title: '근처 정류장',
            icon: Icons.location_on_rounded,
            iconColor: colorScheme.tertiary,
          ),
          const SizedBox(height: 8),
          HomeNearbyStopsRow(
            nearbyStops: _nearbyStops,
            maxItems: 8,
            selectedStop: _selectedStop,
            stationArrivals: _stationArrivals,
            onStopSelected: _onSelectedStopChanged,
          ),
          // 즐겨찾기 정류장 섹션
          if (_favoriteStops.isNotEmpty) ...[
            const SizedBox(height: 16),
            const HomeSectionHeader(
              title: '즐겨찾기 정류장',
              icon: Icons.bookmark_rounded,
              iconColor: Colors.amber,
            ),
            const SizedBox(height: 8),
            HomeFavoriteStopsRow(
              favoriteStops: _favoriteStops,
              maxItems: 4,
              selectedStop: _selectedStop,
              stationArrivals: _stationArrivals,
              onStopSelected: _onSelectedStopChanged,
              onRemoveFavorite: _removeFavoriteStop,
            ),
          ],
          const SizedBox(height: 20),
          // 즐겨찾기 버스 섹션
          HomeSectionHeader(
            title: '즐겨찾기 버스',
            icon: Icons.star_rounded,
            iconColor: colorScheme.primary,
          ),
          const SizedBox(height: 8),
          HomeFavoriteBusList(
            favoriteBuses: _favoriteBuses,
            stationArrivals: _stationArrivals,
            getBusColor: _getBusColor,
            isFavoriteBus: _isFavoriteBus,
            onToggleFavorite: _toggleFavoriteBus,
            onAlarmTap: _handleAlarmClick,
          ),
          const SizedBox(height: 12),
          HomeMainStationCard(
            selectedStop: _selectedStop,
            isLoading: _isLoading,
            errorMessage: _errorMessage,
            busArrivals: _busArrivals,
            onClearSelectedStop: _clearSelectedStop,
            isFavoriteStop:
                _selectedStop != null && _isFavoriteStop(_selectedStop!),
            onToggleFavoriteStop: () {
              final stop = _selectedStop;
              if (stop != null) _toggleFavoriteStop(stop);
            },
            getBusColor: _getBusColor,
            isFavoriteBus: _isFavoriteBus,
            onToggleFavorite: _toggleFavoriteBus,
            onAlarmTap: _handleAlarmClick,
          ),
          const SizedBox(height: 100),
        ],
      ),
    );
  }

  Widget _buildMapTab() {
    return SafeArea(
      top: true,
      bottom: false,
      child: RouteMapScreen(
        showHeader: false,
        onShowStationOnHome: (stop) {
          _tabController.animateTo(2); // 홈 탭
          _onSelectedStopChanged(stop);
        },
      ),
    );
  }

  Widget _buildMapScreen() {
    if (_isCheckingMapPermission) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_mapPermissionGranted) {
      // 광고(50) + 갭(8) + 네브바 높이(icon24+text12+spacing2+padding18+container10 = 66) = 124
      const double mapBottomInset = 124.0;
      return MapScreen(
        bottomInset: mapBottomInset,
        initialNearbyStations: _nearbyStops,
        onShowStationOnHome: (stop) {
          _tabController.animateTo(2); // 홈 탭
          _onSelectedStopChanged(stop);
        },
      );
    }
    return _buildMapRestrictedView();
  }

  Widget _buildMapRestrictedView() {
    final theme = Theme.of(context);
    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.location_off_rounded,
                size: 56,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(height: 16),
              Text(
                '위치 권한이 필요합니다',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                '지도 기능은 위치 권한이 허용된 경우에만 사용할 수 있어요.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  OutlinedButton(
                    onPressed: () async {
                      await openAppSettings();
                      _checkMapPermission();
                    },
                    child: const Text('설정 열기'),
                  ),
                  const SizedBox(width: 12),
                  FilledButton(
                    onPressed: () async {
                      await PermissionService.requestLocationPermission();
                      _checkMapPermission();
                    },
                    child: const Text('권한 허용'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAlarmTab() {
    return AlarmScreen(isVisible: _tabController.index == 3);
  }

  // Material 3 Expressive Floating Navigation Item
  Widget _buildNavItem({
    required IconData icon,
    required String label,
    required int index,
    required ColorScheme colorScheme,
  }) {
    final isSelected = _tabController.index == index;

    return Expanded(
      child: GestureDetector(
        onTap: () {
          HapticFeedback.lightImpact();
          setState(() {
            _tabController.animateTo(index);
          });
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
          margin: const EdgeInsets.symmetric(horizontal: 4),
          padding: const EdgeInsets.symmetric(
              vertical: 9, horizontal: 8), // Reduced padding
          decoration: BoxDecoration(
            color:
                isSelected ? colorScheme.primaryContainer : Colors.transparent,
            borderRadius:
                BorderRadius.circular(20), // Slightly reduced inner radius
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedScale(
                scale: isSelected ? 1.1 : 1.0,
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOutCubic,
                child: Icon(
                  icon,
                  color: isSelected
                      ? colorScheme.onPrimaryContainer
                      : colorScheme.onSurfaceVariant,
                  size: 24, // Reduced icon size
                ),
              ),
              const SizedBox(height: 2), // Reduced gap
              AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 300),
                style: TextStyle(
                  fontSize: isSelected ? 12 : 11,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected
                      ? colorScheme.onPrimaryContainer
                      : colorScheme.onSurfaceVariant,
                ),
                child: Text(label),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAutoAlarmChips(List<dynamic> alarms) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (alarms.isEmpty)
            const SizedBox.shrink()
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.start,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: alarms.whereType<AutoAlarm>().map((alarm) {
                    final isSelected = _selectedStop?.name == alarm.stationName;
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                                '${alarm.routeNo}  ${alarm.hour.toString().padLeft(2, '0')}:${alarm.minute.toString().padLeft(2, '0')}',
                                style: TextStyle(
                                  color: isSelected
                                      ? colorScheme.onPrimary
                                      : colorScheme.onSurface,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                )),
                            Text(alarm.stationName,
                                style: TextStyle(
                                  color: isSelected
                                      ? colorScheme.onPrimary
                                      : colorScheme.onSurface,
                                  fontSize: 11,
                                )),
                            Text(
                              alarm.repeatDays
                                  .map((d) => [
                                        "Mon",
                                        "Tue",
                                        "Wed",
                                        "Thu",
                                        "Fri",
                                        "Sat",
                                        "Sun"
                                      ][d - 1])
                                  .join(","),
                              style: TextStyle(
                                color: isSelected
                                    ? colorScheme.onPrimary
                                    : colorScheme.onSurfaceVariant,
                                fontSize: 10,
                              ),
                            ),
                          ],
                        ),
                        selected: isSelected,
                        onSelected: (_) {
                          final allStops = [..._favoriteStops, ..._nearbyStops];
                          final match = allStops.firstWhere(
                            (s) => s.name == alarm.stationName,
                            orElse: () => BusStop(
                                id: alarm.stationId,
                                name: alarm.stationName,
                                isFavorite: false),
                          );
                          setState(() => _selectedStop = match);
                          _loadBusArrivals();
                        },
                        selectedColor: colorScheme.primary,
                        backgroundColor: colorScheme.surfaceContainerHighest,
                        side: BorderSide(
                          color: isSelected
                              ? colorScheme.primary
                              : colorScheme.outlineVariant,
                          width: isSelected ? 2 : 1,
                        ),
                        labelPadding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 2, vertical: 1),
                        showCheckmark: false,
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _handleAlarmClick(BusArrival arrival, String stationId,
      String stationName, bool hasAlarm) async {
    await BoardingAlarmActions.toggle(
      context,
      alarmService: Provider.of<AlarmService>(context, listen: false),
      busNo: arrival.routeNo,
      stationName: stationName,
      routeId: arrival.routeId,
      stationId: stationId,
      bus: arrival.firstBus,
      hasAlarm: hasAlarm,
    );
  }
}
