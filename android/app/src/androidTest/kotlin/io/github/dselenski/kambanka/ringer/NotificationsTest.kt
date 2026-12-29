package io.github.dselenski.kambanka.ringer

import android.app.Notification
import android.app.NotificationManager
import android.media.AudioManager
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

/** Известията и бутоните им. */
internal class NotificationsTest {
    @get:Rule
    val phone = RingerOnPhone()

    @Test
    fun `докато звъни има „Взех“ и натискането му е отговор`() {
        phone.applyMap(RingerOnPhone.ring(phone.now() + 1_000))
        phone.waitFor("известие") { phone.notification(RingNotices.RINGING_ID) != null }
        val notification = phone.notification(RingNotices.RINGING_ID)!!.notification
        assertEquals("Примерол", notification.title)
        assertEquals("Време е за лекарство", notification.text)
        assertNotNull(notification.fullScreenIntent)
        assertNull(phone.notification(RingNotices.WAITING_ID))

        notification.actions.single().actionIntent.send()
        phone.waitFor("тишина") { !phone.sounds() }
        assertEquals(PressAction.TAKEN, phone.presses().single().action)
        phone.waitFor("без известия") { phone.notification(RingNotices.RINGING_ID) == null }
    }

    @Test
    fun `7а казва кога ще звънне и старият му бутон не отговаря за друг прием`() {
        val at = phone.now() - 3 * MINUTE_MS
        phone.applyMap(RingerOnPhone.ring(at))
        phone.waitFor("7а") { phone.notification(RingNotices.WAITING_ID) != null }
        val first = phone.notification(RingNotices.WAITING_ID)!!.notification
        assertEquals("Примерол чака", first.title)
        assertEquals("Ще звънне пак в ${clockText(at + 10 * MINUTE_MS)}.", first.text)

        phone.applyMap(RingerOnPhone.ring(at), RingerOnPhone.ring(at + MINUTE_MS, number = 2))
        phone.waitFor("7а за последния") { phone.notification(RingNotices.WAITING_ID)?.notification?.title == "Образцин чака" }
        first.actions.single().actionIntent.send()
        phone.waitFor("запис") { phone.presses().isNotEmpty() }
        assertEquals("version-1", phone.presses().single().intakes.single().planVersionId)
        assertEquals("Образцин чака", phone.notification(RingNotices.WAITING_ID)!!.notification.title)
    }

    @Test
    fun `без текстове името и „Взех“ ги няма`() {
        phone.applyMap(RingerOnPhone.ring(phone.now() - 3 * MINUTE_MS), medicines = emptyMap())
        phone.waitFor("7а") { phone.notification(RingNotices.WAITING_ID) != null }
        val notification = phone.notification(RingNotices.WAITING_ID)!!.notification
        assertEquals("Време е за лекарство", notification.title)
        assertEquals("Отключи", notification.actions.single().title.toString())
    }

    @Test
    fun `неуспешен запис спира звука и се вижда а повторението минава`() {
        phone.applyMap(RingerOnPhone.ring(phone.now() + 1_000))
        phone.waitFor("звук") { phone.sounds() }
        val file = java.io.File(phone.context.createDeviceProtectedStorageContext().filesDir, "ringer/${RingerStore.PRESSES}")
        val content = if (file.exists()) file.readText() else ""
        // Папка на мястото на файла: добавянето отказва.
        file.delete()
        assertTrue(file.mkdir())
        try {
            phone.tap("Взех")
            phone.see("Не се записа.")
            assertFalse(phone.sounds())
            phone.waitFor("7а казва провала") { phone.notification(RingNotices.WAITING_ID)?.notification?.text == "Не се записа." }
        } finally {
            file.delete()
            file.writeText(content)
        }
        phone.tap("Опитай пак")
        phone.waitFor("запис") { phone.presses().singleOrNull()?.action == PressAction.TAKEN }
        assertTrue(phone.traces().any { it.code == "pressFailed" })
    }

    @Test
    fun `неуспешен запис се вижда и в нов процес който не е чел картата`() {
        phone.applyMap(RingerOnPhone.ring(phone.now() - 3 * MINUTE_MS))
        phone.waitFor("7а") { phone.notification(RingNotices.WAITING_ID) != null }
        val taken = phone.notification(RingNotices.WAITING_ID)!!.notification.actions.single()
        phone.settle()
        val file = java.io.File(phone.context.createDeviceProtectedStorageContext().filesDir, "ringer/${RingerStore.PRESSES}")
        val content = if (file.exists()) file.readText() else ""
        file.delete()
        assertTrue(file.mkdir())
        try {
            phone.onMain {
                RingerRuntime::class.java.getDeclaredField("snapshot").apply { isAccessible = true }.set(phone.runtime, null)
            }
            taken.actionIntent.send()
            phone.waitFor("7а казва провала") { phone.notification(RingNotices.WAITING_ID)?.notification?.text == "Не се записа." }
        } finally {
            file.delete()
            file.writeText(content)
        }
        taken.actionIntent.send()
        phone.waitFor("запис") { phone.presses().singleOrNull()?.action == PressAction.TAKEN }
    }

    @Test
    fun `мелодията на известието е по име за да я има и след обновяване`() {
        val channel = phone.context.getSystemService(NotificationManager::class.java).getNotificationChannel("ringing_alone")
        assertEquals("android.resource://${phone.context.packageName}/raw/melody", channel.sound.toString())
        phone.context.contentResolver.openInputStream(channel.sound)!!.use { assertTrue(it.read() >= 0) }
    }

    @Test
    fun `без услуга и по време на разговор известието вибрира без звук`() {
        val audio = phone.context.getSystemService(AudioManager::class.java)
        phone.automation.adoptShellPermissionIdentity()
        try {
            audio.mode = AudioManager.MODE_IN_COMMUNICATION
            phone.waitFor("разговор") { isInCall(phone.context) }
            val before = phone.now()
            // Насроченото се маха, за да не дойде услугата и да вибрира вместо него.
            phone.applyMap(RingerOnPhone.ring(before + 30_000))
            phone.settle()
            RingAlarms(phone.context).schedule(null)
            phone.waitFor("часа", withinMs = 40_000) { phone.now() >= before + 30_000 }
            assertFalse(phone.vibrates())
            phone.onMain { phone.runtime.ringWithoutService(isBackup = false) {} }
            phone.waitFor("вибрация") { phone.vibrates() }
            assertNotNull(phone.notification(RingNotices.ALONE_ID))
            assertNull(phone.onMain { phone.runtime.service })
            assertFalse(phone.sounds())
        } finally {
            audio.mode = AudioManager.MODE_NORMAL
            phone.automation.dropShellPermissionIdentity()
        }
        phone.applyMap()
        phone.waitFor("край на вибрацията") { !phone.vibrates() }
    }

    @Test
    fun `8а показва текста от Dart и се маха`() {
        val texts = JSONObject().put("target", "missedIntakes").put("title", "Няма отговор за 1 прием").put("body", "Приемът беше в 9:00.")
        phone.call("showQuiet", texts)
        phone.waitFor("8а") { phone.notification(RingNotices.MISSED_ID) != null }
        val notification = phone.notification(RingNotices.MISSED_ID)!!.notification
        assertEquals("Приемът беше в 9:00.", notification.text)
        assertEquals("Виж кои", notification.actions.single().title.toString())
        phone.call("hideQuiet", texts)
        phone.waitFor("махане") { phone.notification(RingNotices.MISSED_ID) == null }
    }

    private val Notification.title get() = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString()
    private val Notification.text get() = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()
}
