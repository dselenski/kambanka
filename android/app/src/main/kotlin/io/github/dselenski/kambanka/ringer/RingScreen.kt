package io.github.dselenski.kambanka.ringer

/** Какво показва прозорецът на напомнянето. Номерата са от frontend-components.md. */
internal sealed interface RingScreen {
    /** 5 и 5з: звъни. */
    data class Ringing(
        val shown: ShownIntake,
        /** След „Спри звука“ има време за още един опит (BR6.5). */
        val ringsAfterSilence: Boolean,
    ) : RingScreen

    /** 7: звукът е спрян, приемът чака. */
    data class Silent(
        val shown: ShownIntake,
    ) : RingScreen

    /** 8: преди първото отключване или без текстове. */
    data class General(
        val isRinging: Boolean,
    ) : RingScreen

    /** 5а: потвърждение на заключен телефон. */
    data class Taken(
        val medicine: String,
    ) : RingScreen

    /** Т19: натискането не се е записало. */
    data class NotSaved(
        val problem: PressProblem,
    ) : RingScreen

    companion object {
        /** null, когато няма какво да се покаже и прозорецът се затваря. */
        fun of(
            snapshot: Snapshot,
            isRinging: Boolean,
            problem: PressProblem?,
            takenMedicine: String?,
        ): RingScreen? {
            val shown = snapshot.shown
            return when {
                problem != null -> NotSaved(problem)
                takenMedicine != null -> Taken(takenMedicine)
                snapshot.map == StoredMap.Unreadable -> if (isRinging) General(isRinging = true) else null
                shown == null -> null
                shown.medicine == null -> General(isRinging)
                isRinging -> Ringing(shown, snapshot.now + snapshot.silenceMs < shown.limitAt)
                else -> Silent(shown)
            }
        }
    }
}
