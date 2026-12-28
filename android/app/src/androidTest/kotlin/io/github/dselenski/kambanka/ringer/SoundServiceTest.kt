package io.github.dselenski.kambanka.ringer

import android.media.AudioManager
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

/** Услугата за звука: какво се чува, какво остава и кога спира. */
internal class SoundServiceTest {
    @get:Rule
    val phone = RingerOnPhone()

    @Test
    fun `звъни в часа си и „Взех“ спира звука само без друг прием в опит`() {
        val at = phone.now() + 2_000
        phone.applyMap(RingerOnPhone.ring(at), RingerOnPhone.ring(at + 3_000, number = 2))
        phone.waitFor("звук") { phone.sounds() }
        phone.waitFor("и двата приема") { phone.traces().count { it.code == "rang" } == 2 }
        val trace = phone.traces().first()
        assertEquals(at, trace.plannedAt)
        assertTrue("Закъсня: ${trace.actualAt!! - at}", trace.actualAt - at in 0..10_000)

        phone.tap("Взех")
        phone.see("Примерол")
        assertTrue(phone.sounds())
        phone.tap("Взех")
        phone.waitFor("тишина") { !phone.sounds() }
        phone.waitFor("край на услугата") { phone.onMain { phone.runtime.service == null } }
        assertEquals(listOf(2, 1), phone.presses().map { it.intakes.single().planVersionId.last().digitToInt() })
    }

    @Test
    fun `в разговор само вибрира а звукът идва след него`() {
        val audio = phone.context.getSystemService(AudioManager::class.java)
        phone.automation.adoptShellPermissionIdentity()
        try {
            audio.mode = AudioManager.MODE_IN_COMMUNICATION
            phone.waitFor("разговор") { isInCall(phone.context) }
            phone.applyMap(RingerOnPhone.ring(phone.now() + 1_000))
            phone.waitFor("вибрация") { phone.traces().any { it.code == "vibrateOnly" } }
            assertTrue(!phone.sounds())
            audio.mode = AudioManager.MODE_NORMAL
            phone.waitFor("звук след разговора") { phone.sounds() }
            phone.waitFor("следа") { phone.traces().last().code == "rang" }

            // Нов разговор спира звука, но не и напомнянето.
            audio.mode = AudioManager.MODE_IN_COMMUNICATION
            phone.waitFor("тишина в разговора") { !phone.sounds() }
            assertTrue(phone.onMain { phone.runtime.isRinging })
        } finally {
            audio.mode = AudioManager.MODE_NORMAL
            phone.automation.dropShellPermissionIdentity()
        }
    }

    @Test
    fun `резервното събуждане звъни и се вижда в следата`() {
        phone.applyMap(RingerOnPhone.ring(phone.now() - 1_000))
        phone.onMain { RingAlarms(phone.context).schedule(phone.now() + 500, isBackup = true) }
        phone.waitFor("звук") { phone.sounds() }
        phone.waitFor("следа") { phone.traces().any { it.code == "backupUsed" && it.actualAt != null } }
    }

    @Test
    fun `без услуга звъни известието а Dart идва със задача`() {
        phone.applyMap(RingerOnPhone.ring(phone.now() - 1_000))
        // Отнемането на точния час спира процеса, затова пътят се пуска направо.
        phone.onMain { phone.runtime.ringWithoutService(isBackup = false) {} }
        phone.waitFor("известие") { phone.notification(RingNotices.ALONE_ID) != null }
        phone.waitFor("звук") { phone.sounds() }
        phone.waitFor("следа") { phone.traces().any { it.code == "notificationOnly" && it.actualAt != null } }
        phone.waitFor("Dart", withinMs = 60_000) { phone.dart.reasons == listOf("ring") }
        assertNull(phone.onMain { phone.runtime.service })

        phone.onMain { phone.runtime.press(PressAction.TAKEN, PressTarget.of(phone.runtime.snapshot!!.shown!!)) }
        phone.waitFor("тишина") { !phone.sounds() && phone.notification(RingNotices.ALONE_ID) == null }
        assertEquals(PressAction.TAKEN, phone.presses().single().action)
    }

    @Test
    fun `повредена карта звъни с общ екран`() {
        phone.applyMap(RingerOnPhone.ring(phone.now() + 60 * MINUTE_MS))
        val next = Snapshot(phone.now(), StoredMap.Unreadable, emptyList(), false, emptyList(), null, null, 2_000, 5 * MINUTE_MS)
        // Файлът на истинския Ringer не се поврежда: решението се подава на услугата,
        // която стои, докато Dart мълчи.
        phone.dart.result = null
        phone.runtime.core.addReason(WakeReason.MAP_MISSING)
        phone.onMain { RingAlarms(phone.context).schedule(phone.now() + 500) }
        phone.waitFor("Dart") { phone.dart.wakes.isNotEmpty() }
        phone.onMain { phone.runtime.service!!.apply(next, emptySet(), isWake = true, isBackup = false) }
        phone.waitFor("звук") { phone.sounds() }
        phone.waitFor("следа") { phone.traces().any { it.code == "rang" } }
        assertNull(phone.traces().first { it.code == "rang" }.intakeKey)
        phone.waitFor("край след опита") { !phone.sounds() }
    }
}
