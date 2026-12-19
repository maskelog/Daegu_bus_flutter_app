import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:path/path.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'dart:io';
import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/bus_stop.dart';

class DatabaseHelper {
  static Database? _database;
  static bool _isInitializing = false;
  static final Completer<Database> _initCompleter = Completer<Database>();
  static const String databaseName = 'bus_stops.db';
  static const int databaseVersion = 1;

  /// 번들 DB(assets/bus_stops.db)의 PRAGMA user_version.
  /// 번들 DB를 바꾸면 Kotlin DatabaseHelper.DATABASE_VERSION과 함께 올린다.
  static const int bundledDbVersion = 5;

  /// 설치된 DB가 없거나 번들 DB보다 오래됐는지. 열 수 없으면 오래된 것으로 본다.
  @visibleForTesting
  static Future<bool> isInstalledDbStale(String path) async {
    if (!await databaseExists(path)) return true;
    Database? db;
    try {
      db = await openDatabase(path, readOnly: true, singleInstance: false);
      final rows = await db.rawQuery('PRAGMA user_version');
      final version = rows.isEmpty ? 0 : (rows.first.values.first as int? ?? 0);
      return version < bundledDbVersion;
    } catch (e) {
      debugPrint('설치된 DB 버전 확인 실패: $e');
      return true;
    } finally {
      await db?.close();
    }
  }

  /// 번들 DB로 설치본을 바꾼다. 임시 파일에 쓴 뒤 바꿔 넣어,
  /// 같은 파일을 쓰는 네이티브 쪽이 반쯤 쓴 DB를 읽지 않게 한다.
  static Future<void> _copyBundledDb(String path) async {
    final byteData = await rootBundle.load('assets/$databaseName');
    final temp = File('$path.copying-dart');
    await temp.writeAsBytes(byteData.buffer.asUint8List(), flush: true);
    for (final suffix in const ['-wal', '-shm', '-journal']) {
      final leftover = File('$path$suffix');
      if (await leftover.exists()) await leftover.delete();
    }
    await temp.rename(path);
  }

  // 앱 시작 시 미리 DB 초기화를 시작하는 메서드 추가
  static Future<void> preInitialize() async {
    if (_database != null || _isInitializing) return;
    _isInitializing = true;

    try {
      // Android/iOS는 네이티브 SQLite 사용, 데스크탑/테스트에서만 FFI 사용
      if (!Platform.isAndroid && !Platform.isIOS) {
        sqfliteFfiInit();
        databaseFactory = databaseFactoryFfi;
        debugPrint('✅ sqflite_ffi 초기화 완료 (데스크탑)');
      } else {
        debugPrint('✅ 네이티브 SQLite 사용 (Android/iOS)');
      }

      // 백그라운드에서 데이터베이스 초기화 시작
      final db = await compute(_initDatabaseInBackground, null);
      _database = db;
      if (!_initCompleter.isCompleted) {
        _initCompleter.complete(db);
      }
      _isInitializing = false;
      debugPrint('✅ 데이터베이스 백그라운드 초기화 완료');
    } catch (e) {
      debugPrint('❌ 데이터베이스 백그라운드 초기화 실패: $e');
      _isInitializing = false;
      if (!_initCompleter.isCompleted) {
        _initCompleter.completeError(e);
      }
      rethrow; // 오류를 다시 던져서 상위에서 처리할 수 있게 함
    }
  }

  // 백그라운드에서 실행될 DB 초기화 함수
  static Future<Database> _initDatabaseInBackground(void _) async {
    try {
      // Android/iOS는 네이티브 SQLite 사용, 데스크탑/테스트에서만 FFI 사용
      if (!Platform.isAndroid && !Platform.isIOS) {
        sqfliteFfiInit();
        databaseFactory = databaseFactoryFfi;
      }

      final dbPath = await getDatabasesPath();
      final path = join(dbPath, databaseName);

      if (await isInstalledDbStale(path)) {
        debugPrint('DB 파일이 없거나 번들보다 오래됨, assets에서 복사 시작');
        await _copyBundledDb(path);
        debugPrint('DB 파일 복사 성공: $path');
      }

      final database = await openDatabase(
        path,
        readOnly: true,
      );

      // ✅ 데이터베이스 유효성 검증
      await _validateDatabase(database);

      return database;
    } catch (e) {
      debugPrint('DB 초기화 오류: $e');
      // 오류 발생 시 기존 DB 파일 삭제 후 재시도
      try {
        final dbPath = await getDatabasesPath();
        final path = join(dbPath, databaseName);
        final file = File(path);
        if (await file.exists()) {
          await file.delete();
          debugPrint('손상된 DB 파일 삭제됨');
        }

        await _copyBundledDb(path);
        debugPrint('DB 파일 재복사 성공');

        final database = await openDatabase(path, readOnly: true);
        await _validateDatabase(database);
        return database;
      } catch (retryError) {
        debugPrint('DB 복구 시도 실패: $retryError');
        throw Exception('데이터베이스 초기화 실패: $e, 복구 실패: $retryError');
      }
    }
  }

  // ✅ 데이터베이스 유효성 검증 추가
  static Future<void> _validateDatabase(Database database) async {
    try {
      final result = await database.rawQuery(
          "SELECT name FROM sqlite_master WHERE type='table' AND name='bus_stops'");
      if (result.isEmpty) {
        throw Exception('bus_stops 테이블이 존재하지 않습니다');
      }

      final count =
          await database.rawQuery("SELECT COUNT(*) as count FROM bus_stops");
      final stationCount = count.first['count'] as int;
      if (stationCount == 0) {
        throw Exception('bus_stops 테이블이 비어있습니다');
      }

      debugPrint('✅ 데이터베이스 유효성 검증 완료: $stationCount개의 정류장 정보 확인');
    } catch (e) {
      debugPrint('❌ 데이터베이스 유효성 검증 실패: $e');
      rethrow;
    }
  }

  Future<Database> get database async {
    if (_database != null) return _database!;

    if (_isInitializing) {
      // 이미 초기화 중이면 완료될 때까지 대기
      return _initCompleter.future;
    }

    // 아직 초기화되지 않았으면 초기화 시작
    _isInitializing = true;
    try {
      // Android/iOS는 네이티브 SQLite 사용, 데스크탑/테스트에서만 FFI 사용
      if (!kIsWeb && !Platform.isAndroid && !Platform.isIOS) {
        sqfliteFfiInit();
        databaseFactory = databaseFactoryFfi;
      }

      _database = await _initDatabase();
      if (!_initCompleter.isCompleted) {
        _initCompleter.complete(_database);
      }
      return _database!;
    } catch (e) {
      _isInitializing = false;
      if (!_initCompleter.isCompleted) {
        _initCompleter.completeError(e);
      }
      rethrow;
    } finally {
      _isInitializing = false;
    }
  }

  Future<Database> _initDatabase() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, databaseName);

    if (await isInstalledDbStale(path)) {
      debugPrint('DB 파일이 없거나 번들보다 오래됨, assets에서 복사 시작');
      try {
        await _copyBundledDb(path);
        debugPrint('DB 파일 복사 성공: $path');
      } catch (e) {
        debugPrint('DB 파일 복사 실패: $e');
        throw Exception('DB 파일 로드 실패: $e');
      }
    }

    final database = await openDatabase(path, readOnly: true);
    await _validateDatabase(database);
    return database;
  }

  Future<List<BusStop>> getAllStations() async {
    final db = await database;
    try {
      debugPrint('Querying all stations from bus_stops table');
      final List<Map<String, dynamic>> maps = await db.query('bus_stops');
      debugPrint('Query returned ${maps.length} rows');
      if (maps.isEmpty) {
        debugPrint('No data found in bus_stops table');
        return [];
      }
      final stations = List.generate(maps.length, (i) {
        final name = maps[i]['stop_name']?.toString() ?? '알 수 없는 정류장';
        final bsId = maps[i]['bsId']?.toString() ?? '';

        // 좌표 데이터 처리
        double? longitude;
        double? latitude;

        try {
          if (maps[i]['longitude'] != null) {
            longitude = double.tryParse(maps[i]['longitude'].toString());
          }
          if (maps[i]['latitude'] != null) {
            latitude = double.tryParse(maps[i]['latitude'].toString());
          }
        } catch (e) {
          debugPrint('Error parsing coordinates for station $bsId: $e');
        }

        // 추가 정보: stationId
        final stationId = maps[i]['stationId']?.toString();

        debugPrint(
            'Processing station: ID=$bsId, Name=$name, StationId=$stationId');

        return BusStop(
          id: bsId,
          name: name,
          isFavorite: false,
          stationId: stationId,
          longitude: longitude,
          latitude: latitude,
          wincId: bsId,
        );
      });
      debugPrint('Successfully generated ${stations.length} BusStop objects');
      return stations;
    } catch (e) {
      debugPrint(
          'Error querying stations: $e - Stack trace: ${StackTrace.current}');
      throw Exception('Error querying stations: $e');
    }
  }

  // ✅ wincId 또는 정류장 이름으로 stationId 조회하는 메서드 개선
  Future<String?> getStationIdFromWincId(String searchValue) async {
    final db = await database;
    try {
      // 1. bsId 컬럼으로 검색 (wincId와 bsId는 일반적으로 동일)
      final List<Map<String, dynamic>> maps = await db.query(
        'bus_stops',
        columns: ['stationId'],
        where: 'bsId = ?',
        whereArgs: [searchValue],
      );

      if (maps.isNotEmpty) {
        final stationId = maps.first['stationId']?.toString();
        debugPrint('✅ bsId $searchValue → stationId $stationId');
        return stationId;
      }

      // 2. bsId로 찾지 못한 경우 wincId 컬럼으로도 시도
      final List<Map<String, dynamic>> maps2 = await db.query(
        'bus_stops',
        columns: ['stationId'],
        where: 'wincId = ?',
        whereArgs: [searchValue],
      );

      if (maps2.isNotEmpty) {
        final stationId = maps2.first['stationId']?.toString();
        debugPrint(
            '✅ wincId $searchValue → stationId $stationId (wincId 컬럼 사용)');
        return stationId;
      }

      // 3. 정류장 이름으로 검색 (정확히 일치하는 경우)
      final List<Map<String, dynamic>> maps3 = await db.query(
        'bus_stops',
        columns: ['stationId'],
        where: 'stop_name = ?',
        whereArgs: [searchValue],
      );

      if (maps3.isNotEmpty) {
        final stationId = maps3.first['stationId']?.toString();
        debugPrint('✅ 정류장 이름 $searchValue → stationId $stationId');
        return stationId;
      }

      // 4. 정류장 이름으로 유사 검색 (LIKE 사용)
      final List<Map<String, dynamic>> maps4 = await db.query(
        'bus_stops',
        columns: ['stationId'],
        where: 'stop_name LIKE ?',
        whereArgs: ['%$searchValue%'],
        limit: 1,
      );

      if (maps4.isNotEmpty) {
        final stationId = maps4.first['stationId']?.toString();
        debugPrint('✅ 정류장 이름 유사검색 $searchValue → stationId $stationId');
        return stationId;
      }

      debugPrint('⚠️ $searchValue에 해당하는 stationId를 찾을 수 없습니다');
      return null;
    } catch (e) {
      debugPrint('❌ $searchValue → stationId 변환 오류: $e');
      return null;
    }
  }

  // 특정 stationId로 정류장 검색
  Future<BusStop?> getStationByStationId(String stationId) async {
    final db = await database;
    try {
      final List<Map<String, dynamic>> maps = await db.query(
        'bus_stops',
        where: 'stationId = ?',
        whereArgs: [stationId],
      );

      if (maps.isEmpty) {
        return null;
      }

      final map = maps.first;
      final name = map['stop_name']?.toString() ?? '알 수 없는 정류장';
      final bsId = map['bsId']?.toString() ?? '';

      // 좌표 데이터 처리
      double? longitude;
      double? latitude;

      try {
        if (map['longitude'] != null) {
          longitude = double.tryParse(map['longitude'].toString());
        }
        if (map['latitude'] != null) {
          latitude = double.tryParse(map['latitude'].toString());
        }
      } catch (e) {
        debugPrint('Error parsing coordinates for station $bsId: $e');
      }

      return BusStop(
        id: bsId,
        name: name,
        isFavorite: false,
        stationId: stationId,
        longitude: longitude,
        latitude: latitude,
        wincId: bsId,
      );
    } catch (e) {
      debugPrint('Error querying station by stationId: $e');
      return null;
    }
  }

  // bsId로 stationId 조회
  Future<String?> getStationIdFromBsId(String bsId) async {
    final db = await database;
    try {
      final List<Map<String, dynamic>> maps = await db.query(
        'bus_stops',
        columns: ['stationId'],
        where: 'bsId = ?',
        whereArgs: [bsId],
      );

      if (maps.isEmpty) {
        return null;
      }

      return maps.first['stationId']?.toString();
    } catch (e) {
      debugPrint('Error querying stationId by bsId: $e');
      return null;
    }
  }
}
