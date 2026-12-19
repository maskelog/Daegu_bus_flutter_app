import 'package:daegu_bus_app/models/bus_arrival.dart';
import 'package:daegu_bus_app/models/bus_stop.dart';
import 'package:daegu_bus_app/models/precision_stop_focus.dart';
import 'package:daegu_bus_app/screens/map_screen.dart';
import 'package:daegu_bus_app/services/accubus_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

class _Navigation extends PlatformNavigationDelegate {
  _Navigation(super.params) : super.implementation();
  late PageEventCallback finished;
  @override
  Future<void> setOnPageFinished(PageEventCallback callback) async {
    finished = callback;
  }

  @override
  Future<void> setOnPageStarted(PageEventCallback callback) async {}
  @override
  Future<void> setOnWebResourceError(WebResourceErrorCallback callback) async {}
}

class _Controller extends PlatformWebViewController {
  _Controller(super.params) : super.implementation();
  late _Navigation navigation;
  late JavaScriptChannelParams channel;
  final scripts = <String>[];
  @override
  Future<void> setJavaScriptMode(JavaScriptMode mode) async {}
  @override
  Future<void> setOnConsoleMessage(
    void Function(JavaScriptConsoleMessage) callback,
  ) async {}
  @override
  Future<void> addJavaScriptChannel(JavaScriptChannelParams params) async {
    channel = params;
  }

  @override
  Future<void> setPlatformNavigationDelegate(
    PlatformNavigationDelegate delegate,
  ) async {
    navigation = delegate as _Navigation;
  }

  @override
  Future<void> runJavaScript(String script) async {
    scripts.add(script);
  }

  @override
  Future<void> loadHtmlString(String html, {String? baseUrl}) async {}
  void emit(String type) => channel.onMessageReceived(
    JavaScriptMessage(message: '{"type":"$type","data":{}}'),
  );
}

class _Surface extends PlatformWebViewWidget {
  _Surface(super.params) : super.implementation();
  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

class _Web extends WebViewPlatform {
  late _Controller instance;
  @override
  PlatformWebViewController createPlatformWebViewController(
    PlatformWebViewControllerCreationParams p,
  ) => instance = _Controller(p);
  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(
    PlatformNavigationDelegateCreationParams p,
  ) => _Navigation(p);
  @override
  PlatformWebViewWidget createPlatformWebViewWidget(
    PlatformWebViewWidgetCreationParams p,
  ) => _Surface(p);
}

void main() {
  testWidgets('지도: 화면 잠금·HOME 후에는 사용자 재개 전 도시 서버 요청 없음', (tester) async {
    final web = _Web();
    final previous = WebViewPlatform.instance;
    WebViewPlatform.instance = web;
    addTearDown(() {
      if (previous != null) WebViewPlatform.instance = previous;
    });
    dotenv.loadFromString(
      envString: 'KAKAO_JS_API_KEY=offline-test-placeholder-12345',
    );
    addTearDown(dotenv.clean);
    var requests = 0;
    var standardRequests = 0;
    const api = MethodChannel('com.devground.daegubus/bus_api');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(api, (call) async {
      if (call.method == 'getBusPositionInfo') {
        standardRequests++;
        return '{}';
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(api, null));
    final stop = BusStop(
      id: '7021020000',
      name: '경대교건너',
      latitude: 35.9,
      longitude: 128.6,
    );
    final focus = PrecisionStopFocus.fromArrival(
      stop,
      BusArrival(
        routeId: '3000304001',
        routeNo: '304',
        direction: '1',
        busInfoList: [],
      ),
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      MaterialApp(
        home: MapScreen(
          routeId: focus.routeId,
          stopFocus: focus,
          trackerFactory: (id) => PrecisionBusTracker(
            id,
            now: tester.binding.clock.now,
            api: AccubusApi(
              client: MockClient((r) async {
                requests++;
                return http.Response(
                  '{"header":{"success":true},"body":[]}',
                  200,
                );
              }),
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    web.instance.navigation.finished('http://localhost/');
    web.instance.emit('mapLoaded');
    web.instance.emit('mapReady');
    await tester.pump();
    expect(requests, 1);
    expect(standardRequests, 0);
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
      await tester.pump(const Duration(seconds: 35));
    }
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(minutes: 2));
    expect(requests, 1);
    expect(standardRequests, 0);
    final resume = find.text('초정밀 다시 켜기');
    expect(resume, findsOneWidget);
    expect(
      web.instance.scripts.any((s) => s.contains('clearBusMarkers()')),
      isTrue,
    );
    await tester.tap(resume);
    await tester.pump();
    expect(requests, 2);
    expect(standardRequests, 0);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.detached);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(minutes: 2));
    expect(requests, 2);
    expect(standardRequests, 0);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });
}
