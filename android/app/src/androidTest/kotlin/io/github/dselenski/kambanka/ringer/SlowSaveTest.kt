package io.github.dselenski.kambanka.ringer

import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * Записът на „Взех“ се бави над 2 секунди (NFR5.1, BR5.2). Опашката на Ringer
 * към диска е една, затова заетата опашка бави записа като бавен диск.
 */
internal class SlowSaveTest {
    @get:Rule
    val phone = RingerOnPhone()

    private val disk = CountDownLatch(1)

    @After
    fun releaseDisk() = disk.countDown()

    @Test
    fun `бавният запис спира звука а приемът чака и после се записва`() {
        val at = ringWithSlowDisk()
        val before = phone.now()
        phone.tap("Взех")
        phone.see("Не се записа.")
        val shownAt = phone.now()
        phone.waitFor("тишина") { !phone.sounds() }
        phone.waitFor("7а казва провала") { waitingText() == "Не се записа." }
        assertTrue("Има запис преди диска", phone.presses().isEmpty())
        assertEquals("Следващият опит остава", at + 10 * MINUTE_MS, phone.nextAlarm())

        // Закъснелият запис важи с момента на докосването, а не на записа.
        disk.countDown()
        phone.waitFor("запис") { phone.presses().isNotEmpty() }
        val press = phone.presses().single()
        assertEquals(PressAction.TAKEN, press.action)
        assertTrue("Записан е друг момент", press.pressedAt in before..shownAt - 1_900)
        phone.waitFor("без съобщението") { phone.find("Не се записа.") == null && waitingText() == null }
        phone.waitFor("нищо насрочено") { phone.nextAlarm() == null }
        assertEquals("Закъснението е в следите веднъж", 1, phone.traces().count { it.code == "pressFailed" })
        assertTrue(!phone.sounds())
    }

    @Test
    fun `„Опитай пак“ докато първият запис още се бави не прави втори ред`() {
        ringWithSlowDisk()
        phone.tap("Взех")
        phone.see("Не се записа.")
        phone.tap("Опитай пак")
        disk.countDown()
        phone.waitFor("запис") { phone.presses().isNotEmpty() }
        phone.settle()
        assertEquals(PressAction.TAKEN, phone.presses().single().action)
        phone.waitFor("без съобщението") { phone.find("Не се записа.") == null }
    }

    @Test
    fun `закъснял запис при затворен прозорец не оставя потвърждение за следващото напомняне`() {
        ringWithSlowDisk()
        phone.tap("Взех")
        phone.see("Не се записа.")
        phone.shell("input keyevent KEYCODE_BACK")
        phone.waitFor("затворен прозорец") { phone.find("Не се записа.") == null }
        disk.countDown()
        phone.waitFor("запис") { phone.presses().isNotEmpty() }
        phone.settle()
        phone.waitFor("без старо потвърждение") { phone.onMain { phone.runtime.takenMedicine } == null }
    }

    /** Прием, който звъни, а дискът чака [disk]. Връща часа му. */
    private fun ringWithSlowDisk(): Long {
        val at = phone.now() + 1_000
        phone.applyMap(RingerOnPhone.ring(at))
        phone.waitFor("звук") { phone.sounds() }
        phone.see("Примерол")
        phone.settle()
        phone.runtime.onWork { disk.await(60, TimeUnit.SECONDS) }
        return at
    }

    private fun waitingText(): String? =
        phone
            .notification(RingNotices.WAITING_ID)
            ?.notification
            ?.extras
            ?.getCharSequence(android.app.Notification.EXTRA_TEXT)
            ?.toString()
}
