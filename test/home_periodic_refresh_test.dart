import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _methodBody(String source, String signature) {
  final start = source.indexOf(signature);
  expect(start, isNot(-1), reason: '$signature 를 찾지 못함');
  final open = source.indexOf('{', start);
  var depth = 0;
  for (var i = open; i < source.length; i++) {
    if (source[i] == '{') depth++;
    if (source[i] == '}') {
      depth--;
      if (depth == 0) return source.substring(open, i + 1);
    }
  }
  fail('$signature 본문이 닫히지 않음');
}

void main() {
  final source = File('lib/screens/home_screen.dart').readAsStringSync();

  test('정류장 도착 정보를 불러올 때마다 60초 자동 갱신을 보장한다', () {
    // 앱 시작 뒤 위치를 받아 근처 정류장이 선택되거나, 검색·알람 칩으로 정류장을
    // 고르면 _initializeData를 거치지 않는다. 이때도 자동 갱신이 돌아야 한다.
    final body = _methodBody(source, 'Future<void> _loadBusArrivals()');
    expect(body, contains('_setupPeriodicRefresh();'));
  });

  test('자동 갱신 타이머는 이미 돌고 있으면 다시 만들지 않고, 정류장이 없으면 멈춘다', () {
    final body = _methodBody(source, 'void _setupPeriodicRefresh()');
    expect(body, contains('_refreshTimer?.isActive'));
    expect(body, contains('_refreshTimer?.cancel()'));
    expect(body, contains('const Duration(seconds: 60)'));
    expect(body, contains('!_isInForeground'));
  });

  test('백그라운드로 가면 자동 갱신을 멈추고 돌아오면 바로 다시 조회한다', () {
    expect(source, contains('WidgetsBindingObserver'));
    expect(source, contains('WidgetsBinding.instance.addObserver(this)'));
    expect(source, contains('WidgetsBinding.instance.removeObserver(this)'));
    final body = _methodBody(
      source,
      'void didChangeAppLifecycleState(AppLifecycleState state)',
    );
    expect(body, contains('_refreshTimer?.cancel()'));
    expect(body, contains('_loadBusArrivals()'));
  });

  test('선택 정류장 외 정류장은 5분 지난 것만 다시 조회한다', () {
    // 실시간 캐시가 짧아져 60초 갱신마다 근처·즐겨찾기 정류장 전체를 조회하지 않게 한다.
    expect(
      source,
      contains('_otherStationRefreshInterval = Duration(minutes: 5)'),
    );
    final body = _methodBody(source, 'void _loadOtherStationsInBackground()');
    expect(body, contains('_otherStationLoadedAt[stop.id]'));
    expect(body, contains('>= _otherStationRefreshInterval'));
  });
}
