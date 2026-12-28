package io.github.dselenski.kambanka.ringer

import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

/** Най-високата версия на документ, която се чете (К1, К2, К3, К5). */
internal const val FORMAT_VERSION = 1

/** Имената и дозите за една карта (К1). Стоят само в защитената памет. */
internal data class RingTexts(
    val dataSetId: String,
    val mapVersion: Int,
    /** Име по лекарство. */
    val medicines: Map<String, String>,
    val doses: List<DoseText>,
)

internal data class DoseText(
    val planVersionId: String,
    val slotId: String?,
    val text: String,
)

/** Следа от звънене или от грешка (К5). */
internal data class RingTrace(
    val ringTraceId: Long,
    val occurredAt: Long,
    val intakeKey: String?,
    val attempt: Int?,
    val plannedAt: Long?,
    val actualAt: Long?,
    val code: String,
)

/** Превод на документите от К1, К2, К3 и К5 от и към текст. */
internal interface RingerCodec : RingerJson {
    /** @throws UnreadableDocument когато документът е повреден или от по-нова версия. */
    fun texts(text: String): RingTexts

    /** @throws UnreadableDocument когато редът е повреден или от по-нова версия. */
    fun trace(text: String): RingTrace

    fun write(press: RingPress): String

    fun write(wake: RingerWake): String

    fun write(trace: RingTrace): String
}

/** Преводът през четеца на JSON, който е част от Android. */
internal object JsonCodec : RingerCodec {
    override fun map(text: String): RingMap =
        document(text) {
            val timing = getJSONObject("timing")
            RingMap(
                dataSetId = requiredText("dataSetId"),
                replacesDataSetId = textOrNull("replacesDataSetId"),
                mapVersion = getInt("mapVersion"),
                lastPressNumber = getInt("lastPressNumber"),
                createdAt = getLong("createdAt"),
                coversUntil = getLong("coversUntil"),
                durationMinutes = objects("ringModes").associate { it.requiredText("medicineId") to it.getInt("durationMinutes") },
                timing =
                    RingTiming(
                        attemptSeconds = timing.getInt("attemptSeconds"),
                        retryMinutes = timing.getInt("retryMinutes"),
                        afterSilenceMinutes = timing.getInt("afterSilenceMinutes"),
                    ),
                rings = objects("rings").map { it.ring() },
            ).also(::check)
        }

    override fun press(text: String): RingPress = document(text) { press(getInt("pressNumber"), getInt("bootCount"), getLong("elapsedMs")) }

    /** Натискане от приложението: номера и времето от пускането ги дава Ringer (К2). */
    fun newPress(
        json: JSONObject,
        bootCount: Int,
        elapsedMs: Long,
    ): RingPress = document(json) { press(pressNumber = 0, bootCount, elapsedMs) }

    override fun wake(text: String): RingerWake =
        document(text) {
            RingerWake(
                pendingReasons = objects("pendingReasons").map { PendingReason(it.requiredText("reason"), it.longOrNull("wakeId")) },
                ringNowSince = longOrNull("ringNowSince"),
                ringNowStartedAt = longOrNull("ringNowStartedAt"),
            )
        }

    override fun texts(text: String): RingTexts =
        document(text) {
            RingTexts(
                dataSetId = requiredText("dataSetId"),
                mapVersion = getInt("mapVersion"),
                medicines = objects("medicines").associate { it.requiredText("medicineId") to it.requiredText("name") },
                doses = objects("doses").map { DoseText(it.requiredText("planVersionId"), it.textOrNull("slotId"), it.requiredText("text")) },
            )
        }

    override fun trace(text: String): RingTrace =
        document(text) {
            RingTrace(
                ringTraceId = getLong("ringTraceId"),
                occurredAt = getLong("occurredAt"),
                intakeKey = textOrNull("intakeKey"),
                attempt = intOrNull("attempt"),
                plannedAt = longOrNull("plannedAt"),
                actualAt = longOrNull("actualAt"),
                code = requiredText("code"),
            )
        }

    override fun write(press: RingPress): String = json(press).toString()

    fun json(press: RingPress): JSONObject =
        newDocument()
            .put("dataSetId", press.dataSetId)
            .put("pressNumber", press.pressNumber)
            .put("source", SOURCES.getValue(press.source))
            .put("action", ACTIONS.getValue(press.action))
            .put("intakes", JSONArray(press.intakes.map(::json)))
            .put("mapVersion", press.mapVersion)
            .put("pressedAt", press.pressedAt)
            .put("takenAt", press.takenAt)
            .put("undoesPressNumber", press.undoesPressNumber)
            .put("restoredRings", press.restoredRings?.let { rings -> JSONArray(rings.map(::json)) })
            .put("bootCount", press.bootCount)
            .put("elapsedMs", press.elapsedMs)

    override fun write(wake: RingerWake): String =
        newDocument()
            .put(
                "pendingReasons",
                JSONArray(wake.pendingReasons.map { JSONObject().put("reason", it.reason).put("wakeId", it.wakeId) }),
            ).put("ringNowSince", wake.ringNowSince)
            .put("ringNowStartedAt", wake.ringNowStartedAt)
            .toString()

    override fun write(trace: RingTrace): String = json(trace).toString()

    fun json(trace: RingTrace): JSONObject =
        newDocument()
            .put("ringTraceId", trace.ringTraceId)
            .put("occurredAt", trace.occurredAt)
            .put("intakeKey", trace.intakeKey)
            .put("attempt", trace.attempt)
            .put("plannedAt", trace.plannedAt)
            .put("actualAt", trace.actualAt)
            .put("code", trace.code)

    /** Правилото смята само с карта, в която всичко необходимо го има. */
    private fun check(map: RingMap) {
        val timing = map.timing
        requireReadable(timing.attemptSeconds > 0 && timing.retryMinutes > 0 && timing.afterSilenceMinutes > 0)
        requireReadable(map.rings.all { it.medicineId in map.durationMinutes })
        requireReadable(map.rings.zipWithNext().all { (first, second) -> first.at <= second.at })
    }

    private fun requireReadable(isRight: Boolean) {
        if (!isRight) throw UnreadableDocument("Картата има невъзможна стойност.")
    }

    private fun JSONObject.press(
        pressNumber: Int,
        bootCount: Int,
        elapsedMs: Long,
    ) = RingPress(
        dataSetId = requiredText("dataSetId"),
        pressNumber = pressNumber,
        source = SOURCES.keyOf(requiredText("source")),
        action = ACTIONS.keyOf(requiredText("action")),
        intakes = objects("intakes").map { PressedIntake(it.requiredText("intakeKey"), it.requiredText("planVersionId"), it.getLong("plannedAt")) },
        mapVersion = getInt("mapVersion"),
        pressedAt = getLong("pressedAt"),
        takenAt = longOrNull("takenAt"),
        undoesPressNumber = intOrNull("undoesPressNumber"),
        restoredRings = if (isNull("restoredRings")) null else objects("restoredRings").map { it.ring() },
        bootCount = bootCount,
        elapsedMs = elapsedMs,
    )

    private fun JSONObject.ring() =
        Ring(
            intakeKey = requiredText("intakeKey"),
            slotId = textOrNull("slotId"),
            planVersionId = requiredText("planVersionId"),
            personId = requiredText("personId"),
            medicineId = requiredText("medicineId"),
            plannedAt = getLong("plannedAt"),
            at = getLong("at"),
            windowStart = getLong("windowStart"),
            attemptsFrom = getLong("attemptsFrom"),
            countFrom = getLong("countFrom"),
            nextIntakeAt = longOrNull("nextIntakeAt"),
        )

    private fun json(ring: Ring) =
        JSONObject()
            .put("intakeKey", ring.intakeKey)
            .put("slotId", ring.slotId)
            .put("planVersionId", ring.planVersionId)
            .put("personId", ring.personId)
            .put("medicineId", ring.medicineId)
            .put("plannedAt", ring.plannedAt)
            .put("at", ring.at)
            .put("windowStart", ring.windowStart)
            .put("attemptsFrom", ring.attemptsFrom)
            .put("countFrom", ring.countFrom)
            .put("nextIntakeAt", ring.nextIntakeAt)

    private fun json(intake: PressedIntake) =
        JSONObject()
            .put("intakeKey", intake.intakeKey)
            .put("planVersionId", intake.planVersionId)
            .put("plannedAt", intake.plannedAt)

    private fun newDocument() = JSONObject().put("formatVersion", FORMAT_VERSION)

    private fun <T> document(
        text: String,
        read: JSONObject.() -> T,
    ): T = document(readable { JSONObject(text) }, read)

    private fun <T> document(
        json: JSONObject,
        read: JSONObject.() -> T,
    ): T =
        readable {
            if (json.getInt("formatVersion") > FORMAT_VERSION) throw UnreadableDocument("Документът е от по-нова версия.")
            json.read()
        }

    private fun <T> readable(read: () -> T): T =
        try {
            read()
        } catch (failure: JSONException) {
            // Съобщението на четеца може да цитира документа и не се носи нататък.
            throw UnreadableDocument("Документът е повреден: ${failure.javaClass.simpleName}.")
        }

    private fun <K> Map<K, String>.keyOf(code: String): K =
        entries.firstOrNull { it.value == code }?.key ?: throw UnreadableDocument("Непознат код в натискане.")

    private val SOURCES = mapOf(PressSource.REMINDER to "reminder", PressSource.APP to "app", PressSource.SYSTEM to "system")
    private val ACTIONS =
        mapOf(
            PressAction.TAKEN to "taken",
            PressAction.SILENCE to "silence",
            PressAction.NO_ANSWER to "noAnswer",
            PressAction.UNDO to "undo",
        )
}

internal fun JSONObject.objects(name: String): List<JSONObject> = getJSONArray(name).let { list -> List(list.length(), list::getJSONObject) }

/** Празната стойност е липсващо поле; самият четец би я върнал като думата „null“. */
internal fun JSONObject.requiredText(name: String): String =
    if (isNull(name)) throw JSONException("Липсва поле $name.") else getString(name)

private fun JSONObject.textOrNull(name: String): String? = if (isNull(name)) null else requiredText(name)

private fun JSONObject.intOrNull(name: String): Int? = if (isNull(name)) null else getInt(name)

private fun JSONObject.longOrNull(name: String): Long? = if (isNull(name)) null else getLong(name)
