package io.github.dselenski.kambanka.ringer

/** Командите от К14 с проверката на входа им. */
internal enum class ProbeCommand(
    val text: String,
) {
    TEST_RINGS("testRings"),
    REMOVE_TEST_RINGS("removeTestRings"),
    READ_TEST_TRACES("readTestTraces"),
    ;

    /** Дали входът има точно познатите полета с възможни стойности (BR9.2). */
    fun accepts(input: Map<String, Any?>): Boolean = if (this == TEST_RINGS) isTestRings(input) else input.isEmpty()

    companion object {
        fun of(text: String?): ProbeCommand? = entries.firstOrNull { it.text == text }
    }
}

private const val STOP_AFTER = "stopAfter"
private const val TIMES = "times"
private val TIME_FIELDS = setOf("attemptSeconds", "retrySeconds", "silenceSeconds")
private val FIELDS = setOf("count", "everyMinutes", "firstAfterMinutes", "people", "kind")
private const val DAY_MINUTES = 24 * 60

private fun isTestRings(input: Map<String, Any?>): Boolean {
    if (input.keys - STOP_AFTER - TIMES != FIELDS) return false
    val count = input["count"].within(1, 100) ?: return false
    val every = input["everyMinutes"].within(1, DAY_MINUTES) ?: return false
    val first = input["firstAfterMinutes"].within(1, DAY_MINUTES) ?: return false
    if (input["people"] != 1 || input["kind"] != "daily") return false
    // Часът се закръгля нагоре, затова и последното трябва да е преди пълен ден.
    if (first + (count - 1) * every >= DAY_MINUTES) return false
    if (TIMES in input && !isTimes(input[TIMES])) return false
    return STOP_AFTER !in input || stopAfter(input) != null
}

/** По-кратките времена на пробите; всяко е задължително. */
private fun isTimes(times: Any?): Boolean =
    times is Map<*, *> && times.keys == TIME_FIELDS && times.values.all { it.within(5, 3600) != null }

private fun Any?.within(
    from: Int,
    to: Int,
): Int? = (this as? Int)?.takeIf { it in from..to }

/** След коя стъпка от reliability-design.md спира процесът. */
internal data class StopStep(
    val path: RingPath,
    val step: Int,
)

/** Стъпката от входа или null, когато я няма или е невъзможна. */
internal fun stopAfter(input: Map<String, Any?>): StopStep? {
    val fields = input[STOP_AFTER] as? Map<*, *> ?: return null
    if (fields.keys != setOf("path", "step")) return null
    val (path, last) =
        when (fields["path"]) {
            "wake" -> RingPath.WAKE to 8
            "press" -> RingPath.PRESS to 5
            else -> return null
        }
    return fields["step"].within(1, last)?.let { StopStep(path, it) }
}
