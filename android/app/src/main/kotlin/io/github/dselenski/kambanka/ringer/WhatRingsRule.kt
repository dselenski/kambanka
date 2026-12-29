package io.github.dselenski.kambanka.ringer

internal const val MINUTE_MS = 60_000L

/** Отклонението, до което часовникът не се смята за преместен (BR4.10). */
private const val CLOCK_TOLERANCE_MS = MINUTE_MS

/** Правилото от BR4.2 до BR4.10 и К1. */
internal object WhatRingsRule : WhatRings {
    override fun decide(
        map: RingMap,
        presses: List<RingPress>,
        wake: RingerWake,
        now: Long,
    ): RingDecision {
        val intakes = KnownIntakes(map, presses)
        val open = intakes.all.filterNot { it.isAnswered(now) }
        val waiting = open.filter { it.ring.at <= now && now < it.limitAt }
        val marked = wake.startedFor(waiting, now)
        val waitingNow = waiting.map { WaitingIntake(it.ring.intakeKey, it.ring.plannedAt, it.limitAt, it.nextAttemptAt(now)) }

        return RingDecision(
            waiting = waitingNow,
            attempts = waiting.mapNotNull { it.attemptAt(now, marked) },
            shownKey = waiting.maxByOrNull { it.ring.at }?.ring?.intakeKey,
            expired = open.filter { it.limitAt <= now }.map { it.pressed },
            nextWakeAt =
                (
                    waitingNow.flatMap { listOfNotNull(it.nextAttemptAt, it.limitAt) } +
                        open.map { it.ring.at }.filter { it > now }
                ).minOrNull(),
            wake = marked,
        )
    }

    /** Белегът тръгва, когато има чакащ прием, за който важи. */
    private fun RingerWake.startedFor(
        waiting: List<KnownIntake>,
        now: Long,
    ): RingerWake {
        val since = ringNowSince ?: return this
        val starts = ringNowStartedAt == null && waiting.any { it.attemptsFrom(now) <= since }
        return if (starts) copy(ringNowStartedAt = now) else this
    }
}

/** Приемите от картата с приложените натискания след нея. */
internal class KnownIntakes(
    private val map: RingMap,
    presses: List<RingPress>,
) {
    private val byKey = LinkedHashMap<String, KnownIntake>()

    init {
        for (ring in map.rings) put(ring)
        for (press in presses) if (press.dataSetId == map.dataSetId) apply(press)
    }

    /** По реда, в който настъпват; при равен час редът е този в картата. */
    val all: List<KnownIntake> get() = byKey.values.sortedBy { it.ring.at }

    operator fun get(intakeKey: String): KnownIntake? = byKey[intakeKey]

    private fun put(ring: Ring) {
        byKey[ring.intakeKey] = KnownIntake(ring, map)
    }

    private fun apply(press: RingPress) {
        for (pressed in press.intakes) {
            val intake = byKey[pressed.intakeKey]
            when (press.action) {
                PressAction.TAKEN -> intake?.apply { takenBy = takenBy ?: press.pressNumber }
                PressAction.NO_ANSWER -> intake?.missed(pressed, press.pressedAt)
                PressAction.SILENCE -> intake?.silenced(pressed, press.pressedAt)
                PressAction.UNDO -> undo(press, pressed, intake)
            }
        }
    }

    private fun undo(
        press: RingPress,
        pressed: PressedIntake,
        intake: KnownIntake?,
    ) {
        // Когато отговорът вече е в картата, приемът го няма в нея.
        if (intake != null && intake.takenBy != press.undoesPressNumber) return
        val restored = press.restoredRings
        when {
            restored == null -> intake?.waitAgain(press.pressedAt)
            // Преди отговора е било „няма отговор“ и то пак важи.
            restored.isEmpty() -> intake?.takenBy = null
            else -> restored.filter { it.intakeKey == pressed.intakeKey }.forEach(::put)
        }
    }
}

/** Един прием и какво е натиснато за него. */
internal class KnownIntake(
    val ring: Ring,
    map: RingMap,
) {
    private val timing = map.timing
    private val retryMs = timing.retrySeconds * 1000L
    private val silenceMs = timing.afterSilenceSeconds * 1000L

    /** Номерът на натискането „Взех“ или null. */
    var takenBy: Int? = null

    private var missedAt: Long? = null
    private var attemptsFrom = ring.attemptsFrom

    /** По-ранното от края на времето за звънене и следващия прием (BR4.3). */
    val limitAt: Long =
        (ring.windowStart + map.durationMinutes.getValue(ring.medicineId) * MINUTE_MS).let { end ->
            ring.nextIntakeAt?.let { minOf(it, end) } ?: end
        }

    val pressed get() = PressedIntake(ring.intakeKey, ring.planVersionId, ring.plannedAt)

    /**
     * „Взех“ важи винаги. „Няма отговор“ не важи, когато часовникът после е
     * върнат: границата или самият запис са напред с повече от минута (BR4.10).
     */
    fun isAnswered(now: Long): Boolean {
        val missed = missedAt
        return takenBy != null ||
            missed != null &&
            maxOf(limitAt, missed) <= now + CLOCK_TOLERANCE_MS
    }

    /** Дали [action] вече няма какво да промени: приемът има отговор (К2). */
    fun isAlready(
        action: PressAction,
        intake: PressedIntake,
        at: Long,
    ): Boolean =
        when (action) {
            PressAction.TAKEN -> takenBy != null
            PressAction.NO_ANSWER -> intake.plannedAt == ring.plannedAt && isAnswered(at)
            PressAction.SILENCE -> isAnswered(at)
            PressAction.UNDO -> false
        }

    /** Откога се броят опитите; тишина от избързал часовник не важи (BR4.10). */
    fun attemptsFrom(now: Long): Long {
        val isFromFuture = attemptsFrom > ring.at && attemptsFrom > now + silenceMs + CLOCK_TOLERANCE_MS
        return if (isFromFuture) ring.at else attemptsFrom
    }

    /** „Няма отговор“ за друг час на същия прием не го затваря. */
    fun missed(
        intake: PressedIntake,
        pressedAt: Long,
    ) {
        if (intake.plannedAt == ring.plannedAt) missedAt = pressedAt
    }

    /** Тишина за стария час на приема не мести новия (FR8.8). */
    fun silenced(
        intake: PressedIntake,
        pressedAt: Long,
    ) {
        if (intake.planVersionId == ring.planVersionId) attemptsFrom = pressedAt + silenceMs
    }

    fun waitAgain(pressedAt: Long) {
        takenBy = null
        missedAt = null
        if (ring.at <= pressedAt) attemptsFrom = pressedAt + silenceMs
    }

    /** Началото на следващия опит след [now] или null, когато няма да звънне пак. */
    fun nextAttemptAt(now: Long): Long? {
        val from = attemptsFrom(now)
        val next = if (now < from) from else lastStart(now) + retryMs
        return next.takeIf { it < limitAt }
    }

    /** Опитът, който тече в [now]: по ред или по белега. */
    fun attemptAt(
        now: Long,
        wake: RingerWake,
    ): RingAttempt? {
        val from = attemptsFrom(now)
        if (now < from) return null
        val markedFrom = wake.ringNowStartedAt?.takeIf { from <= (wake.ringNowSince ?: return@takeIf false) }
        val endsAt =
            listOfNotNull(lastStart(now), markedFrom)
                .filter { it <= now }
                .maxOf { it + timing.attemptSeconds * 1000L }
                .coerceAtMost(limitAt)
        return if (now < endsAt) RingAttempt(ring.intakeKey, attemptNumber(lastStart(now)), endsAt) else null
    }

    /** Номерът на последния започнал опит; null, докато приемът е в тишина. */
    fun lastAttempt(now: Long): Int? = if (now < attemptsFrom(now)) null else attemptNumber(lastStart(now))

    private fun lastStart(now: Long): Long {
        val from = attemptsFrom(now)
        return from + (now - from) / retryMs * retryMs
    }

    /** Дали опит е трябвало да започне от [since] до [now]. */
    fun hasStartSince(
        since: Long,
        now: Long,
    ): Boolean = now >= attemptsFrom(now) && lastStart(now) >= since

    /** Броенето продължава и след „Спри звука“. */
    private fun attemptNumber(start: Long): Int = ((start - ring.at + retryMs - 1) / retryMs).toInt() + 1
}
