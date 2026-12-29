package io.github.dselenski.kambanka.ringer

import java.io.IOException

/** Времето на телефона. */
internal interface PhoneTime {
    /** Сегашният момент. */
    fun now(): Long

    /** Кое поред е пускането на телефона. */
    fun bootCount(): Int

    /** Милисекунди от пускането на телефона. */
    fun elapsedMs(): Long
}

/** Какво е станало с натискане (К2). */
internal sealed interface PressResult {
    data class Saved(
        val pressNumber: Int,
    ) : PressResult

    data object AlreadyAnswered : PressResult

    data object OtherDataSet : PressResult

    data class NotSaved(
        val isNoSpace: Boolean,
    ) : PressResult
}

/** Приемът, който се вижда, с всичко за прозореца, известието и бутона им. */
internal data class ShownIntake(
    val intake: PressedIntake,
    val dataSetId: String,
    val mapVersion: Int,
    val limitAt: Long,
    val nextAttemptAt: Long?,
    /** null преди първото отключване и когато текстовете ги няма (BR6.1, BR6.3). */
    val medicine: String?,
    val dose: String?,
)

/** Чакащ прием в един момент. */
internal data class WaitingNow(
    val intake: PressedIntake,
    val limitAt: Long,
    /** Последният опит по ред; null, докато приемът е в тишина. */
    val lastAttempt: Int?,
)

/** Какво знае Ringer в един момент. */
internal data class Snapshot(
    val now: Long,
    val map: StoredMap,
    val waiting: List<WaitingNow>,
    /** Сега е настъпила граница. */
    val hasMissed: Boolean,
    val attempts: List<RingAttempt>,
    val shown: ShownIntake?,
    val nextWakeAt: Long?,
    val attemptMs: Long,
    val silenceMs: Long,
)

/**
 * Логиката на Ringer без Android: данните му и какво се прави с тях.
 *
 * Всички действия минават едно след друго. Новата карта се чете и пише
 * настрани, преди да дойде редът ѝ, затова натискане не я чака.
 */
internal class RingerCore(
    private val store: RingerStore,
    private val codec: RingerCodec,
    private val time: PhoneTime,
    private val log: RingerLog,
    private val rule: WhatRings = RingerParts.whatRings(),
    private val gate: MapGate = RingerParts.mapGate(),
) {
    private val queue = Any()
    private val mapTurn = Any()

    /** Следите, за които не е имало място. Опитват се пак, докато процесът е жив. */
    private var unsavedTraces = emptyList<RingTrace>()

    /** Приемите, чието „няма отговор“ не се е записало и вече има следа за това. */
    private var reportedMisses = emptySet<String>()
    private var lastWakeId = 0L

    fun hasMap(): Boolean = store.hasMap()

    fun now(): Long = time.now()

    fun bootCount(): Int = time.bootCount()

    fun elapsedMs(): Long = time.elapsedMs()

    /** Приетата карта и номерът на последното натискане за нея. */
    fun <T> state(read: (RingMap?, lastPressNumber: Int) -> T): T =
        synchronized(queue) {
            val map = readyMap()
            read(map, lastPressNumber(map))
        }

    /**
     * Решава какво звъни сега и записва настъпилите граници (BR4.4).
     * [isAfterBoot] е първото решение след пускане на телефона.
     */
    fun snapshot(isAfterBoot: Boolean = false): Snapshot =
        synchronized(queue) {
            val now = time.now()
            val stored = store.map()
            if (stored !is StoredMap.Ready) return@synchronized withoutMap(stored, now)
            val map = stored.map
            val decision = rule.decide(map, pendingPresses(map), store.wake(), now)
            store.saveWake(decision.wake)
            recordMissed(map, decision.expired, isAfterBoot, now)
            val intakes = KnownIntakes(map, pendingPresses(map))
            val waiting = decision.waiting.mapNotNull { intakes[it.intakeKey] }
            Snapshot(
                now = now,
                map = stored,
                waiting = waiting.map { WaitingNow(it.pressed, it.limitAt, it.lastAttempt(now)) },
                hasMissed = decision.expired.isNotEmpty(),
                attempts = decision.attempts,
                shown = waiting.firstOrNull { it.ring.intakeKey == decision.shownKey }?.let { shown(map, it, now) },
                nextWakeAt = decision.nextWakeAt,
                attemptMs = map.timing.attemptSeconds * 1000L,
                silenceMs = map.timing.afterSilenceSeconds * 1000L,
            )
        }

    private fun withoutMap(
        stored: StoredMap,
        now: Long,
    ) = Snapshot(
        now,
        stored,
        waiting = emptyList(),
        hasMissed = false,
        attempts = emptyList(),
        shown = null,
        nextWakeAt = null,
        attemptMs = DEFAULT_ATTEMPT_MS,
        silenceMs = DEFAULT_SILENCE_MS,
    )

    private fun shown(
        map: RingMap,
        known: KnownIntake,
        now: Long,
    ): ShownIntake {
        val ring = known.ring
        val texts = store.texts(map)
        return ShownIntake(
            intake = known.pressed,
            dataSetId = map.dataSetId,
            mapVersion = map.mapVersion,
            limitAt = known.limitAt,
            nextAttemptAt = known.nextAttemptAt(now),
            medicine = texts?.medicines?.get(ring.medicineId),
            dose = texts?.doses?.firstOrNull { it.planVersionId == ring.planVersionId && it.slotId == ring.slotId }?.text,
        )
    }

    private fun recordMissed(
        map: RingMap,
        expired: List<PressedIntake>,
        isAfterBoot: Boolean,
        now: Long,
    ) {
        if (expired.isEmpty()) return
        val press = newPress(map.dataSetId, map.mapVersion, PressSource.SYSTEM, PressAction.NO_ANSWER, expired, now)
        val result = save(press, map)
        if (result is PressResult.Saved) {
            if (isAfterBoot) for (intake in expired) trace(TraceCode.AFTER_BOOT, intake, attempt = 1, actualAt = null)
            reportedMisses = emptySet()
        } else {
            val keys = expired.map { it.intakeKey }.toSet()
            if (!reportedMisses.containsAll(keys)) trace(TraceCode.PRESS_FAILED)
            reportedMisses = keys
        }
    }

    /**
     * Натискане от прозореца или известието. „Взех“ не чака четенето на картата:
     * бутонът носи всичко необходимо.
     */
    fun press(
        action: PressAction,
        intakes: List<PressedIntake>,
        dataSetId: String,
        mapVersion: Int,
        pressedAt: Long,
    ): PressResult =
        synchronized(queue) {
            val press = newPress(dataSetId, mapVersion, PressSource.REMINDER, action, intakes, pressedAt)
            val known =
                try {
                    store.presses().filter { it.dataSetId == dataSetId }
                } catch (failure: IOException) {
                    log.add(LogCode.PRESSES_UNREADABLE)
                    return@synchronized failure.asResult()
                }
            // „Опитай пак“ върху вече записано е успех (BR5.2).
            if (action == PressAction.TAKEN && intakes.all { isTaken(it, known) }) return@synchronized PressResult.AlreadyAnswered
            val last = known.lastOrNull()?.pressNumber ?: lastPressNumber(readyMap()?.takeIf { it.dataSetId == dataSetId })
            append(press.copy(pressNumber = last + 1))
        }

    private fun isTaken(
        intake: PressedIntake,
        presses: List<RingPress>,
    ): Boolean {
        val last =
            presses.lastOrNull { press ->
                press.action in listOf(PressAction.TAKEN, PressAction.UNDO) &&
                    press.intakes.any { it.intakeKey == intake.intakeKey }
            }
        return last?.action == PressAction.TAKEN
    }

    /** Натискане от приложението; номера го дава Ringer (К2). */
    fun addPress(press: RingPress): PressResult =
        synchronized(queue) {
            val map = readyMap()
            if (map == null || map.dataSetId != press.dataSetId) return@synchronized PressResult.OtherDataSet
            save(press, map)
        }

    private fun save(
        press: RingPress,
        map: RingMap,
    ): PressResult {
        val pending =
            try {
                pendingFrom(store.presses(), map)
            } catch (failure: IOException) {
                log.add(LogCode.PRESSES_UNREADABLE)
                return failure.asResult()
            }
        val intakes = KnownIntakes(map, pending)
        if (press.intakes.all { intakes[it.intakeKey]?.isAlready(press.action, it, press.pressedAt) == true }) {
            return PressResult.AlreadyAnswered
        }
        return append(press.copy(pressNumber = lastPressNumber(map) + 1))
    }

    private fun append(press: RingPress): PressResult =
        try {
            store.addPress(press)
            PressResult.Saved(press.pressNumber)
        } catch (failure: IOException) {
            log.add(LogCode.PRESS_NOT_SAVED)
            failure.asResult()
        }

    private fun IOException.asResult() = PressResult.NotSaved(isNoSpace())

    fun newPress(
        dataSetId: String,
        mapVersion: Int,
        source: PressSource,
        action: PressAction,
        intakes: List<PressedIntake>,
        pressedAt: Long,
    ) = RingPress(
        dataSetId = dataSetId,
        pressNumber = 0,
        source = source,
        action = action,
        intakes = intakes,
        mapVersion = mapVersion,
        pressedAt = pressedAt,
        takenAt = pressedAt.takeIf { action == PressAction.TAKEN },
        undoesPressNumber = null,
        restoredRings = null,
        bootCount = time.bootCount(),
        elapsedMs = time.elapsedMs(),
    )

    /** Натисканията, които приетата карта още не е погълнала (К2). */
    fun presses(
        dataSetId: String,
        after: Int,
    ): List<RingPress> =
        synchronized(queue) {
            val map = readyMap()?.takeIf { it.dataSetId == dataSetId }
            store.presses().filter { it.dataSetId == dataSetId && it.pressNumber > maxOf(after, map?.lastPressNumber ?: 0) }
        }

    /** Приема картата и текстовете заедно или нито едно от двете (К1). */
    fun applyMap(
        mapText: String,
        textsText: String,
    ): ApplyMapCode =
        synchronized(mapTurn) {
            try {
                val next = codec.map(mapText)
                val texts = codec.texts(textsText)
                if (texts.dataSetId != next.dataSetId || texts.mapVersion != next.mapVersion) return@synchronized ApplyMapCode.UNREADABLE
                val early = check(next)
                if (early != ApplyMapCode.ACCEPTED) return@synchronized early
                store.writeTexts(texts, textsText)
                store.putMapAside(mapText)
                accept(next)
            } catch (_: UnreadableDocument) {
                ApplyMapCode.UNREADABLE
            } catch (failure: IOException) {
                log.add(LogCode.MAP_NOT_SAVED)
                if (failure.isNoSpace()) ApplyMapCode.NO_SPACE else ApplyMapCode.WRITE_FAILED
            }
        }

    private fun check(next: RingMap) = state { accepted, last -> gate.check(accepted, last, next) }

    private fun accept(next: RingMap): ApplyMapCode =
        synchronized(queue) {
            // Докато картата се е писала настрани, може да е дошло натискане.
            val code = check(next)
            if (code == ApplyMapCode.ACCEPTED) {
                store.acceptMap(next)
                store.dropOldTexts(next)
                store.dropAbsorbedPresses(next)
            } else {
                store.dropMapAside()
            }
            code
        }

    fun traces(after: Long): List<RingTrace> = synchronized(queue) { store.traces().filter { it.ringTraceId > after } }

    /** @throws IOException когато следите не са махнати. */
    fun dropTraces(upTo: Long) =
        synchronized(queue) {
            val all = store.traces()
            val left = all.filter { it.ringTraceId > upTo }
            if (left.size < all.size) store.keepTraces(left)
        }

    /** Следа от звънене. Провалът ѝ не спира нищо. */
    fun trace(
        code: TraceCode,
        intake: PressedIntake?,
        attempt: Int?,
        actualAt: Long?,
    ) = synchronized(queue) {
        // Номерът не се повтаря и след като прочетените следи са махнати.
        val last = (store.traces() + unsavedTraces).maxOfOrNull { it.ringTraceId } ?: 0
        val now = time.now()
        unsavedTraces += RingTrace(maxOf(last + 1, now), now, intake?.intakeKey, attempt, intake?.plannedAt, actualAt, code.text)
        saveTraces()
    }

    /** Следа за грешка: само код и момент (К5). */
    fun trace(code: TraceCode) = trace(code, intake = null, attempt = null, actualAt = null)

    private fun saveTraces() {
        try {
            while (unsavedTraces.isNotEmpty()) {
                store.addTrace(unsavedTraces.first())
                unsavedTraces = unsavedTraces.drop(1)
            }
        } catch (_: IOException) {
            log.add(LogCode.TRACE_NOT_SAVED)
            unsavedTraces = unsavedTraces.takeLast(MAX_UNSAVED_TRACES)
        }
    }

    /** Слага белега „звъни веднага“ (BR4.6). */
    fun markRingNow() =
        synchronized(queue) {
            store.saveWake(store.wake().copy(ringNowSince = time.now(), ringNowStartedAt = null))
        }

    /**
     * Събуждането е било за [plannedAt], а Android го дава чак сега. Когато
     * опитът вече е изтекъл, без да е звънял, приемът звъни веднага: иначе
     * закъсняло събуждане би било пропуснато напомняне (BR4.12).
     */
    fun catchUp(plannedAt: Long) =
        synchronized(queue) {
            val now = time.now()
            val map = (store.map() as? StoredMap.Ready)?.map ?: return@synchronized
            val decision = rule.decide(map, pendingPresses(map), store.wake(), now)
            if (decision.attempts.isNotEmpty()) return@synchronized
            val intakes = KnownIntakes(map, pendingPresses(map))
            if (decision.waiting.any { intakes[it.intakeKey]?.hasStartSince(plannedAt, now) == true }) markRingNow()
        }

    /** Причина за Dart, която чака да бъде изпълнена (К3). */
    fun addReason(reason: WakeReason) = addReason(reason.text)

    fun addReason(reason: String) =
        synchronized(queue) {
            val wake = store.wake()
            val new = PendingReason(reason, wakeId = null)
            if (new !in wake.pendingReasons) store.saveWake(wake.copy(pendingReasons = wake.pendingReasons + new))
        }

    /** След първото отключване всичко събрано става едно `unlocked`. */
    fun gatherReasons() =
        synchronized(queue) {
            store.saveWake(store.wake().copy(pendingReasons = listOf(PendingReason(WakeReason.UNLOCKED.text, wakeId = null))))
        }

    fun hasReasons(): Boolean = synchronized(queue) { store.wake().pendingReasons.isNotEmpty() }

    /** Дошла е причина, която още не е давана на Dart. */
    fun hasNewReasons(): Boolean = synchronized(queue) { store.wake().pendingReasons.any { it.wakeId == null } }

    /** Дава на Dart всички чакащи причини под един номер; null, когато няма. */
    fun startWake(): WakeMessage? =
        synchronized(queue) {
            val wake = store.wake()
            if (wake.pendingReasons.isEmpty()) return@synchronized null
            val wakeId = maxOf(lastWakeId, wake.pendingReasons.maxOf { it.wakeId ?: 0 }) + 1
            lastWakeId = wakeId
            store.saveWake(wake.copy(pendingReasons = wake.pendingReasons.map { it.copy(wakeId = wakeId) }))
            WakeMessage(wakeId, wake.pendingReasons.map { it.reason }.distinct())
        }

    /** Dart е приключил с `done`: отпадат само причините от неговото събуждане. */
    fun finishWake(wakeId: Long) =
        synchronized(queue) {
            val wake = store.wake()
            store.saveWake(wake.copy(pendingReasons = wake.pendingReasons.filter { it.wakeId != wakeId }))
        }

    private fun readyMap(): RingMap? = (store.map() as? StoredMap.Ready)?.map

    /** @throws IOException когато натисканията не се четат. */
    private fun lastPressNumber(map: RingMap?): Int {
        val last = store.presses().lastOrNull { map == null || it.dataSetId == map.dataSetId }?.pressNumber ?: 0
        return maxOf(last, map?.lastPressNumber ?: 0)
    }

    /** Когато натисканията не се четат, приемите звънят: по-безопасно е от тишина. */
    private fun pendingPresses(map: RingMap): List<RingPress> =
        try {
            pendingFrom(store.presses(), map)
        } catch (_: IOException) {
            log.add(LogCode.PRESSES_UNREADABLE)
            emptyList()
        }

    private fun pendingFrom(
        presses: List<RingPress>,
        map: RingMap,
    ) = presses.filter { it.dataSetId == map.dataSetId && it.pressNumber > map.lastPressNumber }

    private companion object {
        /** Докато картата не се чете, важат стойностите от BR4.2 и BR4.5. */
        const val DEFAULT_ATTEMPT_MS = 2 * MINUTE_MS
        const val DEFAULT_SILENCE_MS = 5 * MINUTE_MS
        const val MAX_UNSAVED_TRACES = 100
    }
}

/** Съобщението `wake` за Dart (К3). */
internal data class WakeMessage(
    val wakeId: Long,
    val reasons: List<String>,
)

/** Причините от К3. `testCommand` е само в пробния вариант. */
internal enum class WakeReason(
    val text: String,
) {
    RING("ring"),
    PRESS("press"),
    LIMIT("limit"),
    UNLOCKED("unlocked"),
    APP_UPDATED("appUpdated"),
    CLOCK_CHANGED("clockChanged"),
    ZONE_CHANGED("zoneChanged"),
    MAP_MISSING("mapMissing"),
}

/** Кодовете на следите от К5. */
internal enum class TraceCode(
    val text: String,
) {
    RANG("rang"),
    VIBRATE_ONLY("vibrateOnly"),
    NOTIFICATION_ONLY("notificationOnly"),
    SOUND_FAILED("soundFailed"),
    NOT_SHOWN("notShown"),
    AFTER_BOOT("afterBoot"),
    BACKUP_USED("backupUsed"),
    WAKE_TIMEOUT("wakeTimeout"),
    WAKE_FAILED("wakeFailed"),
    PRESS_FAILED("pressFailed"),
}
