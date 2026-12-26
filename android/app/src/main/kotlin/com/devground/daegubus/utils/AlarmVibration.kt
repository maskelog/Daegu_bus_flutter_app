package com.devground.daegubus.utils

import android.content.Context
import android.media.AudioAttributes
import android.os.Build
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.util.Log

/** 진동 자동알람의 진동. 벨소리가 무음이어도 울리도록 알람 용도로 요청하고, 반복하지 않는다. */
object AlarmVibration {
    private const val TAG = "AlarmVibration"
    private val START = longArrayOf(0, 250, 200, 250)
    private val ARRIVAL = longArrayOf(0, 700, 300, 700, 300, 700)

    fun start(context: Context) = vibrate(context, START)

    fun arrival(context: Context) = vibrate(context, ARRIVAL)

    private fun vibrate(context: Context, pattern: LongArray) {
        try {
            val vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                (context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager).defaultVibrator
            } else {
                @Suppress("DEPRECATION")
                context.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
            }
            val audio = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build()
            when {
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU -> vibrator.vibrate(
                    VibrationEffect.createWaveform(pattern, -1),
                    VibrationAttributes.createForUsage(VibrationAttributes.USAGE_ALARM),
                )
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.O -> {
                    @Suppress("DEPRECATION")
                    vibrator.vibrate(VibrationEffect.createWaveform(pattern, -1), audio)
                }
                else -> {
                    @Suppress("DEPRECATION")
                    vibrator.vibrate(pattern, -1, audio)
                }
            }
        } catch (e: Exception) {
            Log.w(TAG, "진동 실패: ${e.message}")
        }
    }
}
