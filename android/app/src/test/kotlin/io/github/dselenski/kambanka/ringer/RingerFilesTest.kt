package io.github.dselenski.kambanka.ringer

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.io.IOException

/** Файловете на Ringer върху истински диск, който може да откаже или да прекъсне. */
class RingerFilesTest {
    @get:Rule
    val folder = TemporaryFolder()

    private val codec = NumberedCodec()
    private val time = StillTime(at(9))
    private lateinit var open: ShakyDisk
    private lateinit var guarded: ShakyDisk
    private var isUnlocked = true
    private lateinit var core: RingerCore

    private val taken get() = core.press(PressAction.TAKEN, listOf(intake), "data-set-1", 1, time.now)
    private val intake = PressedIntake("plan-1|2027-01-12|slot-1", "version-1", at(9))

    @Before
    fun setUp() {
        open = ShakyDisk(folder.newFolder("open"))
        guarded = ShakyDisk(folder.newFolder("guarded"))
        restart()
    }

    @Test
    fun `недописан край се прескача и се отрязва преди следващия ред`() {
        val file = File(open.folder, "file")
        file.writeText("първи\nвтори\nнедопис")
        assertEquals(listOf("първи", "втори"), open.lines("file"))
        open.append("file", "трети")
        assertEquals("първи\nвтори\nтрети\n", file.readText())

        file.writeText("само недописан")
        assertTrue(open.lines("file").isEmpty())
        open.append("file", "ред")
        assertEquals("ред\n", file.readText())
    }

    @Test
    fun `провал при смяна на картата оставя старата`() {
        assertEquals(ApplyMapCode.ACCEPTED, apply(map(ring())))
        for ((message, code) in listOf(
            "ENOSPC (No space left on device)" to ApplyMapCode.NO_SPACE,
            "EIO (I/O error)" to ApplyMapCode.WRITE_FAILED,
        )) {
            for (disk in listOf(open, guarded)) {
                disk.failure = IOException(message)
                assertEquals(code, apply(map(ring(at = at(10))).copy(mapVersion = 2)))
                disk.failure = null
                restart()
                assertEquals(at(9), core.snapshot().shown?.intake?.plannedAt)
                assertEquals("Примерол", core.snapshot().shown?.medicine)
            }
        }
        assertEquals(ApplyMapCode.ACCEPTED, apply(map(ring(at = at(10))).copy(mapVersion = 2)))
    }

    @Test
    fun `събуждане дошло след края на опита пак звъни и редът на опитите остава`() {
        apply(map(ring()))
        time.now = at(9, 3)
        assertTrue(core.snapshot().attempts.isEmpty())
        core.catchUp(plannedAt = at(9))
        assertEquals(listOf(at(9, 5)), core.snapshot().attempts.map { it.endsAt })
        assertEquals(at(9, 10), core.snapshot().nextWakeAt)

        // И следващият опит закъснява.
        time.now = at(9, 12) + 30_000
        assertTrue(core.snapshot().attempts.isEmpty())
        core.catchUp(plannedAt = at(9, 10))
        assertEquals(listOf(at(9, 14) + 30_000), core.snapshot().attempts.map { it.endsAt })
    }

    @Test
    fun `събуждане без пропуснат опит не звъни`() {
        apply(map(ring()))
        // Опитът в 9:00 е звънял, а събуждането е за друго.
        time.now = at(9, 5)
        core.catchUp(plannedAt = at(9, 4))
        assertTrue(core.snapshot().attempts.isEmpty())

        core.press(PressAction.SILENCE, listOf(intake), "data-set-1", 1, time.now)
        time.now = at(9, 7)
        core.catchUp(plannedAt = at(9))
        assertTrue("Звъни в тишината", core.snapshot().attempts.isEmpty())

        time.now = at(9, 13)
        assertTrue(taken is PressResult.Saved)
        core.catchUp(plannedAt = at(9, 10))
        assertTrue("Звъни след „Взех“", core.snapshot().attempts.isEmpty())
    }

    @Test
    fun `прекъснат запис на „Взех“ не е отговор а повторението е един ред`() {
        apply(map(ring()))
        open.cutsAppend = true
        assertEquals(PressResult.NotSaved(isNoSpace = false), taken)
        open.cutsAppend = false
        restart()
        assertEquals(1, core.snapshot().waiting.size)

        assertEquals(PressResult.Saved(1), taken)
        assertEquals(PressResult.AlreadyAnswered, taken)
        restart()
        assertEquals(PressResult.AlreadyAnswered, taken)
        assertTrue(core.snapshot().waiting.isEmpty())
        assertEquals(1, core.presses("data-set-1", after = 0).size)
    }

    @Test
    fun `„Взех“ докато картата се пише я отказва`() {
        apply(map(ring()))
        open.beforeWrite = {
            open.beforeWrite = {}
            assertEquals(PressResult.Saved(1), taken)
        }
        assertEquals(ApplyMapCode.MISSING_PRESSES, apply(map(ring()).copy(mapVersion = 2)))
        assertTrue(core.snapshot().waiting.isEmpty())
        assertEquals(ApplyMapCode.ACCEPTED, apply(map().copy(mapVersion = 2, lastPressNumber = 1)))
    }

    @Test
    fun `погълнатите натискания се махат а номерата продължават`() {
        apply(map(ring()))
        assertEquals(PressResult.Saved(1), taken)
        val next = map(ring("plan-1|2027-01-13|slot-1", at(9) + DAY)).copy(mapVersion = 2, lastPressNumber = 1)
        assertEquals(ApplyMapCode.ACCEPTED, apply(next))
        assertTrue(core.presses("data-set-1", after = 0).isEmpty())

        // Номерът се знае и когато картата вече не се чете.
        File(open.folder, RingerStore.MAP).writeText("повредена")
        restart()
        assertEquals(StoredMap.Unreadable, core.snapshot().map)
        val other = intake.copy(intakeKey = "plan-1|2027-01-13|slot-1")
        assertEquals(PressResult.Saved(2), core.press(PressAction.TAKEN, listOf(other), "data-set-1", 2, time.now))
    }

    @Test
    fun `имената ги няма преди отключване и не са в отворената памет`() {
        apply(map(ring()))
        isUnlocked = false
        restart()
        assertNull(core.snapshot().shown?.medicine)
        isUnlocked = true
        assertEquals("Примерол", core.snapshot().shown?.medicine)

        // Текстове за друга карта не се показват.
        apply(map(ring()).copy(mapVersion = 2))
        assertEquals(1, guarded.names().size)
        File(guarded.folder, guarded.names().single()).writeText("повредени")
        restart()
        assertNull(core.snapshot().shown?.medicine)
        val opened = open.names().map { File(open.folder, it).readText() }
        assertTrue(opened.none { text -> codec.namesIn(text).isNotEmpty() })
    }

    @Test
    fun `пълна памет на границата не звъни а записът се опитва пак`() {
        apply(map(ring()))
        time.now = at(10)
        open.failure = IOException("ENOSPC")
        assertTrue(core.snapshot().attempts.isEmpty())
        core.snapshot()
        assertTrue(core.presses("data-set-1", after = 0).isEmpty())

        open.failure = null
        core.snapshot(isAfterBoot = true)
        assertEquals(PressAction.NO_ANSWER, core.presses("data-set-1", after = 0).single().action)
        // Следата за провала също е изчакала място и е една.
        assertEquals(listOf("pressFailed", "afterBoot"), core.traces(after = 0).map { it.code })
    }

    @Test
    fun `следите са до хиляда и номерата им не се повтарят`() {
        repeat(1003) { core.trace(TraceCode.WAKE_TIMEOUT) }
        restart()
        val traces = core.traces(after = 0)
        assertEquals(1000, traces.size)
        assertEquals(traces.map { it.ringTraceId }.sorted().distinct(), traces.map { it.ringTraceId })

        core.dropTraces(upTo = traces.last().ringTraceId)
        assertTrue(core.traces(after = 0).isEmpty())
        time.now += 5_000
        core.trace(TraceCode.WAKE_FAILED)
        assertTrue(core.traces(after = 0).single().ringTraceId > traces.last().ringTraceId)
    }

    @Test
    fun `отпадат само причините от приключилото събуждане`() {
        core.addReason(WakeReason.RING)
        core.addReason(WakeReason.RING)
        val first = core.startWake()!!
        assertEquals(listOf("ring"), first.reasons)
        core.addReason(WakeReason.PRESS)
        assertTrue(core.hasNewReasons())
        core.finishWake(first.wakeId)
        restart()

        val second = core.startWake()!!
        assertEquals(listOf("press"), second.reasons)
        core.finishWake(first.wakeId.takeIf { it != second.wakeId } ?: 0)
        assertTrue(core.hasReasons())
        assertFalse(core.hasNewReasons())
        core.finishWake(second.wakeId)
        assertNull(core.startWake())
    }

    @Test
    fun `натискане от приложението минава само за своята база и без отговор`() {
        val miss = press(0, PressAction.NO_ANSWER, at(10))
        assertEquals(PressResult.OtherDataSet, core.addPress(miss))
        apply(map(ring()))
        time.now = at(10)
        assertEquals(PressResult.Saved(1), core.addPress(miss))
        assertEquals(PressResult.AlreadyAnswered, core.addPress(miss))
        assertEquals(PressResult.OtherDataSet, core.addPress(miss.copy(dataSetId = "data-set-2")))
    }

    /** Нов процес: всичко се чете от диска. */
    private fun restart() {
        val log = RingerLog {}
        core = RingerCore(RingerStore(open, { guarded.takeIf { isUnlocked } }, codec, log), codec, time, log)
    }

    private fun apply(map: RingMap): ApplyMapCode {
        val texts = RingTexts(map.dataSetId, map.mapVersion, mapOf("medicine-1" to "Примерол"), emptyList())
        return core.applyMap(codec.put(map), codec.put(texts))
    }
}

/**
 * Документите като номера: проверява се редът на записите, а не видът им.
 * Истинският JSON се чете от Android и се изпитва в емулатора.
 */
private class NumberedCodec : RingerCodec {
    private val documents = mutableListOf<Any>()

    fun put(document: Any): String {
        documents += document
        return "<${documents.lastIndex}>"
    }

    fun namesIn(text: String): List<RingTexts> = text.lines().filter { it.startsWith("<") }.mapNotNull { find(it) as? RingTexts }

    private fun find(text: String): Any? =
        Regex("<(\\d+)>")
            .matchEntire(text)
            ?.let { documents[it.groupValues[1].toInt()] }

    private inline fun <reified T> get(text: String): T = find(text) as? T ?: throw UnreadableDocument("Повреден документ.")

    override fun map(text: String): RingMap = get(text)

    override fun press(text: String): RingPress = get(text)

    override fun wake(text: String): RingerWake = get(text)

    override fun texts(text: String): RingTexts = get(text)

    override fun trace(text: String): RingTrace = get(text)

    override fun write(press: RingPress) = put(press)

    override fun write(wake: RingerWake) = put(wake)

    override fun write(trace: RingTrace) = put(trace)
}
