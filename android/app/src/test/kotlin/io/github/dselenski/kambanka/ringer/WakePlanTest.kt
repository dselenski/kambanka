package io.github.dselenski.kambanka.ringer

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Кога Ringer се събужда и какво показва: сметките без Android. */
class WakePlanTest {
    private val now = at(9, 2)
    private val shown = ShownIntake(PressedIntake("key", "version-1", at(9)), "data-set-1", 1, at(10), at(9, 10), "Примерол", null)
    private val problem = PressProblem(PressAction.TAKEN, PressTarget.of(shown), isNoSpace = true)

    @Test
    fun `резервното е след 10 минути и се заменя с истинското`() {
        assertEquals(at(9, 12), WakePlan.backup(now))
        assertEquals(at(9, 10), WakePlan.next(snapshot(nextWakeAt = at(9, 10))))
    }

    @Test
    fun `чакащ прием и работа за Dart насрочват „сега“`() {
        assertEquals(now + 1000, WakePlan.next(snapshot(nextWakeAt = at(9, 10)), isNeededSoon = true))
        assertEquals(now + 1000, WakePlan.next(snapshot(nextWakeAt = null), isNeededSoon = true))
    }

    @Test
    fun `без имена няма събуждане а без четима карта звъни пак`() {
        assertNull(WakePlan.next(snapshot(map = StoredMap.None), isNeededSoon = true))
        assertNull(WakePlan.next(snapshot(nextWakeAt = null)))
        assertEquals(at(9, 12), WakePlan.next(snapshot(map = StoredMap.Unreadable)))
    }

    @Test
    fun `пазачът е 2 минути след точното и само където може да се отнеме`() {
        assertEquals(at(9, 12), WakePlan.guard(at(9, 10), canBeRevoked = true))
        assertNull(WakePlan.guard(at(9, 10), canBeRevoked = false))
    }

    @Test
    fun `само пускане и обновяване и часовник слагат белега`() {
        val marking = SystemEvent.entries.filter { it.ringsNow }
        assertEquals(listOf(SystemEvent.STARTED, SystemEvent.UPDATED, SystemEvent.CLOCK), marking)
        // Преди отключване и при дадено разрешение за Dart няма работа.
        assertEquals(listOf(SystemEvent.STARTED, SystemEvent.EXACT_ALARM), SystemEvent.entries.filter { it.reason == null })
    }

    @Test
    fun `прозорецът показва екрана за всяко състояние`() {
        val ready = snapshot(shown = shown)
        assertEquals(RingScreen.Ringing(shown, ringsAfterSilence = true), screen(ready, isRinging = true))
        assertEquals(RingScreen.Silent(shown), screen(ready))
        assertNull(screen(snapshot()))

        // Точно 5 минути до границата вече не стигат за нов опит (BR6.5).
        val late = ready.copy(now = at(9, 55))
        assertEquals(RingScreen.Ringing(shown, ringsAfterSilence = false), screen(late, isRinging = true))
    }

    @Test
    fun `общият екран е без име а грешката е преди всичко`() {
        val locked = snapshot(shown = shown.copy(medicine = null))
        assertEquals(RingScreen.General(isRinging = false), screen(locked))
        val unreadable = snapshot(map = StoredMap.Unreadable)
        assertEquals(RingScreen.General(isRinging = true), screen(unreadable, isRinging = true))
        assertNull(screen(unreadable))

        assertEquals(RingScreen.Taken("Примерол"), RingScreen.of(snapshot(), false, null, "Примерол"))
        assertEquals(RingScreen.NotSaved(problem), RingScreen.of(snapshot(shown = shown), true, problem, null))
    }

    @Test
    fun `липсата на място се познава по кода на системата`() {
        assertTrue(java.io.IOException("write failed: ENOSPC (No space left on device)").isNoSpace())
        assertTrue(java.io.IOException("write", java.io.IOException("EDQUOT")).isNoSpace())
        assertTrue(!java.io.IOException("write failed: EIO (I/O error)").isNoSpace())
    }

    private fun screen(
        snapshot: Snapshot,
        isRinging: Boolean = false,
    ) = RingScreen.of(snapshot, isRinging, problem = null, takenMedicine = null)

    private fun snapshot(
        map: StoredMap = StoredMap.Ready(map()),
        nextWakeAt: Long? = null,
        shown: ShownIntake? = null,
    ) = Snapshot(
        now = now,
        map = map,
        waiting = emptyList(),
        hasMissed = false,
        attempts = emptyList(),
        shown = shown,
        nextWakeAt = nextWakeAt,
        attemptMs = 2 * MINUTE_MS,
        silenceMs = 5 * MINUTE_MS,
    )
}
