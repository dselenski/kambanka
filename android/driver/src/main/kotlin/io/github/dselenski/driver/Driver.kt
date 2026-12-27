package io.github.dselenski.driver

import android.accessibilityservice.AccessibilityServiceInfo
import android.app.Activity
import android.app.Instrumentation
import android.graphics.Rect
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.os.Build
import android.os.Bundle
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.VibratorManager
import android.util.Base64
import android.view.accessibility.AccessibilityNodeInfo
import org.json.JSONArray
import org.json.JSONObject
import java.util.concurrent.TimeoutException
import kotlin.math.PI
import kotlin.math.sin

/**
 * Едно действие за едно пускане: `am instrument -w -e action <действие> ...`.
 *
 * - `dump`: всичко, което се вижда, като JSON;
 * - `setText`: `text` в първото поле за писане;
 * - `adjust`: елементът с име `label` се увеличава `times` пъти (отрицателно: намалява се);
 * - `alarm`: звук за будилник и вибрация за `seconds` секунди.
 *
 * Стойностите `text` и `label` са в Base64, за да мине кирилицата през командния ред.
 */
class Driver : Instrumentation() {
    private lateinit var arguments: Bundle

    override fun onCreate(arguments: Bundle) {
        super.onCreate(arguments)
        this.arguments = arguments
        start()
    }

    override fun onStart() {
        val answer = Bundle()
        val code =
            try {
                val output = run(requireNotNull(arguments.getString("action")) { "Липсва action." })
                answer.putString("out", Base64.encodeToString(output.encodeToByteArray(), Base64.NO_WRAP))
                Activity.RESULT_OK
            } catch (problem: Exception) {
                answer.putString("error", Base64.encodeToString("$problem".encodeToByteArray(), Base64.NO_WRAP))
                Activity.RESULT_CANCELED
            }
        finish(code, answer)
    }

    private fun run(action: String): String =
        when (action) {
            "dump" -> dump()
            "setText" -> setText(decoded("text"))
            "adjust" -> adjust(decoded("label"), arguments.getString("times")!!.toInt())
            "alarm" -> alarm(arguments.getString("seconds")!!.toInt())
            else -> error("Непознато действие: $action")
        }

    private fun decoded(name: String): String =
        Base64.decode(requireNotNull(arguments.getString(name)) { "Липсва $name." }, Base64.DEFAULT).decodeToString()

    /** Прозорците отгоре надолу. Flutter описва екрана си чак след като някой го попита. */
    private fun nodes(): List<AccessibilityNodeInfo> {
        uiAutomation.serviceInfo =
            uiAutomation.serviceInfo.apply { flags = flags or AccessibilityServiceInfo.FLAG_RETRIEVE_INTERACTIVE_WINDOWS }
        Thread.sleep(SETTLE_MS)
        try {
            uiAutomation.waitForIdle(300, 3000)
        } catch (moving: TimeoutException) {
            // Екранът се движи; чете се каквото има.
        }
        val found = mutableListOf<AccessibilityNodeInfo>()

        fun walk(node: AccessibilityNodeInfo?) {
            if (node == null || !node.isVisibleToUser) return
            found += node
            for (index in 0 until node.childCount) walk(node.getChild(index))
        }
        uiAutomation.windows.forEach { walk(it.root) }
        return found
    }

    private fun dump(): String {
        val rows = JSONArray()
        for (node in nodes()) {
            val bounds = Rect().also(node::getBoundsInScreen)
            rows.put(
                JSONObject()
                    .put("package", node.packageName ?: "")
                    .put("text", listOfNotNull(node.text, node.contentDescription, node.hintText).joinToString("\n"))
                    .put("editable", node.isEditable)
                    .put("clickable", node.isClickable)
                    .put("enabled", node.isEnabled)
                    .put("x", bounds.centerX())
                    .put("y", bounds.centerY()),
            )
        }
        return rows.toString()
    }

    private fun setText(text: String): String {
        val field = checkNotNull(nodes().firstOrNull { it.isEditable }) { "Няма поле за писане." }
        val value = Bundle()
        value.putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, text)
        check(field.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, value)) { "Полето не прие текста." }
        return "ok"
    }

    private fun adjust(
        label: String,
        times: Int,
    ): String {
        val action = if (times > 0) AccessibilityNodeInfo.ACTION_SCROLL_FORWARD else AccessibilityNodeInfo.ACTION_SCROLL_BACKWARD
        val wheel =
            nodes().firstOrNull { node ->
                "${node.text ?: ""}\n${node.contentDescription ?: ""}".contains(label, ignoreCase = true) &&
                    node.actionList.any { it.id == action }
            }
        checkNotNull(wheel) { "Няма барабан „$label“, който се сменя с действие." }
        repeat(kotlin.math.abs(times)) {
            check(wheel.performAction(action)) { "Барабанът „$label“ не прие действието." }
            Thread.sleep(STEP_MS)
        }
        return "ok"
    }

    private fun alarm(seconds: Int): String {
        val attributes =
            AudioAttributes
                .Builder()
                .setUsage(AudioAttributes.USAGE_ALARM)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
        val tone = ShortArray(RATE) { (sin(2 * PI * 440 * it / RATE) * Short.MAX_VALUE / 4).toInt().toShort() }
        val player =
            AudioTrack
                .Builder()
                .setAudioAttributes(attributes)
                .setAudioFormat(
                    AudioFormat
                        .Builder()
                        .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                        .setSampleRate(RATE)
                        .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                        .build(),
                ).setTransferMode(AudioTrack.MODE_STATIC)
                .setBufferSizeInBytes(tone.size * 2)
                .build()
        player.write(tone, 0, tone.size)
        player.setLoopPoints(0, tone.size, -1)
        val vibrator = context.getSystemService(VibratorManager::class.java).defaultVibrator
        player.play()
        val pulse = VibrationEffect.createWaveform(longArrayOf(500, 500), 0)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            vibrator.vibrate(pulse, VibrationAttributes.createForUsage(VibrationAttributes.USAGE_ALARM))
        } else {
            @Suppress("DEPRECATION")
            vibrator.vibrate(pulse, attributes)
        }
        Thread.sleep(seconds * 1000L)
        vibrator.cancel()
        player.release()
        return "ok"
    }

    private companion object {
        const val SETTLE_MS = 800L
        const val STEP_MS = 80L
        const val RATE = 44_100
    }
}
