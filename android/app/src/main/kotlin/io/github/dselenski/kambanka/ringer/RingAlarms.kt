package io.github.dselenski.kambanka.ringer

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import io.github.dselenski.kambanka.MainActivity

/** Единственото място, което насрочва събуждане в Android. */
internal class RingAlarms(
    private val context: Context,
) {
    private val manager = context.getSystemService(AlarmManager::class.java)

    /** На Android 12 човекът може да отнеме точния час; после той е сигурен. */
    private val canBeRevoked = Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU

    fun canBeExact(): Boolean = manager.canScheduleExactAlarms()

    /**
     * Сменя насроченото събуждане; при null го маха. Мястото е едно, затова
     * няма миг без събуждане и няма две едновременно.
     */
    fun schedule(
        at: Long?,
        isBackup: Boolean = false,
    ) {
        val wake = wake(WAKE_PLACE, at, isBackup)
        val guard = wake(GUARD_PLACE, at, isBackup)
        if (at == null) {
            manager.cancel(wake)
            manager.cancel(guard)
            return
        }
        // Разрешението може да изчезне и между въпроса и насрочването.
        val isExact = canBeExact() && scheduleExact(at, wake)
        if (!isExact) manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, wake)
        WakePlan.guard(at, canBeRevoked)?.let { manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, it, guard) }
    }

    private fun scheduleExact(
        at: Long,
        wake: PendingIntent,
    ): Boolean =
        try {
            manager.setAlarmClock(AlarmManager.AlarmClockInfo(at, openApp()), wake)
            true
        } catch (_: SecurityException) {
            false
        }

    private fun wake(
        place: Int,
        at: Long?,
        isBackup: Boolean,
    ): PendingIntent =
        PendingIntent.getBroadcast(
            context,
            place,
            Intent(context, RingReceiver::class.java)
                .setAction(RingReceiver.ACTION_WAKE)
                .addFlags(Intent.FLAG_RECEIVER_FOREGROUND)
                .putExtra(RingReceiver.EXTRA_PLANNED_AT, at ?: Long.MAX_VALUE)
                .putExtra(RingReceiver.EXTRA_BACKUP, isBackup),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

    /** Android отваря това, когато човек докосне часа на следващото звънене. */
    private fun openApp(): PendingIntent =
        PendingIntent.getActivity(context, 0, Intent(context, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)

    private companion object {
        const val WAKE_PLACE = 1
        const val GUARD_PLACE = 2
    }
}
