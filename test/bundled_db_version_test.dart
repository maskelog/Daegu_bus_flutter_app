import 'dart:io';

import 'package:daegu_bus_app/utils/database_helper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory dir;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() => dir = Directory.systemTemp.createTempSync('bus_db_version'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<String> dbWithVersion(int version) async {
    final path = p.join(dir.path, 'v$version.db');
    final db = await openDatabase(path, singleInstance: false);
    await db.execute('CREATE TABLE bus_stops (id INTEGER)');
    await db.execute('PRAGMA user_version = $version');
    await db.close();
    return path;
  }

  test('번들 DB 파일의 user_version이 앱이 기대하는 버전과 같다', () async {
    final db = await openDatabase(
      p.join(Directory.current.path, 'assets', 'bus_stops.db'),
      readOnly: true,
      singleInstance: false,
    );
    final rows = await db.rawQuery('PRAGMA user_version');
    final version = rows.first.values.first;
    await db.close();
    expect(version, DatabaseHelper.bundledDbVersion);
  });

  test('번들 DB 두 사본이 같은 파일이다', () {
    final flutterAsset = File('assets/bus_stops.db').readAsBytesSync();
    final androidAsset =
        File('android/app/src/main/assets/bus_stops.db').readAsBytesSync();
    expect(androidAsset, equals(flutterAsset));
  });

  test('네이티브 DATABASE_VERSION이 번들 DB 버전과 같다', () {
    final source = File(
      'android/app/src/main/kotlin/com/devground/daegubus/utils/DatabaseHelper.kt',
    ).readAsStringSync();
    expect(
      source,
      contains('DATABASE_VERSION = ${DatabaseHelper.bundledDbVersion}'),
    );
  });

  test('없거나 오래된 설치본은 교체 대상이다', () async {
    expect(
      await DatabaseHelper.isInstalledDbStale(p.join(dir.path, 'none.db')),
      isTrue,
    );
    expect(await DatabaseHelper.isInstalledDbStale(await dbWithVersion(4)),
        isTrue);
    final broken = File(p.join(dir.path, 'broken.db'))
      ..writeAsStringSync('not a database');
    expect(await DatabaseHelper.isInstalledDbStale(broken.path), isTrue);
  });

  test('번들과 같은 버전의 설치본은 그대로 둔다', () async {
    expect(
      await DatabaseHelper.isInstalledDbStale(
          await dbWithVersion(DatabaseHelper.bundledDbVersion)),
      isFalse,
    );
  });
}
