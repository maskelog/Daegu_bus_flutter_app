import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:daegu_bus_app/services/accubus_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

// A simulated origin, never a socket. Each URL is produced by the actual tracker.
class _Origin {
  _Origin(this.tester, this.ids);
  final WidgetTester tester;
  final List<String> ids;
  final detailIds = <String>[];
  int lists = 0;
  int inFlight = 0;
  int peak = 0;
  int listStatus = 200;
  int detailStatus = 200;
  String? retryAfter;
  Completer<void>? listGate;
  Completer<void>? detailGate;

  PrecisionBusTracker tracker() => PrecisionBusTracker(
    'r',
    api: AccubusApi(client: MockClient(_respond)),
    now: tester.binding.clock.now,
  );

  Future<http.Response> _respond(http.Request request) async {
    final path = request.url.pathSegments;
    if (path.contains('pos')) {
      if (path.last != 'r') throw StateError('Unexpected route: $path');
      lists++;
      if (listGate case final gate?) await gate.future;
      return _response([
        for (final id in ids) {'routeId': 'r', 'crfId': id},
      ], status: listStatus);
    }
    if (!path.contains('vhcPos')) throw StateError('Unexpected path: $path');
    final id = path.last;
    detailIds.add(id);
    inFlight++;
    if (inFlight > peak) peak = inFlight;
    try {
      if (detailGate case final gate?) await gate.future;
      final kst = tester.binding.clock.now().toUtc().add(
        const Duration(hours: 9),
      );
      String two(int n) => n.toString().padLeft(2, '0');
      return _response({
        'crfId': id,
        'routeId': 'r',
        'gpsTm': '${two(kst.hour)}${two(kst.minute)}${two(kst.second)}',
        'posNo': 1,
        'vertexList': [
          {
            'xPos': 128.6,
            'yPos': 35.9,
            'linkId': 'L',
            'linkSeq': 1,
            'vertexSeq': 1,
          },
        ],
      }, status: detailStatus);
    } finally {
      inFlight--;
    }
  }

  http.Response _response(Object body, {int status = 200}) => http.Response(
    jsonEncode({
      'header': {'success': true},
      'body': body,
    }),
    status,
    headers: {
      if (status != 200 && retryAfter != null) 'retry-after': retryAfter!,
    },
  );
}

void main() {
  testWidgets('정상 9대, 1분 [0,60): 목록 2회, 상세 108회; 중지 후 요청 0회', (tester) async {
    final origin = _Origin(tester, List.generate(9, (i) => 'v$i'));
    final tracker = origin.tracker();
    try {
      tracker.start();
      await tester.pump();
      for (var i = 1; i < 12; i++) {
        await tester.pump(const Duration(seconds: 5));
      }
      expect(origin.lists, 2);
      expect(origin.detailIds, hasLength(108));
      tracker.stop();
      await tester.pump(const Duration(minutes: 1));
      expect(origin.lists, 2);
      expect(origin.detailIds, hasLength(108));
    } finally {
      tracker.dispose();
    }
  });

  testWidgets('중복을 제거한 뒤 최대 40대 조회하고, 동시에 보내는 상세는 최대 4건', (tester) async {
    final roster = [
      for (var i = 0; i < 60; i++) ...['v$i', 'v$i'],
    ];
    final origin = _Origin(tester, roster)..detailGate = Completer<void>();
    final tracker = origin.tracker();
    try {
      tracker.start();
      await tester.pump();
      final firstWave = origin.inFlight;
      origin.detailGate!.complete();
      await tester.pump();
      expect(firstWave, inInclusiveRange(1, 4));
      expect(origin.peak, lessThanOrEqualTo(4));
      expect(origin.lists, 1);
      expect(origin.detailIds, hasLength(40));
      expect(origin.detailIds.toSet(), hasLength(40));
    } finally {
      tracker.dispose();
    }
  });

  testWidgets('중지하면 이미 보낸 응답만 마치고 대기 중인 차량은 조회하지 않는다', (tester) async {
    final origin = _Origin(tester, List.generate(40, (i) => 'v$i'))
      ..detailGate = Completer<void>();
    final tracker = origin.tracker();
    try {
      tracker.start();
      await tester.pump();
      final started = origin.detailIds.length;
      tracker.stop();
      origin.detailGate!.complete();
      await tester.pump();
      await tester.pump(const Duration(minutes: 2));
      expect(started, inInclusiveRange(1, 4));
      expect(origin.lists, 1);
      expect(origin.detailIds, hasLength(started));
    } finally {
      tracker.dispose();
    }
  });

  testWidgets('노선 목록 응답이 중지 뒤 도착하면 상세는 0회', (tester) async {
    final origin = _Origin(tester, List.generate(40, (i) => 'v$i'))
      ..listGate = Completer<void>();
    final tracker = origin.tracker();
    try {
      tracker.start();
      await tester.pump();
      expect(origin.lists, 1);
      tracker.stop();
      origin.listGate!.complete();
      await tester.pump();
      await tester.pump(const Duration(minutes: 2));
      expect(origin.lists, 1);
      expect(origin.detailIds, isEmpty);
    } finally {
      tracker.dispose();
    }
  });

  testWidgets('목록 장애: 10·20·40·60초 간격, 복구하면 5초 상세 갱신 재개', (tester) async {
    final origin = _Origin(tester, ['v1'])..listStatus = 503;
    final tracker = origin.tracker();
    try {
      tracker.start();
      await tester.pump();
      var expectedAttempts = 1;
      for (final gap in [10, 20, 40, 60, 60]) {
        await tester.pump(Duration(seconds: gap - 1));
        expect(origin.lists, expectedAttempts);
        expect(origin.detailIds, isEmpty);
        if (expectedAttempts == 5) origin.listStatus = 200;
        await tester.pump(const Duration(seconds: 1));
        expect(origin.lists, ++expectedAttempts);
      }
      expect(origin.detailIds, ['v1']);
      await tester.pump(const Duration(seconds: 5));
      expect(origin.lists, 6);
      expect(origin.detailIds, ['v1', 'v1']);
    } finally {
      tracker.dispose();
    }
  });

  for (final status in [429, 503]) {
    testWidgets('상세 $status: 대기 차량을 보내지 않고 Retry-After까지 재개하지 않는다', (
      tester,
    ) async {
      final origin = _Origin(tester, List.generate(40, (i) => 'v$i'))
        ..detailStatus = status
        ..retryAfter = status == 429
            ? '120'
            : HttpDate.format(
                tester.binding.clock.now().toUtc().add(
                  const Duration(seconds: 120),
                ),
              );
      final tracker = origin.tracker();
      try {
        tracker.start();
        await tester.pump();
        final rejected = origin.detailIds.length;
        expect(rejected, inInclusiveRange(1, 4));
        expect(origin.lists, 1);
        // Switching off/on and a manual refresh must not ignore the origin's delay.
        tracker.stop();
        tracker.start();
        await tracker.refreshNow();
        await tester.pump(const Duration(seconds: 119));
        expect(origin.detailIds, hasLength(rejected));
        expect(origin.lists, 1);
        origin.detailStatus = 200;
        await tester.pump(const Duration(seconds: 1));
        expect(origin.lists, 2);
        expect(origin.detailIds, hasLength(rejected + 40));
      } finally {
        tracker.dispose();
      }
    });
  }
}
