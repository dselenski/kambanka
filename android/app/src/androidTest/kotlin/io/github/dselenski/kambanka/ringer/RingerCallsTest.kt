package io.github.dselenski.kambanka.ringer

import androidx.test.platform.app.InstrumentationRegistry
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.IOException

/** Извикванията от Dart срещу примерите от contracts/, с истинския JSON. */
class RingerCallsTest {
    @get:Rule
    val folder = TemporaryFolder(InstrumentationRegistry.getInstrumentation().targetContext.cacheDir)

    private lateinit var disk: ShakyDisk
    private lateinit var core: RingerCore
    private lateinit var ringer: Ringer
    private val phone = FakePhone()

    @Before
    fun setUp() = start()

    private fun start() {
        disk = ShakyDisk(folder.newFolder())
        val log = RingerLog {}
        val time = StillTime(1799737200000)
        core = RingerCore(RingerStore(disk, { disk }, JsonCodec, log), JsonCodec, time, log)
        ringer = RingerCalls(core, phone, createVariant(disk, { disk }, time))
    }

    @Test
    fun `К1 всеки отговор на applyMap е като в примера`() {
        for (case in contract("k1-map/apply-map.json").objects("cases")) {
            start()
            val name = case.getString("name")
            accept(case.optJSONObject("accepted"), case.getInt("lastPressNumber"))
            val before = call("ringerState")
            disk.failure = failure(case)
            assertSame(name, case.getJSONObject("output"), call("applyMap", case.getJSONObject("input")))
            disk.failure = null
            if (case.getJSONObject("output").getString("result") != "accepted") assertSame(name, before, call("ringerState"))
        }
    }

    @Test
    fun `К1 ringerState е като в примера с карта и без карта`() {
        val example = contract("k1-map/ringer-state.json")
        assertSame("без карта", example.getJSONObject("безКарта"), call("ringerState"))
        start()
        val map = contract("k1-map/ring-map.json")
        accept(map.put("mapVersion", 5).put("lastPressNumber", 2), lastPressNumber = 3)
        assertSame("с карта", example.getJSONObject("сКарта"), call("ringerState"))
    }

    @Test
    fun `К1 непознато поле се прескача а повреден и по-нов документ се отказва`() {
        assertEquals("data-set-1", JsonCodec.map(text("k1-map/ring-map-unknown-field.json")).dataSetId)
        assertEquals("1 таблетка", JsonCodec.texts(text("k1-map/ring-texts-with-dose.json")).doses.first().text)
        for (name in listOf("corrupted", "newer")) {
            assertThrows(UnreadableDocument::class.java) { JsonCodec.map(text("k1-map/ring-map-$name.json")) }
        }
    }

    @Test
    fun `К1 задължителен текст със стойност null е липсващо поле`() {
        val map = contract("k1-map/ring-map.json").put("dataSetId", JSONObject.NULL)
        assertThrows(UnreadableDocument::class.java) { JsonCodec.map(map.toString()) }
        val target = JSONObject().put("intakeKey", JSONObject.NULL)
        assertThrows(BadCallException::class.java) { call("openReminder", target) }
    }

    @Test
    fun `К2 натисканията се четат и пишат без промяна`() {
        for (line in text("k2-presses/presses.jsonl").lines().filter { it.isNotEmpty() }) {
            assertSame("ред", JSONObject(line), JSONObject(JsonCodec.write(JsonCodec.press(line))))
        }
    }

    @Test
    fun `К2 всеки отговор на addPress е като в примера`() {
        val example = contract("k2-presses/add-press.json")
        for (case in example.objects("cases")) {
            start()
            accept(contract("k1-map/ring-map.json"), lastPressNumber = 0)
            // Две натискания преди това и записано „няма отговор“ за приема.
            for (line in listOf(noAnswer(1), noAnswer(2), noAnswer(3))) disk.append(RingerStore.PRESSES, line)
            disk.failure = failure(case)
            assertSame(case.getString("name"), case.getJSONObject("output"), call("addPress", case.getJSONObject("input")))
        }
    }

    @Test
    fun `К3 файлът RingerWake след отговора на Dart е като в примера`() {
        for (case in contract("k3-wake/ringer-wake.json").objects("cases")) {
            start()
            disk.write(RingerStore.WAKE, case.getJSONObject("before").toString())
            val done = case.getJSONObject("wakeDone")
            if (done.getString("result") == "done") core.finishWake(done.getLong("wakeId"))
            assertSame(case.getString("name"), case.getJSONObject("after"), JSONObject(disk.read(RingerStore.WAKE)!!))
        }
    }

    @Test
    fun `К5 следите се четат и пишат без промяна и се махат`() {
        val lines = text("k5-traces/traces.jsonl").lines().filter { it.isNotEmpty() }
        lines.forEach { disk.append(RingerStore.TRACES, it) }
        val traces = call("readTraces", JSONObject().put("after", 0)).objects("traces")
        lines.zip(traces).forEach { (line, trace) -> assertSame("следа", JSONObject(line), trace) }
        assertEquals(lines.size, traces.size)
        call("dropTraces", JSONObject().put("upTo", 2))
        assertEquals(lines.size - 2, call("readTraces", JSONObject().put("after", 0)).getJSONArray("traces").length())
    }

    @Test
    fun `К4 телефонът отговаря с познатите видове`() {
        assertEquals("Europe/Sofia", call("currentZone").getString("zone"))
        val permissions = call("phoneState").objects("permissions")
        assertEquals(listOf("notifications", "exactAlarm", "fullScreen", "autoStart"), permissions.map { it.getString("kind") })
        assertEquals("honor", permissions.last().getString("guide"))
        assertEquals("blocked", permissions[1].getString("state"))
        assertEquals("opened", call("openSetting", JSONObject().put("kind", "exactAlarm")).getString("result"))

        // Напомняне се отваря само за чакащ прием.
        val target = JSONObject().put("intakeKey", "plan-1|2027-01-12|slot-1")
        assertEquals("notWaiting", call("openReminder", target).getString("result"))
        start()
        accept(contract("k1-map/ring-map.json"), lastPressNumber = 0)
        assertEquals("opened", call("openReminder", target).getString("result"))

        call("confirmSetting", JSONObject().put("kind", "autoStart"))
        assertEquals(true, phone.isConfirmed)
    }

    @Test
    fun `непознато и сгрешено извикване се отказва без текст от него`() {
        for ((method, arguments) in listOf("непознато" to "{}", "applyMap" to "{}", "readTraces" to "Измислин", "showQuiet" to """{"target":"x"}""")) {
            val failure = assertThrows(BadCallException::class.java) { ringer.call(method, arguments) }
            assertFalse(failure.message.orEmpty().contains("Измислин"))
        }
    }

    private fun accept(
        map: JSONObject?,
        lastPressNumber: Int,
    ) {
        if (map != null) disk.write(RingerStore.MAP, map.toString())
        if (lastPressNumber > (map?.getInt("lastPressNumber") ?: 0)) disk.append(RingerStore.PRESSES, noAnswer(lastPressNumber))
    }

    private fun noAnswer(number: Int): String {
        val intake = PressedIntake("plan-1|2027-01-12|slot-1", "version-1", 1799737200000)
        val press = core.newPress("data-set-1", 1, PressSource.SYSTEM, PressAction.NO_ANSWER, listOf(intake), 1799740800000)
        return JsonCodec.write(press.copy(pressNumber = number))
    }

    private fun failure(case: JSONObject): IOException? =
        when (case.optString("disk")) {
            "noSpace" -> IOException("ENOSPC")
            "failed" -> IOException("EIO")
            else -> null
        }

    private fun call(
        method: String,
        arguments: JSONObject = JSONObject(),
    ) = JSONObject(ringer.call(method, arguments.toString()))

    private fun contract(path: String) = JSONObject(text(path))

    private fun text(path: String): String =
        InstrumentationRegistry.getInstrumentation().context.assets.open(path).use { it.readBytes().decodeToString() }

    /** Липсващо поле и null значат едно и също. */
    private fun assertSame(
        where: String,
        expected: JSONObject,
        actual: JSONObject,
    ) = assertEquals(where, plain(expected), plain(actual))

    private fun plain(value: Any): Any =
        when (value) {
            is JSONObject -> value.keys().asSequence().filterNot(value::isNull).associateWith { plain(value.get(it)) }
            is JSONArray -> List(value.length()) { plain(value.get(it)) }
            is Int -> value.toLong()
            else -> value
        }

    private class FakePhone : PhoneActions {
        var isConfirmed = false

        override fun currentZone() = "Europe/Sofia"

        override fun permissions() =
            PermissionKind.entries.associateWith { if (it == PermissionKind.EXACT_ALARM) PermissionState.BLOCKED else PermissionState.OK }

        override fun openSetting(kind: PermissionKind) = true

        override fun confirmAutoStart() {
            isConfirmed = true
        }

        override fun autoStartGuide() = AutoStartGuide.HONOR

        override fun openReminder() = true

        override fun showMissed(
            title: String,
            body: String,
        ) = Unit

        override fun hideMissed() = Unit

        override fun ringsChanged() = Unit
    }
}
