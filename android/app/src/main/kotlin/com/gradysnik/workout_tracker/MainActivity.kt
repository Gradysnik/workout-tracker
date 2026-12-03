package com.gradysnik.workout_tracker

import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.os.VibrationEffect
import android.os.Vibrator
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** Сигнал таймера: звук, вибрация и негаснущий экран. */
class MainActivity : FlutterActivity() {
    private var player: MediaPlayer? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Кнопки громкости в приложении меняют громкость сигнала.
        volumeControlStream = AudioManager.STREAM_MUSIC
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "workout_tracker/timer")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "play" -> {
                        call.argument<String>("tone")?.let(::playTone)
                        if (call.argument<Boolean>("vibration") == true) vibrate()
                        result.success(null)
                    }
                    "keepScreenOn" -> {
                        val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                        if (call.argument<Boolean>("on") == true) window.addFlags(flag)
                        else window.clearFlags(flag)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /** Громкость мультимедиа: беззвучный режим сигнал не глушит, в наушниках он
     *  звучит только в них. */
    private fun playTone(tone: String) {
        // Прямые ссылки на R.raw не дают сжатию ресурсов выбросить мелодии.
        val id = when (tone) {
            "beep" -> R.raw.beep
            "bell" -> R.raw.bell
            "double_beep" -> R.raw.double_beep
            else -> return
        }
        player?.release()
        val attributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_MEDIA)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        val session = getSystemService(AudioManager::class.java).generateAudioSessionId()
        player = MediaPlayer.create(this, id, attributes, session)?.apply {
            setOnCompletionListener {
                it.release()
                if (player === it) player = null
            }
            start()
        }
    }

    private fun vibrate() {
        @Suppress("DEPRECATION")
        val vibrator = getSystemService(Vibrator::class.java) ?: return
        vibrator.vibrate(VibrationEffect.createWaveform(longArrayOf(0, 500, 200, 500, 200, 500), -1))
    }

    override fun onDestroy() {
        player?.release()
        player = null
        super.onDestroy()
    }
}
