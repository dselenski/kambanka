package io.github.dselenski.kambanka.ringer

import android.os.Build
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/** Насрочването в самия Android. */
internal class SchedulingTest {
    @get:Rule
    val phone = RingerOnPhone()

    @Test
    fun `насроченото е едно и новото замества старото`() {
        val alarms = RingAlarms(phone.context)
        val at = phone.now() + 30 * MINUTE_MS
        alarms.schedule(at + MINUTE_MS, isBackup = true)
        alarms.schedule(at)
        assertEquals(at, phone.nextAlarm())
        // На Android 12 до точното има и пазач.
        val expected = if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) 2 else 1
        assertEquals(expected, scheduled())
        alarms.schedule(null)
        assertNull(phone.nextAlarm())
        assertEquals(0, scheduled())
    }

    @Test
    fun `новата карта насрочва първия си прием`() {
        val at = phone.now() + 40 * MINUTE_MS
        phone.applyMap(RingerOnPhone.ring(at), RingerOnPhone.ring(at + MINUTE_MS, number = 2))
        assertEquals(at, phone.nextAlarm())
        phone.applyMap()
        assertNull(phone.nextAlarm())
    }

    @Test
    fun `преместен часовник пуска чакащия прием веднага и буди Dart`() {
        val at = phone.now() - 4 * MINUTE_MS
        phone.applyMap(RingerOnPhone.ring(at))
        system(SystemEvent.CLOCK)
        phone.waitFor("звук по белега") { phone.sounds() }
        phone.waitFor("Dart") { "clockChanged" in phone.dart.reasons && "ring" in phone.dart.reasons }
        assertEquals(1, phone.traces().single { it.code == "rang" }.attempt)
        assertEquals(at + 10 * MINUTE_MS, phone.nextAlarm())
    }

    @Test
    fun `смяна на зоната буди Dart без звук`() {
        val at = phone.now() + 40 * MINUTE_MS
        phone.applyMap(RingerOnPhone.ring(at))
        system(SystemEvent.ZONE)
        phone.waitFor("Dart") { phone.dart.reasons == listOf("zoneChanged") }
        phone.waitFor("истинското следващо") { phone.nextAlarm() == at }
        assertTrue(phone.traces().isEmpty())
    }

    @Test
    fun `граница при изключен телефон се записва веднага`() {
        phone.applyMap(RingerOnPhone.ring(phone.now() - 61 * MINUTE_MS))
        // Самата карта вече е записала границата; след пускане втори запис няма.
        system(SystemEvent.STARTED)
        assertEquals(PressAction.NO_ANSWER, phone.presses().single().action)
        assertTrue(!phone.sounds())
    }

    @Test
    fun `рестартът насрочва резервно преди всичко друго`() {
        val at = phone.now() + 40 * MINUTE_MS
        phone.applyMap(RingerOnPhone.ring(at))
        // След рестарт Android няма насрочено, а процесът спира преди решението.
        RingAlarms(phone.context).schedule(null)
        val stopped = CountDownLatch(1)
        val done = CountDownLatch(1)
        phone.runtime.onMain { stopped.await(20, TimeUnit.SECONDS) }
        try {
            phone.runtime.onSystem(SystemEvent.STARTED, done::countDown)
            phone.waitFor("резервно", withinMs = 5_000) { phone.nextAlarm()?.let { it - phone.now() in 1..10 * MINUTE_MS } == true }
        } finally {
            stopped.countDown()
        }
        assertTrue(done.await(20, TimeUnit.SECONDS))
        phone.waitFor("истинското следващо") { phone.nextAlarm() == at }
    }

    private fun system(event: SystemEvent) {
        val latch = CountDownLatch(1)
        phone.runtime.onSystem(event, latch::countDown)
        assertTrue(latch.await(20, TimeUnit.SECONDS))
    }

    /** Колко събуждания на приложението чакат в Android. */
    private fun scheduled(): Int =
        phone
            .shell("dumpsys alarm")
            .lines()
            .count { line -> line.contains(Regex("RTC_WAKEUP #\\d+: Alarm\\{.* ${phone.context.packageName}\\}")) }
}
