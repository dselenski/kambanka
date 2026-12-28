package io.github.dselenski.kambanka.ringer

import io.github.dselenski.kambanka.acceptance.MiniJson
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.io.IOException

/** Проверката на пробните заявки и спирането на процеса след точна стъпка. */
class ProbeRequestsTest {
    @get:Rule
    val folder = TemporaryFolder()

    private val time = StillTime(at(9))
    private var stops = 0

    private val good = mapOf("count" to 2, "everyMinutes" to 5, "firstAfterMinutes" to 1, "people" to 1, "kind" to "daily")

    @Suppress("UNCHECKED_CAST")
    @Test
    fun `примерите от договора се приемат и отказват както е записано`() {
        val contract = File(System.getProperty("kambanka.contracts")!!, "k14-probe/commands.json").readText()
        val examples = MiniJson.parse(contract).normal() as Map<String, Any?>
        for (name in listOf("testRings", "removeTestRings", "readTestTraces")) {
            val input = (examples[name] as Map<String, Any?>)["input"] as Map<String, Any?>
            assertTrue(name, ProbeCommand.of(name)!!.accepts(input))
        }
        val withStop = (examples["testRingsWithStop"] as Map<String, Any?>)["input"] as Map<String, Any?>
        assertTrue(ProbeCommand.TEST_RINGS.accepts(withStop))
        assertEquals(StopStep(RingPath.PRESS, 1), stopAfter(withStop))

        val refused = (examples["refused"] as List<Map<String, Any?>>).filter { it["output"] == mapOf("error" to "badInput") }
        assertEquals(2, refused.size)
        for (example in refused) {
            assertFalse(example["why"] as String, ProbeCommand.of(example["command"] as String)!!.accepts(example["input"] as Map<String, Any?>))
        }
    }

    @Test
    fun `невъзможните стойности се отказват`() {
        val bad =
            listOf(
                good - "kind",
                good + ("count" to 101),
                good + ("count" to "2"),
                good + ("count" to 2.0),
                good + ("everyMinutes" to 0),
                good + ("firstAfterMinutes" to 0),
                good + ("people" to 2),
                good + ("kind" to "weekly"),
                // Последното напомняне е на цял ден напред.
                good + ("firstAfterMinutes" to 1435),
                good + ("everyMinutes" to Int.MAX_VALUE),
                good + ("stopAfter" to null),
                good + ("stopAfter" to mapOf("path" to "wake")),
                good + ("stopAfter" to mapOf("path" to "sleep", "step" to 1)),
                good + ("stopAfter" to mapOf("path" to "wake", "step" to 9)),
                good + ("stopAfter" to mapOf("path" to "press", "step" to 6)),
                good + ("stopAfter" to mapOf("path" to "press", "step" to 0)),
            )
        for (input in bad) assertFalse("$input", ProbeCommand.TEST_RINGS.accepts(input))
        assertTrue(ProbeCommand.TEST_RINGS.accepts(good + ("firstAfterMinutes" to 1434)))
        assertTrue(ProbeCommand.TEST_RINGS.accepts(good + ("stopAfter" to mapOf("path" to "wake", "step" to 8))))
        val times = mapOf("attemptSeconds" to 10, "retrySeconds" to 30, "silenceSeconds" to 15)
        assertTrue(ProbeCommand.TEST_RINGS.accepts(good + ("times" to times)))
        assertFalse(ProbeCommand.TEST_RINGS.accepts(good + ("times" to times - "retrySeconds")))
        assertFalse(ProbeCommand.TEST_RINGS.accepts(good + ("times" to times + ("retrySeconds" to 4))))
        assertFalse(ProbeCommand.REMOVE_TEST_RINGS.accepts(good))
        assertNull(ProbeCommand.of("другa"))
        assertNull(ProbeCommand.of(null))
    }

    @Test
    fun `процесът спира веднъж и чак при звъненето`() {
        val disk = ShakyDisk(folder.root)
        stopPoint(disk).set(StopStep(RingPath.WAKE, 3), notBefore = at(9, 1))
        // Нов процес: помни се от диска.
        val stop = stopPoint(disk)
        stop.onStep(RingPath.WAKE, 3)
        assertEquals("Преди часа не спира", 0, stops)
        time.now = at(9, 1)
        stop.onStep(RingPath.WAKE, 2)
        stop.onStep(RingPath.PRESS, 3)
        assertEquals(0, stops)
        stop.onStep(RingPath.WAKE, 3)
        assertEquals(1, stops)
        stop.onStep(RingPath.WAKE, 3)
        stopPoint(disk).onStep(RingPath.WAKE, 3)
        assertEquals("Само веднъж", 1, stops)
    }

    @Test
    fun `нова заявка маха спирането а отказал диск не спира безкрайно`() {
        val disk = ShakyDisk(folder.root)
        val stop = stopPoint(disk)
        stop.onStep(RingPath.PRESS, 1)
        stop.set(StopStep(RingPath.PRESS, 1), notBefore = 0)
        stop.clear()
        stop.onStep(RingPath.PRESS, 1)
        stopPoint(disk).onStep(RingPath.PRESS, 1)
        assertEquals(0, stops)

        disk.failure = IOException("EIO")
        val failed = runCatching { stop.set(StopStep(RingPath.PRESS, 1), notBefore = 0) }
        assertTrue(failed.exceptionOrNull() is IOException)
        stop.onStep(RingPath.PRESS, 1)
        assertEquals(0, stops)
    }

    private fun stopPoint(disk: Disk) = StopPoint(disk, time, { }) { stops++ }

    /** Четецът за тестове дава друг вид цели числа от този в Android. */
    private fun Any?.normal(): Any? =
        when (this) {
            is Long -> if (this in Int.MIN_VALUE..Int.MAX_VALUE) toInt() else this
            is Map<*, *> -> mapValues { it.value.normal() }
            is List<*> -> map { it.normal() }
            else -> this
        }
}
