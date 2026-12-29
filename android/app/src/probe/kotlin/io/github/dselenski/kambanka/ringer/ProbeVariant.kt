package io.github.dselenski.kambanka.ringer

import android.os.Process
import android.util.Log
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject
import java.io.IOException

internal fun createVariant(
    open: Disk,
    guarded: () -> Disk?,
    time: PhoneTime,
): RingerVariant = ProbeVariant(guarded, StopPoint(open, time, SystemLog) { Process.killProcess(Process.myPid()) })

/**
 * Пробният вариант (К14): пази една заявка от компютъра, дава я на Dart и
 * връща резултата ѝ на части. Следващата заявка замества предишната.
 */
internal class ProbeVariant(
    private val guarded: () -> Disk?,
    private val stop: StopPoint,
) : RingerVariant {
    override fun onStep(
        path: RingPath,
        step: Int,
    ) = stop.onStep(path, step)

    /** Кодът и числото са за измерванията; в изданието този ред го няма. */
    override fun onTime(
        time: RingTime,
        ms: Long,
    ) {
        Log.i("Kambanka", "${time.name} $ms")
    }

    override fun call(
        method: String,
        arguments: JSONObject,
    ): JSONObject? =
        when (method) {
            "takeTestRequest" -> take()
            "finishTestRequest" -> finish(arguments)
            else -> null
        }

    /** Нова заявка. Отговаря с номера ѝ или с код защо не е приета. */
    @Synchronized
    fun add(
        command: String?,
        inputText: String,
    ): JSONObject {
        val disk = guarded() ?: return error(LOCKED)
        val input =
            try {
                JSONObject(inputText)
            } catch (_: JSONException) {
                return error(BAD_INPUT)
            }
        if (ProbeCommand.of(command)?.accepts(input.asMap()) != true) return error(BAD_INPUT)
        return try {
            val number = (read(disk)?.getInt(NUMBER) ?: 0) + 1
            disk.replace(FILE, JSONObject().put(NUMBER, number).put(COMMAND, command).put(INPUT, input).toString())
            JSONObject().put(NUMBER, number)
        } catch (failure: IOException) {
            error(if (failure.isNoSpace()) "noSpace" else "writeFailed")
        }
    }

    /** Въпрос за резултата, на части от по [PART_ROWS] реда. */
    @Synchronized
    fun answer(
        command: String?,
        number: Int,
        part: Int,
    ): JSONObject {
        val disk = guarded() ?: return error(LOCKED)
        val request = read(disk)?.takeIf { it.getInt(NUMBER) == number && it.getString(COMMAND) == command } ?: return error(BAD_INPUT)
        val result = request.optJSONObject(RESULT) ?: return JSONObject().put(STATE, "pending")
        val done = JSONObject().put(STATE, "done")
        val rows = result.optJSONArray(ROWS) ?: return done.put(ERROR, result.getString(ERROR))
        val parts = maxOf(1, (rows.length() + PART_ROWS - 1) / PART_ROWS)
        if (part !in 1..parts) return error(BAD_INPUT)
        val from = (part - 1) * PART_ROWS
        val shown = (from until minOf(from + PART_ROWS, rows.length())).map(rows::getJSONObject)
        return done.put("part", part).put("parts", parts).put(ROWS, JSONArray(shown))
    }

    /** Чакащата заявка за Dart; празен обект, когато няма. */
    @Synchronized
    private fun take(): JSONObject = guarded()?.let(::read)?.takeUnless { it.has(RESULT) } ?: JSONObject()

    @Synchronized
    private fun finish(arguments: JSONObject): JSONObject {
        val disk = guarded() ?: throw BadCallException()
        val request = read(disk)
        // Междувременно е дошла нова заявка: този резултат вече не е нужен.
        if (request?.getInt(NUMBER) != arguments.getInt(NUMBER)) return JSONObject()
        val rows = arguments.optJSONArray(ROWS)
        if (rows != null) prepareStop(request, rows)
        val result = if (rows != null) JSONObject().put(ROWS, rows) else error(arguments.requiredText(ERROR))
        disk.replace(FILE, request.put(RESULT, result).toString())
        return JSONObject()
    }

    /** Спирането е готово, преди компютърът да научи, че заявката е изпълнена. */
    private fun prepareStop(
        request: JSONObject,
        rows: JSONArray,
    ) {
        val command = ProbeCommand.of(request.getString(COMMAND))
        if (command == ProbeCommand.READ_TEST_TRACES) return
        val at = stopAfter(request.getJSONObject(INPUT).asMap())
        when (at?.path) {
            null -> stop.clear()
            RingPath.WAKE -> stop.set(at, notBefore = rows.getJSONObject(0).getLong("plannedAt"))
            RingPath.PRESS -> stop.set(at, notBefore = 0)
        }
    }

    /** Последната заявка; нечетим файл е все едно няма: следващата го заменя. */
    private fun read(disk: Disk): JSONObject? =
        try {
            disk.read(FILE)?.let(::JSONObject)
        } catch (_: JSONException) {
            null.also { SystemLog.add(LogCode.LINE_SKIPPED) }
        }

    private fun error(code: String) = JSONObject().put(ERROR, code)

    private fun JSONObject.asMap(): Map<String, Any?> =
        keys().asSequence().associateWith { key -> get(key).let { if (it is JSONObject) it.asMap() else it } }

    private companion object {
        const val FILE = "test-request.json"
        const val NUMBER = "requestNumber"
        const val COMMAND = "command"
        const val INPUT = "input"
        const val RESULT = "result"
        const val ROWS = "rows"
        const val ERROR = "error"
        const val STATE = "state"
        const val LOCKED = "locked"
        const val BAD_INPUT = "badInput"
        const val PART_ROWS = 100
    }
}
