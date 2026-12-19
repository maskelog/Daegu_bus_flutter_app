import 'package:daegu_bus_app/utils/bus_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('실시간 도착 캐시는 짧은 중복 요청만 막고 60초 자동 갱신은 막지 않는다', () async {
    // 홈은 60초마다 다시 조회한다. 캐시가 이보다 길면 같은 도착 시간이 계속 보인다.
    expect(BusCacheManager.cacheDurationSeconds, lessThan(60));

    final now = DateTime.now();
    SharedPreferences.setMockInitialValues({
      '${BusCacheManager.timestampPrefix}fresh': now
          .subtract(const Duration(seconds: 5))
          .millisecondsSinceEpoch,
      '${BusCacheManager.timestampPrefix}stale': now
          .subtract(const Duration(seconds: 59))
          .millisecondsSinceEpoch,
    });
    final cache = BusCacheManager.instance;
    await cache.initialize();

    expect(cache.isValidCache('fresh'), isTrue);
    expect(cache.isValidCache('stale'), isFalse);
  });
}
