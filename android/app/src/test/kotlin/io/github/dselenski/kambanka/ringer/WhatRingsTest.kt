package io.github.dselenski.kambanka.ringer

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Малките тестове за правилото „какво звъни“. Часовете са от 12.01.2027 в София. */
class WhatRingsTest {
    private val rule = RingerParts.whatRings()
    private val noWake = RingerWake(emptyList(), ringNowSince = null, ringNowStartedAt = null)

    private val key = "plan-1|2027-01-12|slot-1"
    private val otherKey = "plan-2|2027-01-12|slot-2"

    @Test
    fun `преди часа не чака нищо и следващото е часът`() {
        val decision = decide(at(8, 59), map(ring()))
        assertTrue(decision.waiting.isEmpty())
        assertTrue(decision.attempts.isEmpty())
        assertNull(decision.shownKey)
        assertEquals(at(9), decision.nextWakeAt)
    }

    @Test
    fun `опитът трае до секундата преди втората минута`() {
        val map = map(ring())
        assertEquals(listOf(RingAttempt(key, 1, at(9, 2))), decide(at(9), map).attempts)
        assertEquals(1, decide(at(9, 2) - 1, map).attempts.size)
        val quiet = decide(at(9, 2), map)
        assertTrue(quiet.attempts.isEmpty())
        assertEquals(at(9, 10), quiet.waiting.single().nextAttemptAt)
        assertEquals(at(9, 10), quiet.nextWakeAt)
    }

    @Test
    fun `опитът не минава границата`() {
        val decision = decide(at(9, 0, 30), map(ring(nextIntakeAt = at(9, 1))))
        assertEquals(at(9, 1), decision.attempts.single().endsAt)
        assertNull(decision.waiting.single().nextAttemptAt)
        assertEquals(at(9, 1), decision.nextWakeAt)
    }

    @Test
    fun `границата е времето за звънене на своето лекарство`() {
        val map = map(ring()).copy(durationMinutes = mapOf("medicine-1" to 15))
        assertEquals(at(9, 15), decide(at(9), map).waiting.single().limitAt)
        assertEquals(key, decide(at(9, 15), map).expired.single().intakeKey)
    }

    @Test
    fun `изтеклите се дават наведнъж а записаният вече не`() {
        val map = map(ring(), ring(otherKey, at(9, 5)))
        val both = decide(at(12), map)
        assertEquals(listOf(key, otherKey), both.expired.map { it.intakeKey })
        assertEquals(PressedIntake(key, "version-1", at(9)), both.expired.first())
        assertNull(both.nextWakeAt)

        val one = decide(at(12), map, press(1, PressAction.NO_ANSWER, at(12)))
        assertEquals(listOf(otherKey), one.expired.map { it.intakeKey })
    }

    @Test
    fun `„Спри звука“ мести опитите и продължава броенето им`() {
        val silence = press(1, PressAction.SILENCE, at(9, 1))
        val quiet = decide(at(9, 1), map(ring()), silence)
        assertTrue(quiet.attempts.isEmpty())
        assertEquals(at(9, 6), quiet.nextWakeAt)
        assertEquals(RingAttempt(key, 2, at(9, 8)), decide(at(9, 6), map(ring()), silence).attempts.single())
        assertEquals(RingAttempt(key, 3, at(9, 18)), decide(at(9, 16), map(ring()), silence).attempts.single())
    }

    @Test
    fun `„Спри звука“ малко преди границата оставя само границата`() {
        val decision = decide(at(9, 57), map(ring()), press(1, PressAction.SILENCE, at(9, 57)))
        assertNull(decision.waiting.single().nextAttemptAt)
        assertEquals(at(10), decision.nextWakeAt)
    }

    @Test
    fun `тишина от избързал часовник не важи`() {
        val silence = press(1, PressAction.SILENCE, at(9, 31))
        // Натиснато в 9:31, а сега е пак 9:00: тишината свършва след повече от 6 минути.
        assertEquals(1, decide(at(9), map(ring()), silence).attempts.single().attempt)
        // Същото, когато тишината вече е в картата.
        assertEquals(1, decide(at(9), map(ring(attemptsFrom = at(9, 36)))).attempts.size)
        // До 6 минути напред тя е истинска.
        assertTrue(decide(at(9, 30), map(ring()), silence).attempts.isEmpty())
    }

    @Test
    fun `„няма отговор“ не важи докато границата е напред с повече от минута`() {
        val missed = press(1, PressAction.NO_ANSWER, at(10))
        assertEquals(1, decide(at(9, 58, 59), map(ring()), missed).waiting.size)
        assertTrue(decide(at(9, 59), map(ring()), missed).waiting.isEmpty())
        assertTrue(decide(at(10), map(ring()), missed).expired.isEmpty())
    }

    @Test
    fun `„няма отговор“ от бъдещето не спира новото`() {
        val tomorrow = press(1, PressAction.NO_ANSWER, at(9) + DAY)
        assertEquals(key, decide(at(10), map(ring()), tomorrow).expired.single().intakeKey)
    }

    @Test
    fun `„Взех“ важи и при върнат часовник и след „няма отговор“`() {
        val presses = arrayOf(press(1, PressAction.NO_ANSWER, at(10)), press(2, PressAction.TAKEN, at(10)))
        for (now in listOf(at(8), at(9), at(9, 30), at(10), at(12))) {
            val decision = decide(now, map(ring()), *presses)
            assertTrue(decision.waiting.isEmpty() && decision.expired.isEmpty())
            assertNull(decision.nextWakeAt)
        }
    }

    @Test
    fun `„Не е взето“ връща приема и когато картата вече го няма`() {
        val undo =
            press(5, PressAction.UNDO, at(9, 10)).copy(
                source = PressSource.APP,
                undoesPressNumber = 4,
                restoredRings = listOf(ring(attemptsFrom = at(9, 15))),
            )
        val back = decide(at(9, 10), map().copy(lastPressNumber = 4), undo)
        assertEquals(at(9, 15), back.waiting.single().nextAttemptAt)
        assertEquals(key, decide(at(10, 30), map().copy(lastPressNumber = 4), undo).expired.single().intakeKey)
        // Без редовете приемът чака новата карта.
        assertTrue(decide(at(9, 15), map(), undo.copy(restoredRings = null)).waiting.isEmpty())
    }

    @Test
    fun `„Не е взето“ за друго натискане не връща нищо`() {
        val taken = press(4, PressAction.TAKEN, at(9, 4))
        val undo =
            press(5, PressAction.UNDO, at(9, 10)).copy(undoesPressNumber = 3, restoredRings = listOf(ring()))
        assertTrue(decide(at(9, 10), map(ring()), taken, undo).waiting.isEmpty())
        assertEquals(1, decide(at(9, 10), map(ring()), taken, undo.copy(undoesPressNumber = 4)).waiting.size)
    }

    @Test
    fun `белегът пуска един опит с номера на последния по ред`() {
        val marked = noWake.copy(ringNowSince = at(9, 34))
        val first = rule.decide(map(ring()), emptyList(), marked, at(9, 34, 1))
        assertEquals(RingAttempt(key, 4, at(9, 36, 1)), first.attempts.single())
        assertEquals(at(9, 34, 1), first.wake.ringNowStartedAt)
        assertEquals(at(9, 40), first.nextWakeAt)

        assertEquals(first.attempts, rule.decide(map(ring()), emptyList(), first.wake, at(9, 35)).attempts)
        assertTrue(rule.decide(map(ring()), emptyList(), first.wake, at(9, 36, 1)).attempts.isEmpty())
    }

    @Test
    fun `белегът не важи в тишина и за прием който още не е чакал`() {
        val marked = noWake.copy(ringNowSince = at(9, 2))
        val silenced = rule.decide(map(ring()), listOf(press(1, PressAction.SILENCE, at(9, 1))), marked, at(9, 2))
        assertTrue(silenced.attempts.isEmpty())
        assertNull(silenced.wake.ringNowStartedAt)

        val later = rule.decide(map(ring(at = at(9, 5))), emptyList(), marked, at(9, 8))
        assertTrue(later.attempts.isEmpty())
        assertNull(later.wake.ringNowStartedAt)
    }

    @Test
    fun `вижда се последният настъпил а при равен час първият в картата`() {
        val map = map(ring(), ring(otherKey, at(9, 5)), ring("plan-3|2027-01-12|slot-3", at(9, 5)))
        val decision = decide(at(9, 6), map)
        assertEquals(listOf(key, otherKey, "plan-3|2027-01-12|slot-3"), decision.waiting.map { it.intakeKey })
        assertEquals(otherKey, decision.shownKey)
        assertEquals(key, decide(at(9, 4), map).shownKey)
    }

    @Test
    fun `натискане от друга база се прескача`() {
        val other = press(1, PressAction.TAKEN, at(9, 1)).copy(dataSetId = "data-set-2")
        assertEquals(1, decide(at(9, 1), map(ring()), other).waiting.size)
    }

    @Test
    fun `„Не е взето“ без редове връща чакането на прием от картата`() {
        val taken = press(1, PressAction.TAKEN, at(9, 4))
        val undo = press(2, PressAction.UNDO, at(9, 10)).copy(undoesPressNumber = 1)
        assertEquals(at(9, 15), decide(at(9, 10), map(ring()), taken, undo).waiting.single().nextAttemptAt)

        // Празен списък: преди „Взех“ е било „няма отговор“.
        val missed = press(1, PressAction.NO_ANSWER, at(10))
        val late = press(2, PressAction.TAKEN, at(10, 5))
        val back = press(3, PressAction.UNDO, at(10, 6)).copy(undoesPressNumber = 2, restoredRings = emptyList())
        assertTrue(decide(at(10, 7), map(ring()), missed, late, back).expired.isEmpty())
    }

    @Test
    fun `карта със стар номер или от друга база не се приема`() {
        val gate = RingerParts.mapGate()
        val accepted = map().copy(mapVersion = 5, lastPressNumber = 2)
        assertEquals(ApplyMapCode.ACCEPTED, gate.check(null, 0, map()))
        assertEquals(ApplyMapCode.OLDER_VERSION, gate.check(accepted, 2, accepted))
        val other = map().copy(dataSetId = "data-set-2")
        assertEquals(ApplyMapCode.OTHER_DATA_SET, gate.check(accepted, 2, other))
        assertEquals(ApplyMapCode.ACCEPTED, gate.check(accepted, 2, other.copy(replacesDataSetId = "data-set-1")))
    }

    private fun decide(
        now: Long,
        map: RingMap,
        vararg presses: RingPress,
    ) = rule.decide(map, presses.toList(), noWake, now)
}

internal const val DAY = 24 * 60 * 60 * 1000L

/** Моментът на час от 12.01.2027 в София. */
internal fun at(
    hour: Int,
    minute: Int = 0,
    second: Int = 0,
): Long = 1799737200000 + ((hour - 9) * 3600L + minute * 60 + second) * 1000

internal fun map(vararg rings: Ring) =
    RingMap(
        dataSetId = "data-set-1",
        replacesDataSetId = null,
        mapVersion = 1,
        lastPressNumber = 0,
        createdAt = at(8),
        coversUntil = at(8) + 30 * DAY,
        durationMinutes = mapOf("medicine-1" to 60),
        timing = RingTiming(attemptSeconds = 120, retrySeconds = 600, afterSilenceSeconds = 300),
        rings = rings.toList(),
    )

internal fun ring(
    intakeKey: String = "plan-1|2027-01-12|slot-1",
    at: Long = at(9),
    attemptsFrom: Long = at,
    nextIntakeAt: Long? = at + DAY,
) = Ring(
    intakeKey = intakeKey,
    slotId = intakeKey.substringAfterLast('|'),
    planVersionId = "version-1",
    personId = "person-1",
    medicineId = "medicine-1",
    plannedAt = at,
    at = at,
    windowStart = at,
    attemptsFrom = attemptsFrom,
    countFrom = at,
    nextIntakeAt = nextIntakeAt,
)

/** Натискане за приема в 9:00. */
internal fun press(
    number: Int,
    action: PressAction,
    pressedAt: Long,
) = RingPress(
    dataSetId = "data-set-1",
    pressNumber = number,
    source = if (action == PressAction.NO_ANSWER) PressSource.SYSTEM else PressSource.REMINDER,
    action = action,
    intakes = listOf(PressedIntake("plan-1|2027-01-12|slot-1", "version-1", at(9))),
    mapVersion = 1,
    pressedAt = pressedAt,
    takenAt = if (action == PressAction.TAKEN) pressedAt else null,
    undoesPressNumber = null,
    restoredRings = null,
    bootCount = 7,
    elapsedMs = 1,
)
