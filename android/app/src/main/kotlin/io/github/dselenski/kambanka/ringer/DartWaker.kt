package io.github.dselenski.kambanka.ringer

import android.content.Context
import android.os.Handler
import android.os.Looper
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

/**
 * Буди Dart с чакащите причини (К3): едно събуждане наведнъж и най-много 60
 * секунди. Работи на главната нишка.
 */
internal class DartWaker(
    context: Context,
    private val runtime: RingerRuntime,
) {
    private val engine = DartEngine(context) { runtime.ringer }
    private val main = Handler(Looper.getMainLooper())
    private val lock = Awake(context, "dart")
    private val whenDone = mutableListOf<() -> Unit>()
    private val timeout = Runnable { onTimeout() }
    private var currentWakeId: Long? = null
    private var sentAt = 0L

    /** Dart още не е приключил или тепърва получава причините. */
    var isBusy = false
        private set

    /** Отворен е екран на приложението и той държи Dart жив. */
    val hasScreen: Boolean get() = engine.hasScreen

    fun attachScreen() = engine.attachScreen()

    fun detachScreen() {
        engine.detachScreen()
        if (!isBusy) engine.release()
    }

    /** [done] се вика, когато няма какво повече да се чака от Dart. */
    fun start(done: () -> Unit = {}) {
        whenDone += done
        if (!isBusy) next()
    }

    private fun next() {
        isBusy = true
        runtime.onWork {
            // Преди първото отключване Dart не се пуска (BR10.2).
            val message = if (runtime.facts.isUnlockedOnce()) runtime.core.startWake() else null
            runtime.onMain { if (message == null) finish() else send(message) }
        }
    }

    private fun send(message: WakeMessage) {
        val wakeId = message.wakeId
        currentWakeId = wakeId
        lock.hold(LIMIT_MS + LOCK_SPARE_MS)
        main.postDelayed(timeout, LIMIT_MS)
        val json =
            JSONObject()
                .put("formatVersion", FORMAT_VERSION)
                .put("wakeId", wakeId)
                .put("reasons", JSONArray(message.reasons))
        val host = RingerParts.dartHostForTests ?: engine
        sentAt = runtime.facts.elapsedMs()
        host.wake(json.toString()) { answer -> main.post { onAnswer(wakeId, answer) } }
        if (WakeReason.PRESS.text in message.reasons) runtime.variant.onStep(RingPath.PRESS, 5)
        runtime.variant.onStep(RingPath.WAKE, 8)
    }

    private fun onAnswer(
        wakeId: Long,
        answer: String,
    ) {
        // Закъснял отговор от прекратено събуждане не маха нищо.
        if (currentWakeId != wakeId) return
        endWake()
        runtime.variant.onTime(RingTime.DART_WORK, runtime.facts.elapsedMs() - sentAt)
        val isDone = isDone(wakeId, answer)
        if (!isDone) SystemLog.add(LogCode.DART_FAILED)
        runtime.onWork {
            if (isDone) runtime.core.finishWake(wakeId) else runtime.core.trace(TraceCode.WAKE_FAILED)
            // Причина, дошла междувременно, не чака следващото звънене.
            val hasNew = runtime.core.hasNewReasons()
            runtime.onMain { if (hasNew) next() else finish() }
        }
    }

    private fun isDone(
        wakeId: Long,
        answer: String,
    ): Boolean =
        try {
            val json = JSONObject(answer)
            json.getLong("wakeId") == wakeId && json.getString("result") == "done"
        } catch (_: JSONException) {
            false
        }

    /** Без отговор: причините остават за следващото събуждане. */
    private fun onTimeout() {
        endWake()
        SystemLog.add(LogCode.DART_TIMEOUT)
        runtime.onWork {
            runtime.core.trace(TraceCode.WAKE_TIMEOUT)
            runtime.onMain(::finish)
        }
    }

    private fun endWake() {
        currentWakeId = null
        main.removeCallbacks(timeout)
    }

    private fun finish() {
        isBusy = false
        lock.release()
        if (!hasScreen) engine.release()
        val callbacks = whenDone.toList()
        whenDone.clear()
        callbacks.forEach { it() }
        runtime.service?.finishIfDone()
    }

    private companion object {
        /** Срокът за Dart (NFR1.4). */
        const val LIMIT_MS = 60_000L
        const val LOCK_SPARE_MS = 5_000L
    }
}
