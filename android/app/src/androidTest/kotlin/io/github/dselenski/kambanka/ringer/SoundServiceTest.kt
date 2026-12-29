package io.github.dselenski.kambanka.ringer

import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Handler
import android.os.Looper
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import java.util.concurrent.CopyOnWriteArrayList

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
    fun `телефонът се държи буден от точния час до услугата`() {
        phone.applyMap(RingerOnPhone.ring(phone.now() + 30 * MINUTE_MS))
        val isHeld =
            phone.onMain {
                var isHeld = false
                phone.runtime.onAlarm(isBackup = false, plannedAt = phone.now()) { isHeld = phone.runtime.isHeldForService }
                isHeld
            }
        assertTrue("Телефонът може да заспи преди услугата", isHeld)
        phone.waitFor("услугата го поема") { phone.onMain { !phone.runtime.isHeldForService } }
        phone.waitFor("край на услугата") { phone.onMain { phone.runtime.service == null } }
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
    fun `музиката спира докато звъни и после продължава`() {
        val audio = phone.context.getSystemService(AudioManager::class.java)
        val changes = CopyOnWriteArrayList<Int>()
        val music =
            AudioFocusRequest
                .Builder(AudioManager.AUDIOFOCUS_GAIN)
                .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).build())
                .setOnAudioFocusChangeListener(changes::add, Handler(Looper.getMainLooper()))
                .build()
        assertEquals(AudioManager.AUDIOFOCUS_REQUEST_GRANTED, audio.requestAudioFocus(music))
        try {
            phone.applyMap(RingerOnPhone.ring(phone.now() + 1_000))
            phone.waitFor("звук") { phone.sounds() }
            phone.waitFor("пауза за музиката") { changes.toList() == listOf(AudioManager.AUDIOFOCUS_LOSS_TRANSIENT) }

            phone.tap("Спри звука")
            phone.waitFor("музиката продължава") { changes.lastOrNull() == AudioManager.AUDIOFOCUS_GAIN }
            assertTrue(!phone.sounds())
        } finally {
            audio.abandonAudioFocusRequest(music)
        }
    }

    @Test
    fun `отнетото право на звук не спира напомнянето`() {
        val audio = phone.context.getSystemService(AudioManager::class.java)
        phone.applyMap(RingerOnPhone.ring(phone.now() + 1_000))
        phone.waitFor("звук") { phone.sounds() }
        val music =
            AudioFocusRequest
                .Builder(AudioManager.AUDIOFOCUS_GAIN)
                .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).build())
                .setOnAudioFocusChangeListener({}, Handler(Looper.getMainLooper()))
                .build()
        audio.requestAudioFocus(music)
        try {
            Thread.sleep(1_000)
            assertTrue(phone.sounds())
        } finally {
            audio.abandonAudioFocusRequest(music)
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
    fun `след отговор краят на опита без услуга не пипа следващото събуждане`() {
        phone.applyMap(RingerOnPhone.ring(phone.now() - 1_000), attemptSeconds = 12)
        phone.onMain { phone.runtime.ringWithoutService(isBackup = false) {} }
        phone.waitFor("известие") { phone.notification(RingNotices.ALONE_ID) != null }
        phone.waitFor("Dart", withinMs = 60_000) { phone.dart.wakes.isNotEmpty() }
        phone.onMain { phone.runtime.press(PressAction.TAKEN, PressTarget.of(phone.runtime.snapshot!!.shown!!)) }
        phone.waitFor("запис") { phone.presses().isNotEmpty() }
        phone.waitFor("край на Dart") { phone.onMain { !phone.runtime.dart.isBusy } }
        phone.settle()

        val later = phone.now() + 60 * MINUTE_MS
        phone.onMain { RingAlarms(phone.context).schedule(later, isBackup = true) }
        Thread.sleep(13_000)
        phone.settle()
        assertEquals(later, phone.nextAlarm())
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
