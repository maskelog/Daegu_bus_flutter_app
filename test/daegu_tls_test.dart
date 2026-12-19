import 'dart:io';

import 'package:daegu_bus_app/utils/daegu_tls.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('대구 버스 서버 TLS 신뢰 설정', () {
    test('공개 인증서가 모두 읽혀 SecurityContext를 만든다', () {
      expect(daeguSecurityContext, returnsNormally);
      expect(daeguTrustedCertificates, hasLength(3));
      for (final pem in daeguTrustedCertificates) {
        expect(pem.trim(), startsWith('-----BEGIN CERTIFICATE-----'));
        expect(pem.trim(), endsWith('-----END CERTIFICATE-----'));
      }
    });

    test('Android 네이티브 루트 파일과 Dart 루트가 같다', () {
      final raw = File('android/app/src/main/res/raw/globalsign_root_r46.pem')
          .readAsStringSync();
      String body(String pem) => pem.replaceAll(RegExp(r'\s'), '');
      expect(body(raw), body(globalSignRootR46));
    });

    test('네트워크 보안 설정이 대구 서버에 R46 루트를 더하고 기기 루트도 유지한다', () {
      final xml = File(
        'android/app/src/main/res/xml/network_security_config.xml',
      ).readAsStringSync();
      final config = RegExp(
        r'<domain-config[^>]*>((?:(?!</domain-config>)[\s\S])*businfo\.daegu\.go\.kr[\s\S]*?)</domain-config>',
      ).firstMatch(xml)!.group(1)!;
      expect(config, contains('accubus.daegu.go.kr'));
      expect(config, contains('<certificates src="system" />'));
      expect(config, contains('<certificates src="@raw/globalsign_root_r46" />'));
    });
  });
}
