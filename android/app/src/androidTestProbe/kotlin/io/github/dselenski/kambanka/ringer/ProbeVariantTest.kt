package io.github.dselenski.kambanka.ringer

import androidx.test.platform.app.InstrumentationRegistry
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.IOException

/** Пътят на пробната заявка срещу примерите от contracts/k14-probe. */
class ProbeVariantTest {
    @get:Rule
    val folder = TemporaryFolder(InstrumentationRegistry.getInstrumentation().targetContext.cacheDir)

    private val examples = JSONObject(contract())
    private lateinit var disk: ShakyDisk
    private var isUnlocked = true
    private var stops = 0
    private lateinit var probe: ProbeVariant

    @Before
    fun setUp() {
        disk = ShakyDisk(folder.newFolder())
        restart()
    }

    private fun restart() {
        val stop = StopPoint(disk, StillTime(1799737200000), {}) { stops++ }
        probe = ProbeVariant({ disk.takeIf { isUnlocked } }, stop)
    }

    @Test
    fun `заявката минава от командата до Dart и обратно`() {
        val example = examples.getJSONObject("testRings")
        assertSame(example.getJSONObject("accepted"), add("testRings"))
        assertSame(example.getJSONObject("pending"), probe.answer("testRings", 1, 1))
        restart()
        val request = call("takeTestRequest")
        assertEquals("testRings", request.getString("command"))
        assertSame(example.getJSONObject("input"), request.getJSONObject("input"))

        finish(1, example.getJSONObject("done").getJSONArray("rows"))
        assertSame(example.getJSONObject("done"), probe.answer("testRings", 1, 1))
        assertEquals("Изпълнената не се дава пак", 0, call("takeTestRequest").length())

        assertEquals(2, add("removeTestRings").getInt("requestNumber"))
        assertEquals("badInput", probe.answer("testRings", 1, 1).getString("error"))
        // Закъснял резултат не отива при новата заявка.
        finish(1, JSONArray())
        assertEquals("pending", probe.answer("removeTestRings", 2, 1).getString("state"))
    }

    @Test
    fun `отказите са с кодовете от договора`() {
        isUnlocked = false
        assertEquals("locked", add("readTestTraces").getString("error"))
        assertEquals("locked", probe.answer("readTestTraces", 1, 1).getString("error"))
        isUnlocked = true
        assertEquals("badInput", probe.add("testRings", "не е JSON").getString("error"))
        assertEquals("badInput", probe.add("testRings", "{}").getString("error"))
        disk.failure = IOException("ENOSPC")
        assertEquals("noSpace", add("readTestTraces").getString("error"))
        disk.failure = null

        add("testRings")
        call("finishTestRequest", JSONObject().put("requestNumber", 1).put("error", "testRingsWaiting"))
        val answer = probe.answer("testRings", 1, 1)
        assertEquals("done", answer.getString("state"))
        assertEquals("testRingsWaiting", answer.getString("error"))
    }

    @Test
    fun `резултатът идва на части от по сто реда`() {
        add("readTestTraces")
        finish(1, JSONArray((1..201).map { JSONObject().put("ringTraceId", it) }))
        val parts = (1..3).map { probe.answer("readTestTraces", 1, it) }
        assertEquals(listOf(3, 3, 3), parts.map { it.getInt("parts") })
        assertEquals(listOf(100, 100, 1), parts.map { it.getJSONArray("rows").length() })
        assertEquals("badInput", probe.answer("readTestTraces", 1, 4).getString("error"))

        add("readTestTraces")
        finish(2, JSONArray())
        assertEquals(1, probe.answer("readTestTraces", 2, 1).getInt("parts"))
    }

    @Test
    fun `спирането е готово с резултата и идва от първото звънене`() {
        val input = JSONObject(examples.getJSONObject("testRingsWithStop").getJSONObject("input").toString())
        input.put("stopAfter", JSONObject().put("path", "wake").put("step", 1))
        probe.add("testRings", input.toString())
        probe.onStep(RingPath.WAKE, 1)
        finish(1, examples.getJSONObject("testRings").getJSONObject("done").getJSONArray("rows"))
        assertEquals(0, stops)
        probe.onStep(RingPath.WAKE, 1)
        assertEquals(1, stops)
        assertNull(probe.call("другo", JSONObject()))
    }

    private fun add(command: String) = probe.add(command, examples.getJSONObject(command).getJSONObject("input").toString())

    private fun call(
        method: String,
        arguments: JSONObject = JSONObject(),
    ) = probe.call(method, arguments)!!

    private fun finish(
        number: Int,
        rows: JSONArray,
    ) = call("finishTestRequest", JSONObject().put("requestNumber", number).put("rows", rows))

    private fun assertSame(
        expected: JSONObject,
        actual: JSONObject,
    ) = assertTrue("Очаква се $expected, а е $actual", plain(expected) == plain(actual))

    private fun plain(value: Any): Any =
        when (value) {
            is JSONObject -> value.keys().asSequence().associateWith { plain(value.get(it)) }
            is JSONArray -> List(value.length()) { plain(value.get(it)) }
            is Number -> value.toLong()
            else -> value
        }

    private fun contract() =
        InstrumentationRegistry
            .getInstrumentation()
            .context.assets
            .open("k14-probe/commands.json")
            .use { it.readBytes().decodeToString() }
}
