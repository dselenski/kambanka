package io.github.dselenski.kambanka.ringer

import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

/** Какво може да поиска Dart от телефона (К4). */
internal interface PhoneActions {
    /** Зоната на телефона, например Europe/Sofia. */
    fun currentZone(): String

    fun permissions(): Map<PermissionKind, PermissionState>

    /** Отваря настройката; false, когато няма как. */
    fun openSetting(kind: PermissionKind): Boolean

    /** Човекът казва, че е включил пускането след рестарт. */
    fun confirmAutoStart()

    fun autoStartGuide(): AutoStartGuide

    /** Отваря прозореца без звук и без натискане; false, когато не може. */
    fun openReminder(): Boolean

    fun showMissed(
        title: String,
        body: String,
    )

    fun hideMissed()

    /** Картата или натисканията са други: решава се наново какво звъни. */
    fun ringsChanged()
}

internal enum class PermissionKind(
    val text: String,
) {
    NOTIFICATIONS("notifications"),
    EXACT_ALARM("exactAlarm"),
    FULL_SCREEN("fullScreen"),

    /** Пускане след рестарт; само когато има какво да се иска. */
    AUTO_START("autoStart"),
}

internal enum class PermissionState(
    val text: String,
) {
    OK("ok"),
    BLOCKED("blocked"),
    UNKNOWN("unknown"),
}

/** Извикване, което договорите не познават, или с грешни аргументи. */
internal class BadCallException : Exception("Непознато или сгрешено извикване.")

/** Извикванията от Dart с техния JSON (К1, К2, К4, К5). */
internal class RingerCalls(
    private val core: RingerCore,
    private val phone: PhoneActions,
    private val variant: RingerVariant,
) : Ringer {
    override fun call(
        method: String,
        argumentsJson: String,
    ): String =
        try {
            answer(method, JSONObject(argumentsJson)).toString()
        } catch (_: JSONException) {
            // Съобщението на четеца може да цитира име и не се носи нататък.
            throw BadCallException()
        }

    private fun answer(
        method: String,
        arguments: JSONObject,
    ): JSONObject =
        when (method) {
            "ringerState" -> ringerState()
            "applyMap" -> applyMap(arguments)
            "readPresses" -> readPresses(arguments)
            "addPress" -> addPress(arguments)
            "readTraces" -> JSONObject().put("traces", JSONArray(core.traces(arguments.getLong("after")).map(JsonCodec::json)))
            "dropTraces" -> done { core.dropTraces(arguments.getLong("upTo")) }
            "currentZone" -> JSONObject().put("zone", phone.currentZone())
            "phoneState" -> phoneState()
            "openSetting" -> openSetting(arguments.requiredText("kind"))
            "confirmSetting" -> confirmSetting(arguments.requiredText("kind"))
            "openReminder" -> openReminder(arguments.requiredText("intakeKey"))
            "showQuiet" ->
                done {
                    checkTarget(arguments)
                    phone.showMissed(arguments.requiredText("title"), arguments.requiredText("body"))
                }
            "hideQuiet" ->
                done {
                    checkTarget(arguments)
                    phone.hideMissed()
                }
            else -> variant.call(method, arguments) ?: throw BadCallException()
        }

    private fun ringerState() =
        core.state { map, lastPressNumber ->
            JSONObject()
                .put("acceptedDataSetId", map?.dataSetId ?: JSONObject.NULL)
                .put("acceptedMapVersion", map?.mapVersion ?: 0)
                .put("lastPressNumber", lastPressNumber)
                .put("bootCount", core.bootCount())
        }

    private fun applyMap(arguments: JSONObject): JSONObject {
        val code = core.applyMap(arguments.getJSONObject("ringMap").toString(), arguments.getJSONObject("ringTexts").toString())
        if (code == ApplyMapCode.ACCEPTED) phone.ringsChanged()
        return core.state { map, _ ->
            JSONObject()
                .put("result", code.text)
                .put("acceptedMapVersion", map?.mapVersion ?: 0)
                .put("acceptedDataSetId", map?.dataSetId ?: JSONObject.NULL)
        }
    }

    private fun readPresses(arguments: JSONObject) =
        JSONObject().put(
            "presses",
            JSONArray(core.presses(arguments.requiredText("dataSetId"), arguments.getInt("after")).map(JsonCodec::json)),
        )

    private fun addPress(arguments: JSONObject): JSONObject {
        val press =
            try {
                JsonCodec.newPress(arguments, core.bootCount(), core.elapsedMs())
            } catch (_: UnreadableDocument) {
                throw BadCallException()
            }
        val answer = JSONObject()
        when (val result = core.addPress(press)) {
            is PressResult.Saved -> {
                phone.ringsChanged()
                answer.put("result", "ok").put("pressNumber", result.pressNumber)
            }
            PressResult.AlreadyAnswered -> answer.put("result", "alreadyAnswered")
            PressResult.OtherDataSet -> answer.put("result", "otherDataSet")
            is PressResult.NotSaved -> answer.put("result", if (result.isNoSpace) "noSpace" else "writeFailed")
        }
        return answer
    }

    private fun phoneState() =
        JSONObject().put(
            "permissions",
            JSONArray(
                phone.permissions().map { (kind, state) ->
                    JSONObject().put("kind", kind.text).put("state", state.text).apply {
                        if (kind == PermissionKind.AUTO_START) put("guide", phone.autoStartGuide().text)
                    }
                },
            ),
        )

    private fun openSetting(kind: String): JSONObject {
        val known = PermissionKind.entries.firstOrNull { it.text == kind } ?: throw BadCallException()
        return JSONObject().put("result", if (phone.openSetting(known)) "opened" else "notAvailable")
    }

    /** Другите разрешения телефонът казва сам. */
    private fun confirmSetting(kind: String): JSONObject {
        if (kind != PermissionKind.AUTO_START.text) throw BadCallException()
        return done { phone.confirmAutoStart() }
    }

    private fun openReminder(intakeKey: String): JSONObject {
        val isWaiting = core.snapshot().waiting.any { it.intake.intakeKey == intakeKey }
        return JSONObject().put("result", if (isWaiting && phone.openReminder()) "opened" else "notWaiting")
    }

    private fun checkTarget(arguments: JSONObject) {
        if (arguments.requiredText("target") != "missedIntakes") throw BadCallException()
    }

    private fun done(action: () -> Unit): JSONObject {
        action()
        return JSONObject()
    }

    private val ApplyMapCode.text
        get() =
            when (this) {
                ApplyMapCode.ACCEPTED -> "accepted"
                ApplyMapCode.OLDER_VERSION -> "olderVersion"
                ApplyMapCode.MISSING_PRESSES -> "missingPresses"
                ApplyMapCode.OTHER_DATA_SET -> "otherDataSet"
                ApplyMapCode.UNREADABLE -> "unreadable"
                ApplyMapCode.NO_SPACE -> "noSpace"
                ApplyMapCode.WRITE_FAILED -> "writeFailed"
            }
}
