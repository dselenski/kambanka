package io.github.dselenski.kambanka.ringer

/**
 * Правилото „какво звъни“: чиста сметка без Android, часовник и файл.
 *
 * Същите данни и същият момент дават същия отговор. Примерите са в
 * contracts/what-rings/.
 */
interface WhatRings {
    /**
     * [presses] са натисканията с номер след [RingMap.lastPressNumber], по ред.
     * [now] е сегашният момент.
     */
    fun decide(
        map: RingMap,
        presses: List<RingPress>,
        wake: RingerWake,
        now: Long,
    ): RingDecision
}

data class RingDecision(
    /** Чакащите приеми по реда, в който са настъпили. */
    val waiting: List<WaitingIntake>,
    /** Опитите, които текат сега. Празно значи тишина. */
    val attempts: List<RingAttempt>,
    /** Приемът, който се вижда (BR4.8); null, когато никой не чака. */
    val shownKey: String?,
    /** Приемите, за които сега се записва „няма отговор“. */
    val expired: List<PressedIntake>,
    /** Следващият опит, граница или прием след сегашния момент; null, когато няма. */
    val nextWakeAt: Long?,
    /** Белегът след това решение. Който вика, го записва. */
    val wake: RingerWake,
)

data class WaitingIntake(
    val intakeKey: String,
    val plannedAt: Long,
    val limitAt: Long,
    /** Началото на следващия опит след сегашния момент; null, когато няма да звънне пак. */
    val nextAttemptAt: Long?,
)

data class RingAttempt(
    val intakeKey: String,
    /** Номерът на опита от 1; при звънене по белега е на последния опит по ред. */
    val attempt: Int,
    val endsAt: Long,
)

/** Проверката на номерата, преди нова карта да смени старата (К1). */
interface MapGate {
    /**
     * [accepted] е приетата карта или null, когато още няма.
     * [lastPressNumber] е последното записано натискане.
     */
    fun check(
        accepted: RingMap?,
        lastPressNumber: Int,
        next: RingMap,
    ): ApplyMapCode
}

enum class ApplyMapCode {
    ACCEPTED,
    OLDER_VERSION,
    MISSING_PRESSES,
    OTHER_DATA_SET,
    UNREADABLE,
    NO_SPACE,
    WRITE_FAILED,
}
