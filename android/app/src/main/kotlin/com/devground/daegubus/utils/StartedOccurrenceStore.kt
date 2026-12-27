package com.devground.daegubus.utils

import android.content.Context

/**
 * 알람마다 마지막으로 추적을 시작한 회차(목표 시각)를 기억한다.
 *
 * 앱은 목록을 새로 고칠 때마다 알람을 다시 예약한다. 알람 5분 전부터는 그 예약이 바로 울리므로,
 * 이미 시작한 회차를 거르지 않으면 "추적 중지"를 눌러도 같은 알람이 되살아난다.
 * 사용자가 알람을 고치거나 껐다 켜면 예약을 취소하면서 기록도 지운다.
 */
object StartedOccurrenceStore {
    private const val PREFS = "auto_alarm_started"

    private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun markStarted(context: Context, alarmId: Int, targetTimeMillis: Long) {
        if (targetTimeMillis > 0L) prefs(context).edit().putLong(alarmId.toString(), targetTimeMillis).apply()
    }

    fun startedTarget(context: Context, alarmId: Int): Long = prefs(context).getLong(alarmId.toString(), 0L)

    fun clear(context: Context, alarmId: Int) = prefs(context).edit().remove(alarmId.toString()).apply()
}
