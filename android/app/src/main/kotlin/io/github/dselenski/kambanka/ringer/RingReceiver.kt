package io.github.dselenski.kambanka.ringer

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** Точният час и бутонът „Взех“ от известието. Достъпен е само за приложението. */
class RingReceiver : BroadcastReceiver() {
    override fun onReceive(
        context: Context,
        intent: Intent,
    ) {
        val runtime = RingerRuntime.get(context)
        when (intent.action) {
            ACTION_WAKE -> {
                val pending = goAsync()
                val plannedAt = intent.getLongExtra(EXTRA_PLANNED_AT, Long.MAX_VALUE)
                runtime.onAlarm(intent.getBooleanExtra(EXTRA_BACKUP, false), plannedAt) { pending.finish() }
            }
            ACTION_TAKEN -> {
                val target = PressTarget.from(intent) ?: return
                val pending = goAsync()
                runtime.press(PressAction.TAKEN, target) { pending.finish() }
            }
        }
    }

    internal companion object {
        const val ACTION_TAKEN = "io.github.dselenski.kambanka.action.TAKEN"
        const val ACTION_WAKE = "io.github.dselenski.kambanka.action.WAKE"
        const val EXTRA_BACKUP = "backup"
        const val EXTRA_PLANNED_AT = "plannedAt"
    }
}

/**
 * За кои приеми е бутонът. Носи всичко за записа, затова „Взех“ не чака
 * четенето на картата.
 */
internal data class PressTarget(
    val dataSetId: String,
    val mapVersion: Int,
    val intakes: List<PressedIntake>,
) {
    /** Известие има бутон само за един прием. */
    fun putInto(intent: Intent): Intent {
        val intake = intakes.single()
        return intent
            // Различава бутоните: старо известие не получава данните на новото.
            .setIdentifier("$dataSetId/${intake.intakeKey}/${intake.planVersionId}/${intake.plannedAt}")
            .putExtra(DATA_SET, dataSetId)
            .putExtra(MAP_VERSION, mapVersion)
            .putExtra(INTAKE, intake.intakeKey)
            .putExtra(PLAN_VERSION, intake.planVersionId)
            .putExtra(PLANNED_AT, intake.plannedAt)
    }

    companion object {
        private const val DATA_SET = "dataSetId"
        private const val MAP_VERSION = "mapVersion"
        private const val INTAKE = "intakeKey"
        private const val PLAN_VERSION = "planVersionId"
        private const val PLANNED_AT = "plannedAt"

        fun of(shown: ShownIntake) = PressTarget(shown.dataSetId, shown.mapVersion, listOf(shown.intake))

        fun from(intent: Intent): PressTarget? {
            if (!intent.hasExtra(MAP_VERSION) || !intent.hasExtra(PLANNED_AT)) return null
            return PressTarget(
                dataSetId = intent.getStringExtra(DATA_SET) ?: return null,
                mapVersion = intent.getIntExtra(MAP_VERSION, 0),
                intakes =
                    listOf(
                        PressedIntake(
                            intakeKey = intent.getStringExtra(INTAKE) ?: return null,
                            planVersionId = intent.getStringExtra(PLAN_VERSION) ?: return null,
                            plannedAt = intent.getLongExtra(PLANNED_AT, 0),
                        ),
                    ),
            )
        }
    }
}
