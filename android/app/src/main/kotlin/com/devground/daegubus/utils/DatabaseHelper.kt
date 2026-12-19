package com.devground.daegubus.utils

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteException
import android.database.sqlite.SQLiteOpenHelper
import android.util.Log
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import com.devground.daegubus.models.LocalStationSearchResult
import java.io.File
import java.io.FileOutputStream
import java.io.IOException

class DatabaseHelper private constructor(private val context: Context) : SQLiteOpenHelper(context, DATABASE_NAME, null, DATABASE_VERSION) {
    companion object {
        private const val TAG = "DatabaseHelper"
        private const val DATABASE_NAME = "bus_stops.db"
        // 번들 DB의 PRAGMA user_version과 같다. 번들 DB를 바꾸면 함께 올린다.
        // (scripts/refresh_bus_stop_coords.py, Dart DatabaseHelper.bundledDbVersion)
        private const val DATABASE_VERSION = 5

        private var instance: DatabaseHelper? = null

        @Synchronized
        fun getInstance(context: Context): DatabaseHelper {
            return instance ?: DatabaseHelper(context.applicationContext).also { instance = it }
        }
    }

    init {
        initializeDatabase(context)
    }

    // 데이터베이스 초기화 및 무결성 확인
    private fun initializeDatabase(context: Context) {
        val dbPath = context.getDatabasePath(DATABASE_NAME)
        Log.d(TAG, "데이터베이스 경로: ${dbPath.absolutePath}")
    
        // 상위 디렉토리 생성 확인
        if (!dbPath.parentFile?.exists()!!) {
            dbPath.parentFile?.mkdirs()
        }
    
        if (!dbPath.exists()) {
            copyDatabaseFromAssets(context, dbPath)
        } else if (!isDatabaseValid(dbPath)) {
            // 기존 DB가 유효하지 않은 경우, 삭제 후 재복사
            Log.w(TAG, "기존 데이터베이스가 유효하지 않아 재생성합니다")
            dbPath.delete()
            copyDatabaseFromAssets(context, dbPath)
        } else if (installedVersion(dbPath) < DATABASE_VERSION) {
            // 헬퍼가 열기 전에 교체해야 이번 실행부터 새 정류장 좌표를 쓴다.
            Log.i(TAG, "번들 정류장 DB가 더 새로워 교체합니다 (v$DATABASE_VERSION)")
            copyDatabaseFromAssets(context, dbPath)
        }
    
        // 데이터베이스 확인
        try {
            // OPEN_READWRITE로 변경하여 쓰기 권한 확인
            val db = SQLiteDatabase.openDatabase(dbPath.absolutePath, null, SQLiteDatabase.OPEN_READWRITE)
            val count = db.rawQuery("SELECT COUNT(*) FROM bus_stops", null).use { cursor ->
                cursor.moveToFirst()
                cursor.getInt(0)
            }
            Log.d(TAG, "데이터베이스 초기화 성공: ${count}개의 정류장 정보 확인")
            db.close()
        } catch (e: Exception) {
            Log.e(TAG, "데이터베이스 확인 실패: ${e.message}", e)
            // 실패시 복구 시도
            dbPath.delete()
            copyDatabaseFromAssets(context, dbPath)
        }
    }

    private fun installedVersion(dbPath: File): Int {
        return try {
            SQLiteDatabase.openDatabase(dbPath.path, null, SQLiteDatabase.OPEN_READONLY).use { db ->
                db.version
            }
        } catch (e: Exception) {
            Log.w(TAG, "설치된 DB 버전 확인 실패: ${e.message}")
            0
        }
    }

    // assets에서 데이터베이스 파일 복사
    // 임시 파일에 쓴 뒤 바꿔 넣어, 같은 파일을 여는 Dart 쪽이 반쯤 쓴 DB를 읽지 않게 한다.
    private fun copyDatabaseFromAssets(context: Context, dbPath: File) {
        Log.d(TAG, "데이터베이스 복사 시작")
        dbPath.parentFile?.mkdirs()
        val tempPath = File(dbPath.parentFile, "${dbPath.name}.copying-native")
        try {
            context.assets.open(DATABASE_NAME).use { inputStream ->
                FileOutputStream(tempPath).use { outputStream ->
                    val buffer = ByteArray(1024)
                    var length: Int
                    var totalBytes = 0
                    while (inputStream.read(buffer).also { length = it } > 0) {
                        outputStream.write(buffer, 0, length)
                        totalBytes += length
                    }
                    outputStream.flush()
                    outputStream.fd.sync()
                    Log.d(TAG, "데이터베이스 복사 완료. 크기: $totalBytes bytes")
                }
            }
            // 이전 DB의 WAL/저널이 새 파일에 적용되지 않도록 지운다.
            for (suffix in listOf("-wal", "-shm", "-journal")) {
                File(dbPath.path + suffix).delete()
            }
            if (!tempPath.renameTo(dbPath)) {
                throw IOException("Failed to move copied database into place")
            }
            if (!dbPath.exists() || dbPath.length() == 0L) {
                Log.e(TAG, "데이터베이스 복사 실패: 파일이 생성되지 않음")
                throw IOException("Failed to copy database from assets")
            }
        } catch (e: IOException) {
            Log.e(TAG, "데이터베이스 복사 오류: ${e.message}", e)
            throw RuntimeException("Failed to copy database: $DATABASE_NAME", e)
        }
    }

    // 데이터베이스 무결성 확인
    private fun isDatabaseValid(dbPath: File): Boolean {
        return try {
            SQLiteDatabase.openDatabase(dbPath.path, null, SQLiteDatabase.OPEN_READONLY).use { db ->
                db.isOpen
            }
        } catch (e: Exception) {
            Log.w(TAG, "데이터베이스 유효성 검사 실패: ${e.message}")
            false
        }
    }

    override fun onCreate(db: SQLiteDatabase) {
        // pre-populated 데이터베이스를 사용하므로 테이블 생성 불필요
        Log.d(TAG, "onCreate 호출됨 - pre-populated DB 사용")
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
        Log.d(TAG, "데이터베이스 업그레이드: $oldVersion -> $newVersion")
        val dbPath = context.getDatabasePath(DATABASE_NAME)
        if (dbPath.exists()) {
            dbPath.delete()
            Log.d(TAG, "기존 데이터베이스 삭제됨")
        }
        copyDatabaseFromAssets(context, dbPath)
    }

    override fun onDowngrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
        Log.w(TAG, "데이터베이스 다운그레이드 요청: $oldVersion -> $newVersion")
        // 다운그레이드 대신 데이터베이스 재설치
        val dbPath = context.getDatabasePath(DATABASE_NAME)
        if (dbPath.exists()) {
            dbPath.delete()
            Log.d(TAG, "기존 데이터베이스 삭제됨 (다운그레이드 처리)")
        }
        copyDatabaseFromAssets(context, dbPath)
    }

    // 데이터베이스 정보 확인 (디버깅용)
    fun checkDatabaseInfo() {
        val db = readableDatabase
        try {
            val tablesCursor = db.rawQuery("SELECT name FROM sqlite_master WHERE type='table'", null)
            Log.d(TAG, "데이터베이스 내 테이블 목록:")
            tablesCursor.use {
                if (it.moveToFirst()) {
                    do {
                        val tableName = it.getString(0)
                        Log.d(TAG, "- $tableName")
                        if (tableName == "bus_stops") {
                            val structureCursor = db.rawQuery("PRAGMA table_info(bus_stops)", null)
                            Log.d(TAG, "  bus_stops 테이블 구조:")
                            structureCursor.use { cursor ->
                                if (cursor.moveToFirst()) {
                                    do {
                                        val columnName = cursor.getString(1)
                                        val columnType = cursor.getString(2)
                                        Log.d(TAG, "  - $columnName ($columnType)")
                                    } while (cursor.moveToNext())
                                }
                            }
                            val countCursor = db.rawQuery("SELECT COUNT(*) FROM bus_stops", null)
                            countCursor.use { cursor ->
                                if (cursor.moveToFirst()) {
                                    Log.d(TAG, "  총 정류장 수: ${cursor.getInt(0)}개")
                                }
                            }
                            val sampleCursor = db.rawQuery("SELECT * FROM bus_stops LIMIT 3", null)
                            Log.d(TAG, "  샘플 데이터:")
                            sampleCursor.use { cursor ->
                                if (cursor.moveToFirst()) {
                                    do {
                                        val bsId = cursor.getString(cursor.getColumnIndexOrThrow("bsId"))
                                        val stopName = cursor.getString(cursor.getColumnIndexOrThrow("stop_name"))
                                        val lat = cursor.getDouble(cursor.getColumnIndexOrThrow("latitude"))
                                        val lon = cursor.getDouble(cursor.getColumnIndexOrThrow("longitude"))
                                        Log.d(TAG, "  - $bsId: $stopName, 좌표: ($lon, $lat)")
                                    } while (cursor.moveToNext())
                                }
                            }
                        }
                    } while (it.moveToNext())
                }
            }
        } catch (e: Exception) {
            Log.e(TAG, "데이터베이스 정보 확인 오류: ${e.message}", e)
        } finally {
            db.close()
        }
    }

    // 정류장 검색 메서드
    suspend fun searchStations(
        searchText: String,
        latitude: Double = 0.0,
        longitude: Double = 0.0,
        radiusInMeters: Double = 0.0
    ): List<LocalStationSearchResult> = withContext(Dispatchers.IO) {
        val stations = mutableListOf<LocalStationSearchResult>()
        val db = readableDatabase
        
        try {
            val (query, args) = if (latitude != 0.0 && longitude != 0.0 && radiusInMeters > 0) {
                // 바운딩 박스 계산 (대략적인 사각형 범위)
                val latDelta = radiusInMeters / 111000.0
                // 위도 35.8도(대구) 기준 경도 1도는 약 90,000m
                val lonDelta = radiusInMeters / (111000.0 * Math.cos(Math.toRadians(latitude)))
                
                val minLat = latitude - latDelta
                val maxLat = latitude + latDelta
                val minLon = longitude - lonDelta
                val maxLon = longitude + lonDelta

                Log.d(TAG, "주변 검색 바운딩 박스: Lat($minLat ~ $maxLat), Lon($minLon ~ $maxLon), Radius=${radiusInMeters}m")

                if (searchText.isEmpty() || searchText == "*" || searchText.equals("all", ignoreCase = true)) {
                    "SELECT bsId, station_id as stationId, stop_name, latitude, longitude FROM bus_stops WHERE latitude BETWEEN ? AND ? AND longitude BETWEEN ? AND ?" to
                            arrayOf(minLat.toString(), maxLat.toString(), minLon.toString(), maxLon.toString())
                } else {
                    "SELECT bsId, station_id as stationId, stop_name, latitude, longitude FROM bus_stops WHERE (stop_name LIKE ? OR bsId LIKE ?) AND (latitude BETWEEN ? AND ? AND longitude BETWEEN ? AND ?)" to
                            arrayOf("%$searchText%", "%$searchText%", minLat.toString(), maxLat.toString(), minLon.toString(), maxLon.toString())
                }
            } else {
                if (searchText.isEmpty() || searchText == "*" || searchText.equals("all", ignoreCase = true)) {
                    "SELECT bsId, station_id as stationId, stop_name, latitude, longitude FROM bus_stops LIMIT 100" to null
                } else {
                    "SELECT bsId, station_id as stationId, stop_name, latitude, longitude FROM bus_stops WHERE stop_name LIKE ? OR bsId LIKE ?" to
                            arrayOf("%$searchText%", "%$searchText%")
                }
            }

            Log.d(TAG, "실행 쿼리: $query")
            if (args != null) Log.d(TAG, "쿼리 인자: ${args.joinToString()}")

            db.rawQuery(query, args).use { cursor ->
                if (cursor.moveToFirst()) {
                    val bsIdIndex = cursor.getColumnIndexOrThrow("bsId")
                    val stationIdIndex = cursor.getColumnIndex("stationId")
                    val stopNameIndex = cursor.getColumnIndexOrThrow("stop_name")
                    val latitudeIndex = cursor.getColumnIndexOrThrow("latitude")
                    val longitudeIndex = cursor.getColumnIndexOrThrow("longitude")

                    do {
                        val bsId = cursor.getString(bsIdIndex)
                        val stationId = if (stationIdIndex >= 0) cursor.getString(stationIdIndex)?.takeIf { it.isNotBlank() } ?: bsId else bsId
                        val stopName = cursor.getString(stopNameIndex)
                        val lat = cursor.getDouble(latitudeIndex)
                        val lon = cursor.getDouble(longitudeIndex)

                        if (latitude != 0.0 && longitude != 0.0 && radiusInMeters > 0) {
                            if (lat != 0.0 && lon != 0.0) {
                                val distance = calculateHaversineDistance(latitude, longitude, lat, lon)
                                if (distance <= radiusInMeters) {
                                    stations.add(
                                        LocalStationSearchResult(
                                            bsId = bsId,
                                            bsNm = stopName,
                                            latitude = lat,
                                            longitude = lon,
                                            stationId = stationId,
                                            distance = distance
                                        )
                                    )
                                }
                            }
                        } else {
                            stations.add(
                                LocalStationSearchResult(
                                    bsId = bsId,
                                    bsNm = stopName,
                                    latitude = lat,
                                    longitude = lon,
                                    stationId = stationId
                                )
                            )
                        }
                    } while (cursor.moveToNext())
                }
            }

            if (latitude != 0.0 && longitude != 0.0 && radiusInMeters > 0) {
                stations.sortBy { it.distance }
                return@withContext stations.take(30)
            }
        } catch (e: Exception) {
            Log.e(TAG, "정류장 검색 오류: ${e.message}", e)
            throw e
        }
        // readableDatabase는 헬퍼가 관리하므로 여기서 직접 닫지 않음 (또는 닫아도 되지만 보통 helper를 통해 관리함)
        Log.d(TAG, "정류장 검색 결과: ${stations.size}개")
        return@withContext stations
    }

    // bsId → stationId(wincId) 변환
    suspend fun getStationIdByBsId(bsId: String): String? = withContext(Dispatchers.IO) {
        try {
            val db = readableDatabase
            db.rawQuery("SELECT station_id FROM bus_stops WHERE bsId = ? LIMIT 1", arrayOf(bsId)).use { c ->
                if (c.moveToFirst()) c.getString(0)?.takeIf { it.isNotBlank() } else null
            }
        } catch (e: Exception) {
            Log.e(TAG, "getStationIdByBsId 오류 ($bsId): ${e.message}")
            null
        }
    }

    // station_id(10자리) 또는 bsId로 정류장 좌표 조회 (하차 알람용). 좌표가 없거나 0이면 null
    suspend fun getStationCoordinates(ids: List<String>): Pair<Double, Double>? = withContext(Dispatchers.IO) {
        val candidates = ids.map { it.trim() }.filter { it.isNotEmpty() }.distinct()
        if (candidates.isEmpty()) return@withContext null
        try {
            val db = readableDatabase
            for (id in candidates) {
                val coordinates = db.rawQuery(
                    "SELECT latitude, longitude FROM bus_stops WHERE station_id = ? OR bsId = ? LIMIT 1",
                    arrayOf(id, id)
                ).use { c ->
                    if (c.moveToFirst() && !c.isNull(0) && !c.isNull(1)) {
                        val lat = c.getDouble(0)
                        val lng = c.getDouble(1)
                        if (lat != 0.0 && lng != 0.0) lat to lng else null
                    } else {
                        null
                    }
                }
                if (coordinates != null) return@withContext coordinates
            }
            null
        } catch (e: Exception) {
            Log.e(TAG, "getStationCoordinates 오류 ($candidates): ${e.message}")
            null
        }
    }

    /**
     * 정류장마다 지나는 노선 번호 목록(route_list, "156, 402, 직행2" 형식)을 돌려준다.
     * 키는 요청한 ID 그대로이며 station_id나 bsId 어느 쪽으로 물어도 된다. 없는 ID는 빠진다.
     * 출발·도착 빠른 설정에서 두 정류장을 함께 지나는 버스를 네트워크 없이 고르는 데 쓴다.
     */
    suspend fun getRouteLists(ids: List<String>): Map<String, List<String>> = withContext(Dispatchers.IO) {
        val result = linkedMapOf<String, List<String>>()
        val candidates = ids.map { it.trim() }.filter { it.isNotEmpty() }.distinct()
        if (candidates.isEmpty()) return@withContext result
        try {
            val db = readableDatabase
            for (id in candidates) {
                db.rawQuery(
                    "SELECT route_list FROM bus_stops WHERE station_id = ? OR bsId = ? LIMIT 1",
                    arrayOf(id, id)
                ).use { c ->
                    if (c.moveToFirst() && !c.isNull(0)) {
                        val routes = c.getString(0)
                            .split(',')
                            .map { it.trim() }
                            .filter { it.isNotEmpty() }
                        if (routes.isNotEmpty()) result[id] = routes
                    }
                }
            }
        } catch (e: Exception) {
            Log.e(TAG, "getRouteLists 오류 ($candidates): ${e.message}")
        }
        result
    }

    // 데이터베이스 강제 재설치
    fun forceReinstallDatabase() {
        val dbPath = context.getDatabasePath(DATABASE_NAME)
        if (dbPath.exists()) {
            dbPath.delete()
            Log.d(TAG, "기존 데이터베이스 삭제됨")
        }
        copyDatabaseFromAssets(context, dbPath)
        Log.d(TAG, "데이터베이스 재설치 완료")
    }

    // Haversine 공식으로 거리 계산 (미터 단위)
    private fun calculateHaversineDistance(lat1: Double, lon1: Double, lat2: Double, lon2: Double): Double {
        val R = 6371000.0 // 지구 반지름(미터)
        val dLat = Math.toRadians(lat2 - lat1)
        val dLon = Math.toRadians(lon2 - lon1)
        val a = Math.sin(dLat / 2) * Math.sin(dLat / 2) +
                Math.cos(Math.toRadians(lat1)) * Math.cos(Math.toRadians(lat2)) *
                Math.sin(dLon / 2) * Math.sin(dLon / 2)
        val c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a))
        return R * c
    }

}
