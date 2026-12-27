package io.github.dselenski.kambanka.acceptance

import io.github.dselenski.kambanka.ringer.ApplyMapCode
import io.github.dselenski.kambanka.ringer.PressAction
import io.github.dselenski.kambanka.ringer.PressSource
import io.github.dselenski.kambanka.ringer.RingDecision
import io.github.dselenski.kambanka.ringer.RingMap
import io.github.dselenski.kambanka.ringer.RingPress
import io.github.dselenski.kambanka.ringer.RingerParts
import io.github.dselenski.kambanka.ringer.RingerWake
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Приемни тестове П01 до П19: примерите от contracts/what-rings/ срещу правилото „какво звъни“.
 *
 * Тестът превърта времето от observeFrom до observeUntil и на всеки 30 секунди, както и на всяка
 * граница от очакваното, пита какво звъни. Натискане от „arriving“ се появява в мига си, а записано
 * „няма отговор“ се добавя към натисканията, както го прави Ringer.
 */
abstract class WhatRingsExamples {
    /** Съдържанието на файл от contracts/. */
    protected abstract fun contract(path: String): String

    protected abstract fun readMap(node: Map<String, Any?>): RingMap

    protected abstract fun readPress(node: Map<String, Any?>): RingPress

    protected abstract fun readWake(node: Map<String, Any?>): RingerWake

    @Test
    fun `П01 никой не отговаря`() = example("p01-no-answer")

    @Test
    fun `П02 „Спри звука“ и две нови карти`() = example("p02-silence")

    @Test
    fun `П03 „Спри звука“ 3 минути преди границата`() = example("p03-silence-before-limit")

    @Test
    fun `П04 „Взех“ два пъти`() = example("p04-taken-twice")

    @Test
    fun `П05 „Взех“ докато Dart смята карта`() {
        val maps = maps("p05-press-while-computing")
        val gate = RingerParts.mapGate()
        val old = maps.getValue("старата")
        assertEquals(
            "картата без новото натискане се отказва",
            ApplyMapCode.MISSING_PRESSES,
            gate.check(old, 1, maps.getValue("отказаната")),
        )
        assertEquals(
            "следващата карта се приема",
            ApplyMapCode.ACCEPTED,
            gate.check(old, 1, maps.getValue("следващата")),
        )
        example("p05-press-while-computing")
    }

    @Test
    fun `П06 пуснат преди границата`() = example("p06-started-before-limit")

    @Test
    fun `П07 пуснат след границата`() = example("p07-started-after-limit")

    @Test
    fun `П08 белегът важи веднъж`() = example("p08-ring-now-once")

    @Test
    fun `П09 часовникът е върнат`() = example("p09-clock-back")

    @Test
    fun `П10 „Не е взето“`() = example("p10-not-taken")

    @Test
    fun `П11 нов час докато приемът чака`() = example("p11-new-time-while-waiting")

    @Test
    fun `П12 седемте случая на смяна на часа`() = example("p12-change-time")

    @Test
    fun `П13 първият прием на ново име`() = example("p13-first-intake")

    @Test
    fun `П14 „Не е взето“ и после нов час`() = example("p14-not-taken-then-new-time")

    @Test
    fun `П15 два чакащи приема`() = example("p15-two-waiting")

    @Test
    fun `П16 следващият прием е граница`() = example("p16-next-intake-is-limit")

    @Test
    fun `П17 смяна на времето`() = example("p17-daylight-saving")

    @Test
    fun `П18 изключен 31 дни`() = example("p18-off-31-days")

    @Test
    fun `П19 нова часова зона`() = example("p19-zone-change")

    private fun document(name: String): Map<String, Any?> = node(MiniJson.parse(contract("what-rings/$name.json")))

    private fun maps(name: String): Map<String, RingMap> = node(document(name)["maps"]).mapValues { readMap(node(it.value)) }

    private fun example(name: String) {
        val maps = maps(name)
        val cases = nodes(document(name)["ringer"])
        assertTrue("$name: няма случаи", cases.isNotEmpty())
        for (case in cases) {
            val runs = nodes(case["runs"])
            assertTrue("$name: няма карти", runs.isNotEmpty())
            for (run in runs) {
                Observation(
                    where = "$name, „${case["name"]}“, ${run["name"]}",
                    map = maps.getValue(run["map"] as String),
                    presses = nodes(run["presses"]).map(::readPress),
                    arriving = nodes(run["arriving"]).map(::readPress),
                    wake = readWake(node(case["wake"])),
                    from = case["observeFrom"] as Long,
                    until = case["observeUntil"] as Long,
                    expected = Expected(node(case["expected"])),
                ).check()
            }
        }
    }

    private class Sound(
        val from: Long,
        val to: Long,
        val attempt: Int?,
    )

    private class Expected(
        node: Map<String, Any?>,
    ) {
        val sounds = nodes(node["sounds"]).map { Sound(it["from"] as Long, it["to"] as Long, (it["attempt"] as Long?)?.toInt()) }
        val noAnswers = nodes(node["noAnswers"]).map { (it["intakeKey"] as String) to (it["at"] as Long) }
        val shown = nodes(node["shown"]).associate { (it["at"] as Long) to (it["intakeKey"] as String) }

        fun nextAfter(moment: Long): Long? = (sounds.map { it.from } + noAnswers.map { it.second }).filter { it > moment }.minOrNull()

        val nothing get() = sounds.isEmpty() && noAnswers.isEmpty()
    }

    private class Observation(
        val where: String,
        val map: RingMap,
        presses: List<RingPress>,
        val arriving: List<RingPress>,
        var wake: RingerWake,
        val from: Long,
        val until: Long,
        val expected: Expected,
    ) {
        private val rule = RingerParts.whatRings()
        private val known = presses.toMutableList()

        fun check() {
            for (now in moments()) {
                val news = arriving.filter { it.pressedAt <= now && it !in known }
                known += news
                val decision = rule.decide(map, known.filter { it.pressNumber > map.lastPressNumber }, wake, now)
                checkSound(decision, now)
                checkNoAnswer(decision, now)
                expected.shown[now]?.let { assertEquals("${at(now)}: кой прием се вижда", it, decision.shownKey) }
                if (expected.nothing) assertTrue("${at(now)}: никой не чака", decision.waiting.isEmpty())
                expected.nextAfter(now)?.let { assertEquals("${at(now)}: следващото събуждане", it, decision.nextWakeAt) }
                wake = decision.wake
            }
        }

        private fun moments(): List<Long> {
            val edges = expected.sounds.flatMap { listOf(it.from, it.to - 1000, it.to) }
            val others = expected.noAnswers.map { it.second } + expected.shown.keys + arriving.map { it.pressedAt }
            return ((from until until step 30_000) + edges + others).filter { it in from until until }.distinct().sorted()
        }

        private fun checkSound(
            decision: RingDecision,
            now: Long,
        ) {
            val sound = expected.sounds.firstOrNull { now >= it.from && now < it.to }
            assertEquals("${at(now)}: звъни ли", sound != null, decision.attempts.isNotEmpty())
            if (sound == null) return
            if (arriving.isEmpty()) assertEquals("${at(now)}: край на опита", sound.to, decision.attempts.maxOf { it.endsAt })
            sound.attempt?.let { assertEquals("${at(now)}: номер на опита", it, decision.attempts.single().attempt) }
        }

        private fun checkNoAnswer(
            decision: RingDecision,
            now: Long,
        ) {
            val due = expected.noAnswers.filter { it.second == now }.map { it.first }
            assertEquals("${at(now)}: „няма отговор“", due.sorted(), decision.expired.map { it.intakeKey }.sorted())
            for ((key, limit) in expected.noAnswers) {
                val waiting = decision.waiting.firstOrNull { it.intakeKey == key } ?: continue
                assertEquals("${at(now)}: границата на $key", limit, waiting.limitAt)
            }
            for (intake in decision.expired) {
                val last = maxOf(known.maxOfOrNull { it.pressNumber } ?: 0, map.lastPressNumber)
                known +=
                    RingPress(
                        dataSetId = map.dataSetId,
                        pressNumber = last + 1,
                        source = PressSource.SYSTEM,
                        action = PressAction.NO_ANSWER,
                        intakes = listOf(intake),
                        mapVersion = map.mapVersion,
                        pressedAt = now,
                        takenAt = null,
                        undoesPressNumber = null,
                        restoredRings = null,
                        bootCount = 7,
                        elapsedMs = 1,
                    )
            }
        }

        private fun at(moment: Long) = "$where, ${java.time.Instant.ofEpochMilli(moment)}"
    }
}
