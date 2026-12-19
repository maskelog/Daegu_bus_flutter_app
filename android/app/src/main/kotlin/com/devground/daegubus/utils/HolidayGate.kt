package com.devground.daegubus.utils

import android.content.Context
import android.util.Log
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * 자동알람 발화 시점의 공휴일 게이트.
 *
 * 다음 알람 시각은 스케줄 등록 시점에 계산되므로, 등록 이후에 지정된
 * 임시공휴일은 스케줄에 반영되지 못한다. 발화 직전/직후에 한 번 더
 * 확인해서 공휴일이면 추적을 시작하지 않는다.
 */
object HolidayGate {
    private const val TAG = "HolidayGate"
    private const val CDN_BASE =
        "https://cdn.jsdelivr.net/gh/hyunbinseo/open-data@main/data/holidays"

    // Flutter HolidayService와 같은 법정 고정일 및 2027년 월력요항의 확정 대체일.
    // 앱을 열지 않아 기존 excluded_dates가 낡은 경우에도 오프라인에서 적용.
    internal fun isConfirmedHoliday(date: String): Boolean {
        if (date == "2027-05-03" || date == "2027-07-19") return true
        val year = date.substringBefore('-').toIntOrNull() ?: return false
        return when (date.substringAfter('-')) {
            "05-01" -> year >= 2026
            "07-17" -> year <= 2007 || year >= 2026
            else -> false
        }
    }

    internal fun shouldSkipDate(
        date: String,
        excludeHolidays: Boolean,
        excludedDates: Set<String>,
    ): Boolean = excludeHolidays && (date in excludedDates || isConfirmedHoliday(date))

    internal fun isPublicHolidayName(name: String, year: Int): Boolean {
        if (name.contains("제헌절")) return year !in 2008..2025
        return year >= 2026 || !(name.contains("노동절") || name.contains("근로자의 날"))
    }

    internal fun scheduledDateKey(targetAlarmTime: Long, nowMillis: Long = System.currentTimeMillis()): String =
        SimpleDateFormat("yyyy-MM-dd", Locale.US)
            .format(Date(if (targetAlarmTime > 0L) targetAlarmTime else nowMillis))

    /**
     * 1단계: 앱이 내려둔 excluded_dates 기준 (동기, prefs 읽기만 — Receiver에서 사용 가능).
     * 커스텀 예외 날짜도 이 목록에 포함되어 있다.
     */
    fun isScheduledDateExcluded(context: Context, targetAlarmTime: Long): Boolean =
        shouldSkipDate(
            scheduledDateKey(targetAlarmTime),
            true,
            AutoAlarmScheduleCalculator.loadExcludedDates(context),
        )

    /**
     * 2단계: CDN 신선 조회로 예약일이 공휴일인지 확인 (3초 타임아웃, 반드시 백그라운드 스레드).
     * 앱이 오래 실행되지 않아 저장 목록이 낡았어도 새 임시공휴일을 잡는다.
     *
     * @return true=공휴일, false=아님, null=조회 실패(판단 불가 — 알람을 막지 않는다)
     */
    fun isScheduledDateHolidayFresh(targetAlarmTime: Long): Boolean? {
        return try {
            val date = scheduledDateKey(targetAlarmTime)
            if (isConfirmedHoliday(date)) return true
            val year = date.substringBefore('-').toInt()
            val conn = URL("$CDN_BASE/$year.json").openConnection() as HttpURLConnection
            conn.connectTimeout = 3000
            conn.readTimeout = 3000
            val body = try {
                conn.inputStream.bufferedReader().use { it.readText() }
            } finally {
                conn.disconnect()
            }
            val holidays = JSONObject(body)
            if (!holidays.has(date)) return false

            val names = holidays.optJSONArray(date)
                ?: return isPublicHolidayName(holidays.optString(date), year)
            // Flutter와 동일하게 이름 없는 날짜 표시는 유지하고, 구법 명칭만 거른다.
            names.length() == 0 || (0 until names.length()).any { i ->
                isPublicHolidayName(names.getString(i), year)
            }
        } catch (e: Exception) {
            Log.w(TAG, "공휴일 신선 조회 실패(알람 진행): ${e.message}")
            null
        }
    }
}
