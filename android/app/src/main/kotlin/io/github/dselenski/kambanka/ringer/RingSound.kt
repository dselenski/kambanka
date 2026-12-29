package io.github.dselenski.kambanka.ringer

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.os.Build
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.VibratorManager
import io.github.dselenski.kambanka.R
import java.io.IOException

/** Звукът на напомнянето. Свири със силата на будилника и в тих режим (BR4.1). */
internal val ALARM_AUDIO: AudioAttributes =
    AudioAttributes
        .Builder()
        .setUsage(AudioAttributes.USAGE_ALARM)
        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
        .build()

/** Дали тече разговор, и през приложение. Кой звъни, не се пита. */
internal fun isInCall(context: Context): Boolean =
    context.getSystemService(AudioManager::class.java).mode in
        listOf(AudioManager.MODE_IN_CALL, AudioManager.MODE_IN_COMMUNICATION)

/** Мелодията и вибрацията, повтаряни до [stop]. */
internal class RingSound(
    private val context: Context,
) {
    private val audio = context.getSystemService(AudioManager::class.java)
    private val vibrator = context.getSystemService(VibratorManager::class.java).defaultVibrator
    private var player: MediaPlayer? = null
    private var isVibrating = false

    /**
     * Моли другите приложения да спрат музиката си, докато звъни. Напомнянето
     * не зависи от отговора: и отказано, и отнето, то продължава.
     */
    private val quietOthers =
        AudioFocusRequest
            .Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
            .setAudioAttributes(ALARM_AUDIO)
            .setOnAudioFocusChangeListener {}
            .build()

    /** Пуска звука и вибрацията; false, когато звукът не тръгва и втория път. */
    fun play(): Boolean {
        vibrate()
        if (player?.isPlaying == true) return true
        audio.requestAudioFocus(quietOthers)
        return (startPlayer() || startPlayer()).also { isPlaying -> if (!isPlaying) stopPlaying() }
    }

    /** По време на разговор: без звук. */
    fun vibrateOnly() {
        stopPlaying()
        vibrate()
    }

    fun stop() {
        stopPlaying()
        if (isVibrating) vibrator.cancel()
        isVibrating = false
    }

    private fun startPlayer(): Boolean {
        releasePlayer()
        val next = MediaPlayer()
        player = next
        try {
            next.setAudioAttributes(ALARM_AUDIO)
            context.resources.openRawResourceFd(R.raw.melody).use(next::setDataSource)
            next.isLooping = true
            next.prepare()
            next.start()
            if (next.isPlaying) return true
        } catch (_: IOException) {
            // Общият край долу освобождава плейъра.
        } catch (_: IllegalStateException) {
            // Същото: плейърът не е тръгнал.
        }
        SystemLog.add(LogCode.SOUND_FAILED)
        releasePlayer()
        return false
    }

    /** Звукът спира и другите приложения могат да продължат. */
    private fun stopPlaying() {
        releasePlayer()
        audio.abandonAudioFocusRequest(quietOthers)
    }

    private fun releasePlayer() {
        player?.release()
        player = null
    }

    /** Когато вибрацията е изключена в телефона, Android я спира сам. */
    private fun vibrate() {
        if (isVibrating) return
        isVibrating = true
        val pattern = VibrationEffect.createWaveform(VIBRATION, 0)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            vibrator.vibrate(pattern, VibrationAttributes.createForUsage(VibrationAttributes.USAGE_ALARM))
        } else {
            vibrateOnAndroid12(pattern)
        }
    }

    @Suppress("DEPRECATION")
    private fun vibrateOnAndroid12(pattern: VibrationEffect) = vibrator.vibrate(pattern, ALARM_AUDIO)

    companion object {
        /** Пауза, вибрация, пауза, вибрация: в милисекунди. */
        val VIBRATION = longArrayOf(0, 600, 400, 600, 1400)
    }
}
