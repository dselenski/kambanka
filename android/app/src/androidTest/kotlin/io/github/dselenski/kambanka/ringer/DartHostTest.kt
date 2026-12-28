package io.github.dselenski.kambanka.ringer

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import java.io.File
import java.time.Instant
import java.time.LocalTime
import java.time.ZoneId
import java.time.ZonedDateTime
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/** Събуждането на Dart: с измислен и с истинския. */
internal class DartHostTest {
    @get:Rule
    val phone = RingerOnPhone()

    @Test
    fun `причина дошла докато Dart работи идва в следващо събуждане`() {
        phone.dart.result = null
        start(WakeReason.RING)
        phone.waitFor("първо събуждане") { phone.dart.wakes.size == 1 }
        start(WakeReason.PRESS)
        assertEquals(1, phone.dart.wakes.size)

        phone.dart.result = "done"
        phone.dart.answer()
        phone.waitFor("второ събуждане") { phone.dart.wakes.size == 2 }
        assertEquals(listOf("ring", "press"), phone.dart.reasons)
        phone.waitFor("край") { !phone.runtime.core.hasReasons() }
    }

    @Test
    fun `провалът остава в следите а причината чака`() {
        phone.dart.result = "failed"
        start(WakeReason.APP_UPDATED)
        phone.waitFor("следа") { phone.traces().any { it.code == "wakeFailed" } }
        assertTrue(phone.runtime.core.hasReasons())
        phone.dart.result = "done"
        start(WakeReason.APP_UPDATED)
        phone.waitFor("край") { !phone.runtime.core.hasReasons() }
        assertEquals(listOf("appUpdated", "appUpdated"), phone.dart.reasons)
    }

    @Test
    fun `истинският Dart прави карта и вижда новата зона`() {
        // Dart пише за базата на приетата карта, затова първо трябва да има карта.
        phone.applyMap()
        val zone = ZoneId.systemDefault()
        val file = File(phone.context.filesDir, "first-ring.json")
        file.writeText(firstRing(zone))
        RingerParts.dartHostForTests = null
        try {
            wakeRealDart(WakeReason.APP_UPDATED)
            assertEquals(nextNine(zone), phone.nextAlarm())
            // Същият процес на Dart остава жив, докато зоната се сменя.
            phone.onMain { phone.runtime.dart.attachScreen() }
            for (name in listOf("Asia/Tokyo", "Europe/London")) {
                phone.shell("cmd alarm set-timezone $name")
                phone.waitFor("зоната") { ZoneId.systemDefault().id == name }
                phone.waitFor("карта за 9:00 в $name", withinMs = 60_000) { phone.nextAlarm() == nextNine(ZoneId.of(name)) }
            }
        } finally {
            phone.onMain { phone.runtime.dart.detachScreen() }
            phone.shell("cmd alarm set-timezone ${zone.id}")
            RingerParts.dartHostForTests = phone.dart
            phone.waitFor("Dart е спрял", withinMs = 60_000) { phone.onMain { !phone.runtime.dart.isBusy } }
            file.delete()
        }
    }

    private fun wakeRealDart(reason: WakeReason) {
        phone.runtime.core.addReason(reason)
        val latch = CountDownLatch(1)
        phone.onMain { phone.runtime.dart.start(latch::countDown) }
        assertTrue("Dart не приключи", latch.await(60, TimeUnit.SECONDS))
        phone.settle()
        assertFalse("Dart не каза, че е готов", phone.runtime.core.hasReasons())
        assertTrue(phone.traces().none { it.code == "wakeFailed" || it.code == "wakeTimeout" })
    }

    private fun start(reason: WakeReason) {
        phone.runtime.core.addReason(reason)
        phone.onMain { phone.runtime.dart.start() }
        phone.settle()
    }

    /** Едно име с час 9:00 и нищо записано; зоната е сегашната. */
    private fun firstRing(zone: ZoneId): String {
        val state = phone.call("ringerState")
        val today = Instant.now().atZone(zone).toLocalDate()
        val version =
            JSONObject()
                .put("planVersionId", "version-1")
                .put("localTime", "09:00")
                .put("zone", zone.id)
                .put("fromDate", today.plusDays(1).toString())
                .put("createdAt", phone.now())
        val name =
            JSONObject()
                .put("medicineId", "medicine-1")
                .put("planId", "plan-1")
                .put("slotId", "slot-1")
                .put("name", "Примерол")
                .put("isTest", false)
                .put("createdAt", phone.now())
                .put("versions", org.json.JSONArray(listOf(version)))
        return JSONObject()
            .put("formatVersion", 1)
            .put("dataSetId", state.getString("acceptedDataSetId"))
            .put("lastMapVersion", state.getInt("acceptedMapVersion"))
            .put("checkedUntil", phone.now())
            .put("lastPressNumber", state.getInt("lastPressNumber"))
            .put("personId", "person-1")
            .put("names", org.json.JSONArray(listOf(name)))
            .put("waits", org.json.JSONArray())
            .put("entries", org.json.JSONArray())
            .toString()
    }

    /** Първото 9:00 от утрешния ден нататък по часа в [zone]. */
    private fun nextNine(zone: ZoneId): Long {
        val tomorrow = Instant.now().atZone(START_ZONE).toLocalDate().plusDays(1)
        return ZonedDateTime.of(tomorrow, LocalTime.of(9, 0), zone).toInstant().toEpochMilli()
    }

    private companion object {
        val START_ZONE: ZoneId = ZoneId.systemDefault()
    }
}
