package io.github.dselenski.kambanka.ringer

/** Кога Android да събуди Ringer. Чиста сметка: моментът идва отвън. */
internal object WakePlan {
    /** Резервното събуждане: идва само когато истинското не е насрочено (BR4.9). */
    const val BACKUP_MS = 10 * MINUTE_MS

    /** „Сега“ за приемниците: само точният час има право да пусне услуга. */
    private const val SOON_MS = 1000L

    /** С колко пазачът е след точното събуждане. */
    private const val GUARD_MS = 2 * MINUTE_MS

    fun backup(now: Long): Long = now + BACKUP_MS

    fun soon(now: Long): Long = now + SOON_MS

    /**
     * Следващото събуждане или null, когато няма за какво.
     * [isNeededSoon]: прием чака или Dart трябва да поработи.
     */
    fun next(
        snapshot: Snapshot,
        isNeededSoon: Boolean = false,
    ): Long? =
        when {
            snapshot.map == StoredMap.None -> null
            isNeededSoon -> soon(snapshot.now)
            // Без четима карта звъни с общ екран, докато Dart направи нова.
            snapshot.map == StoredMap.Unreadable -> backup(snapshot.now)
            else -> snapshot.nextWakeAt
        }

    /**
     * Неточното събуждане до точното. Само където човек може да отнеме точния
     * час: там Android трие точните без предупреждение.
     */
    fun guard(
        at: Long,
        canBeRevoked: Boolean,
    ): Long? = if (canBeRevoked) at + GUARD_MS else null
}
