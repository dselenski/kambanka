package io.github.dselenski.kambanka.ringer

import android.app.AlarmManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Съобщенията, които праща само Android: пускане, отключване, обновяване,
 * часовник и зона. Данни от тях не се ползват.
 */
class SystemReceiver : BroadcastReceiver() {
    override fun onReceive(
        context: Context,
        intent: Intent,
    ) {
        val event = SystemEvent.entries.firstOrNull { it.action == intent.action } ?: return
        val pending = goAsync()
        RingerRuntime.get(context).onSystem(event) { pending.finish() }
    }
}

/** Какво значи всяко съобщение за Ringer. */
internal enum class SystemEvent(
    val action: String,
    /** Причината за Dart (К3); null, когато няма. */
    val reason: WakeReason?,
    /** Чакащ прием звъни веднага (BR4.6). */
    val ringsNow: Boolean,
) {
    STARTED(Intent.ACTION_LOCKED_BOOT_COMPLETED, reason = null, ringsNow = true),
    UNLOCKED(Intent.ACTION_BOOT_COMPLETED, WakeReason.UNLOCKED, ringsNow = false),
    UPDATED(Intent.ACTION_MY_PACKAGE_REPLACED, WakeReason.APP_UPDATED, ringsNow = true),
    CLOCK(Intent.ACTION_TIME_CHANGED, WakeReason.CLOCK_CHANGED, ringsNow = true),
    ZONE(Intent.ACTION_TIMEZONE_CHANGED, WakeReason.ZONE_CHANGED, ringsNow = false),
    EXACT_ALARM(AlarmManager.ACTION_SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED, reason = null, ringsNow = false),
}
