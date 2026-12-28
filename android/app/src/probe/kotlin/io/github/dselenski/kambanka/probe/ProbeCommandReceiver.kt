package io.github.dselenski.kambanka.probe

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import io.github.dselenski.kambanka.ringer.ProbeVariant
import io.github.dselenski.kambanka.ringer.RingerRuntime
import org.json.JSONObject

/**
 * Пробните команди от компютъра (К14). Разрешението в манифеста го има само
 * `adb`, затова друго приложение не може да ги прати.
 */
class ProbeCommandReceiver : BroadcastReceiver() {
    override fun onReceive(
        context: Context,
        intent: Intent,
    ) {
        if (intent.action != ACTION) return
        val pending = goAsync()
        val runtime = RingerRuntime.get(context)
        val probe = runtime.variant as ProbeVariant
        val command = intent.getStringExtra("command")
        val input = intent.getStringExtra("input")

        fun reply(answer: JSONObject) {
            pending.resultData = answer.toString()
            pending.finish()
        }

        runtime.onWork {
            if (input == null) {
                reply(probe.answer(command, intent.getIntExtra("request", 0), intent.getIntExtra("part", 1)))
            } else {
                val answer = probe.add(command, input)
                if (answer.has("error")) reply(answer) else runtime.wakeDartFor("testCommand") { reply(answer) }
            }
        }
    }

    private companion object {
        const val ACTION = "io.github.dselenski.kambanka.probe.COMMAND"
    }
}
