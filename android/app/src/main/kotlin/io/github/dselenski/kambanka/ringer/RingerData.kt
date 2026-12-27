package io.github.dselenski.kambanka.ringer

/*
 * Данните на Ringer. Полетата и имената са от К1, К2 и К3 в contracts/README.md.
 * Момент е цяло число: милисекунди от 1.1.1970 в UTC.
 */

/** Картата: какво звъни през следващите 30 дни. */
data class RingMap(
    val dataSetId: String,
    val replacesDataSetId: String?,
    val mapVersion: Int,
    val lastPressNumber: Int,
    val createdAt: Long,
    val coversUntil: Long,
    /** Време за звънене в минути по лекарство. */
    val durationMinutes: Map<String, Int>,
    val timing: RingTiming,
    /** Подредени по [Ring.at]. */
    val rings: List<Ring>,
)

data class RingTiming(
    val attemptSeconds: Int,
    val retryMinutes: Int,
    val afterSilenceMinutes: Int,
)

/** Един прием в картата. */
data class Ring(
    val intakeKey: String,
    val slotId: String?,
    val planVersionId: String,
    val personId: String,
    val medicineId: String,
    val plannedAt: Long,
    val at: Long,
    val windowStart: Long,
    val attemptsFrom: Long,
    val countFrom: Long,
    val nextIntakeAt: Long?,
)

enum class PressAction { TAKEN, SILENCE, NO_ANSWER, UNDO }

enum class PressSource { REMINDER, APP, SYSTEM }

/** Приемът, за който е натискането. */
data class PressedIntake(
    val intakeKey: String,
    val planVersionId: String,
    val plannedAt: Long,
)

/** Натискане или настъпила граница. */
data class RingPress(
    val dataSetId: String,
    val pressNumber: Int,
    val source: PressSource,
    val action: PressAction,
    val intakes: List<PressedIntake>,
    val mapVersion: Int,
    val pressedAt: Long,
    val takenAt: Long?,
    val undoesPressNumber: Int?,
    /** null: редовете не са известни. */
    val restoredRings: List<Ring>?,
    val bootCount: Int,
    val elapsedMs: Long,
)

/** Какво помни Ringer между две събуждания: причините за Dart и белегът „звъни веднага“. */
data class RingerWake(
    /** Причините от К3, които Dart още не е изпълнил. */
    val pendingReasons: List<PendingReason>,
    /** Кога телефонът е пуснат, приложението обновено или часовникът преместен. */
    val ringNowSince: Long?,
    /** Кога е тръгнало звъненето по белега; null, докато не е. */
    val ringNowStartedAt: Long?,
)

/** Причина и номерът на събуждането, с което е дадена на Dart; null, докато не е дадена. */
data class PendingReason(
    val reason: String,
    val wakeId: Long?,
)
