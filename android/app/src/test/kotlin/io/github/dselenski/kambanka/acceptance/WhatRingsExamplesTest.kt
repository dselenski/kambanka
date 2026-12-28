package io.github.dselenski.kambanka.acceptance

import io.github.dselenski.kambanka.ringer.PendingReason
import io.github.dselenski.kambanka.ringer.PressAction
import io.github.dselenski.kambanka.ringer.PressSource
import io.github.dselenski.kambanka.ringer.PressedIntake
import io.github.dselenski.kambanka.ringer.Ring
import io.github.dselenski.kambanka.ringer.RingMap
import io.github.dselenski.kambanka.ringer.RingPress
import io.github.dselenski.kambanka.ringer.RingTiming
import io.github.dselenski.kambanka.ringer.RingerWake
import java.io.File

/** Примерите на компютъра, прочетени с малкия четец само за тестовете. */
class WhatRingsExamplesTest : WhatRingsExamples() {
    override fun contract(path: String): String = File(System.getProperty("kambanka.contracts"), path).readText()

    override fun readMap(node: Map<String, Any?>): RingMap {
        val timing = node(node["timing"])
        return RingMap(
            dataSetId = node["dataSetId"] as String,
            replacesDataSetId = node["replacesDataSetId"] as String?,
            mapVersion = node.int("mapVersion"),
            lastPressNumber = node.int("lastPressNumber"),
            createdAt = node["createdAt"] as Long,
            coversUntil = node["coversUntil"] as Long,
            durationMinutes = nodes(node["ringModes"]).associate { (it["medicineId"] as String) to it.int("durationMinutes") },
            timing =
                RingTiming(
                    attemptSeconds = timing.int("attemptSeconds"),
                    retrySeconds = timing.int("retrySeconds"),
                    afterSilenceSeconds = timing.int("afterSilenceSeconds"),
                ),
            rings = nodes(node["rings"]).map(::readRing),
        )
    }

    private fun readRing(node: Map<String, Any?>) =
        Ring(
            intakeKey = node["intakeKey"] as String,
            slotId = node["slotId"] as String?,
            planVersionId = node["planVersionId"] as String,
            personId = node["personId"] as String,
            medicineId = node["medicineId"] as String,
            plannedAt = node["plannedAt"] as Long,
            at = node["at"] as Long,
            windowStart = node["windowStart"] as Long,
            attemptsFrom = node["attemptsFrom"] as Long,
            countFrom = node["countFrom"] as Long,
            nextIntakeAt = node["nextIntakeAt"] as Long?,
        )

    override fun readPress(node: Map<String, Any?>) =
        RingPress(
            dataSetId = node["dataSetId"] as String,
            pressNumber = node.int("pressNumber"),
            source = sources.getValue(node["source"] as String),
            action = actions.getValue(node["action"] as String),
            intakes =
                nodes(node["intakes"]).map {
                    PressedIntake(it["intakeKey"] as String, it["planVersionId"] as String, it["plannedAt"] as Long)
                },
            mapVersion = node.int("mapVersion"),
            pressedAt = node["pressedAt"] as Long,
            takenAt = node["takenAt"] as Long?,
            undoesPressNumber = (node["undoesPressNumber"] as Long?)?.toInt(),
            restoredRings = node["restoredRings"]?.let { rings -> nodes(rings).map(::readRing) },
            bootCount = node.int("bootCount"),
            elapsedMs = node["elapsedMs"] as Long,
        )

    override fun readWake(node: Map<String, Any?>) =
        RingerWake(
            pendingReasons = nodes(node["pendingReasons"]).map { PendingReason(it["reason"] as String, it["wakeId"] as Long?) },
            ringNowSince = node["ringNowSince"] as Long?,
            ringNowStartedAt = node["ringNowStartedAt"] as Long?,
        )

    private fun Map<String, Any?>.int(name: String) = (getValue(name) as Long).toInt()

    private val actions =
        mapOf(
            "taken" to PressAction.TAKEN,
            "silence" to PressAction.SILENCE,
            "noAnswer" to PressAction.NO_ANSWER,
            "undo" to PressAction.UNDO,
        )

    private val sources =
        mapOf(
            "reminder" to PressSource.REMINDER,
            "app" to PressSource.APP,
            "system" to PressSource.SYSTEM,
        )
}
