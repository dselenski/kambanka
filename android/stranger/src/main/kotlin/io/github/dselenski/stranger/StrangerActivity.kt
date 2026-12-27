package io.github.dselenski.stranger

import android.app.Activity
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.widget.TextView

/**
 * Опитва всеки вход на Камбанка и показва какво е станало, по един ред за вход.
 *
 * Имената на частите са от contracts/README.md, раздел „Части на Android“. Скриптът чете редовете
 * от екрана и отделно проверява, че нищо не е записано.
 */
class StrangerActivity : Activity() {
    private val lines = sortedMapOf<String, String>()
    private lateinit var view: TextView

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        view = TextView(this)
        setContentView(view)
        val target = requireNotNull(intent.getStringExtra("target")) { "Липсва target." }
        val intakeKey = intent.getStringExtra("intakeKey")

        attempt("window") { startActivity(part(target, "ringer.RingActivity")) }
        attempt("service") {
            checkNotNull(startForegroundService(part(target, "ringer.RingService"))) { "няма такава услуга" }
        }
        ask("taken", part(target, "ringer.RingReceiver").setAction("$CODE.action.TAKEN").putExtra("intakeKey", intakeKey))
        ask("wake", part(target, "ringer.RingReceiver").setAction("$CODE.action.WAKE"))
        for (command in listOf("testRings", "removeTestRings", "readTestTraces")) {
            ask(
                command,
                part(target, "probe.ProbeCommandReceiver")
                    .setAction("$CODE.probe.COMMAND")
                    .putExtra("command", command)
                    .putExtra("input", "{}"),
            )
        }
    }

    private fun part(
        target: String,
        name: String,
    ) = Intent().setComponent(ComponentName(target, "$CODE.$name"))

    private fun attempt(
        name: String,
        call: () -> Unit,
    ) {
        show(
            name,
            try {
                call()
                "accepted"
            } catch (refused: SecurityException) {
                "refused"
            } catch (missing: RuntimeException) {
                "missing"
            },
        )
    }

    /** Подредено съобщение: ако никой не го е приел, първоначалният отговор остава. */
    private fun ask(
        name: String,
        intent: Intent,
    ) {
        show(name, "waiting")
        val answer =
            object : BroadcastReceiver() {
                override fun onReceive(
                    context: Context,
                    intent: Intent,
                ) {
                    show(name, if (resultCode == UNTOUCHED && resultData == null) "refused" else "accepted")
                }
            }
        sendOrderedBroadcast(intent, null, answer, Handler(Looper.getMainLooper()), UNTOUCHED, null, null)
    }

    private fun show(
        name: String,
        result: String,
    ) {
        lines[name] = result
        view.text = lines.entries.joinToString("\n") { "${it.key}: ${it.value}" }
    }

    private companion object {
        const val CODE = "io.github.dselenski.kambanka"
        const val UNTOUCHED = 77
    }
}
