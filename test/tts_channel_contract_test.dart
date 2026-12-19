import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Dart가 tts 채널로 부르는 메서드는 네이티브 TtsChannelHandler가 모두 처리한다', () {
    // simple_tts_helper.dart는 알람 설정 안내·중지에 쓰이는 실제 TTS 경로다.
    // 처리기가 없으면 MissingPluginException으로 이어폰 연결이 항상 "연결 안됨"이
    // 되어 이어폰 전용 모드에서 안내가 나오지 않는다.
    final helper = File('lib/utils/simple_tts_helper.dart').readAsStringSync();
    final called =
        RegExp(r"_ttsChannel\.invokeMethod(?:<\w+>)?\('(\w+)'")
            .allMatches(helper)
            .map((m) => m.group(1)!)
            .toSet()
          // _speakNative가 TtsSwitcher를 통해 같은 채널로 호출한다.
          ..add('isHeadphoneConnected');

    final handler = File(
      'android/app/src/main/kotlin/com/devground/daegubus/channels/TtsChannelHandler.kt',
    ).readAsStringSync();

    expect(called, containsAll(['speakTTS', 'stopTTS', 'getAudioOutputMode']));
    for (final method in called) {
      expect(handler, contains('"$method" ->'), reason: '$method 처리기 없음');
    }
  });
}
