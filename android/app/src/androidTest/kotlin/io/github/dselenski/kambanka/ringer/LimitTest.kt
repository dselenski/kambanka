package io.github.dselenski.kambanka.ringer

import android.media.AudioManager
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

/**
 * До границата в истинско време. Тя е следващият прием на същото лекарство,
 * след 90 до 150 секунди, а опитите са по-къси и по-чести от истинските. Цял час
 * се пробва на телефона (docs/phone-tests.md).
 */
internal class LimitTest {
    @get:Rule
    val phone = RingerOnPhone()

    @Test
    fun `без отговор звъни на всеки опит и на границата има едно „няма отговор“`() {
        val at = phone.now() + 1_000
        val limit = at + 150_000
        phone.applyMap(RingerOnPhone.ring(at, nextIntakeAt = limit), attemptSeconds = 20, retrySeconds = 60)
        phone.waitFor("трите опита", withinMs = 140_000) { phone.traces().count { it.code == "rang" } == 3 }
        val rings = phone.traces().filter { it.code == "rang" }
        assertEquals(listOf(1, 2, 3), rings.map { it.attempt })
        rings.forEachIndexed { index, trace ->
            val late = trace.actualAt!! - (at + index * MINUTE_MS)
            assertTrue("Опит ${index + 1} закъсня: $late", late in 0..10_000)
        }
        expectOneNoAnswer(limit)
    }

    @Test
    fun `разговор през границата не оставя звук след нея`() {
        val audio = phone.context.getSystemService(AudioManager::class.java)
        phone.automation.adoptShellPermissionIdentity()
        try {
            audio.mode = AudioManager.MODE_IN_COMMUNICATION
            phone.waitFor("разговор") { isInCall(phone.context) }
            val at = phone.now() + 1_000
            val limit = at + 90_000
            phone.applyMap(RingerOnPhone.ring(at, nextIntakeAt = limit), attemptSeconds = 20)
            phone.waitFor("вибрация") { phone.traces().any { it.code == "vibrateOnly" } }
            expectOneNoAnswer(limit)
            audio.mode = AudioManager.MODE_NORMAL
            Thread.sleep(3_000)
            assertTrue("Звъни след границата", !phone.sounds())
            assertTrue(phone.traces().none { it.code == "rang" })
        } finally {
            audio.mode = AudioManager.MODE_NORMAL
            phone.automation.dropShellPermissionIdentity()
        }
    }

    private fun expectOneNoAnswer(limit: Long) {
        phone.waitFor("„няма отговор“ на границата", withinMs = limit + 20_000 - phone.now()) { phone.presses().isNotEmpty() }
        val press = phone.presses().single()
        assertEquals(PressAction.NO_ANSWER, press.action)
        assertTrue("Записано преди границата", press.pressedAt >= limit)
        phone.waitFor("край на услугата") { phone.onMain { phone.runtime.service == null } }
        assertTrue("Звъни след границата", !phone.sounds())
    }
}
