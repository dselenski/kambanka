package io.github.dselenski.kambanka.ringer

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.net.Uri
import io.github.dselenski.kambanka.MainActivity
import io.github.dselenski.kambanka.R

/** Известията на Ringer: докато звъни, 7а, 8а и тихото за работа на Dart. */
internal class RingNotices(
    private val context: Context,
) {
    private val manager = context.getSystemService(NotificationManager::class.java)

    init {
        manager.createNotificationChannels(
            listOf(
                channel(RINGING, R.string.channel_ringing, NotificationManager.IMPORTANCE_HIGH).apply { setSound(null, null) },
                channel(RINGING_ALONE, R.string.channel_ringing_alone, NotificationManager.IMPORTANCE_HIGH).apply {
                    setSound(melody(), ALARM_AUDIO)
                    vibrationPattern = RingSound.VIBRATION
                },
                channel(WAITING, R.string.channel_waiting, NotificationManager.IMPORTANCE_LOW),
                channel(MISSED, R.string.channel_missed, NotificationManager.IMPORTANCE_LOW),
                channel(WORK, R.string.channel_work, NotificationManager.IMPORTANCE_LOW),
            ),
        )
    }

    private fun channel(
        id: String,
        name: Int,
        importance: Int,
    ) = NotificationChannel(id, context.getString(name), importance)

    /**
     * По име, а не по номер: каналът пази адреса завинаги, а номерът може да
     * сочи друго след обновяване.
     */
    private fun melody(): Uri =
        Uri
            .Builder()
            .scheme(ContentResolver.SCHEME_ANDROID_RESOURCE)
            .authority(context.packageName)
            .appendPath(context.resources.getResourceTypeName(R.raw.melody))
            .appendPath(context.resources.getResourceEntryName(R.raw.melody))
            .build()

    /** Тихото известие на услугата, докато работи само Dart. */
    fun work(): Notification =
        builder(WORK)
            .setContentTitle(context.getString(R.string.work_title))
            .setContentIntent(openApp())
            .build()

    /**
     * Изскачащото известие. На изгасен или заключен екран Android отваря
     * прозореца вместо него (BR6.4).
     */
    fun ringing(
        next: Snapshot,
        isUpdate: Boolean,
    ): Notification = ringing(RINGING, next).setOnlyAlertOnce(isUpdate).build()

    /**
     * Звъни само с известие, когато услуга не може да има. Android повтаря
     * мелодията и го маха след [forMs]. По време на разговор известието мълчи.
     * Връща false, когато известията са забранени.
     */
    fun ringAlone(
        next: Snapshot,
        forMs: Long,
        isInCall: Boolean,
    ): Boolean {
        val channel = if (isInCall) RINGING else RINGING_ALONE
        if (!manager.areNotificationsEnabled()) return false
        if (manager.getNotificationChannel(channel).importance == NotificationManager.IMPORTANCE_NONE) return false
        val notification = ringing(channel, next).setTimeoutAfter(forMs).build()
        notification.flags = notification.flags or Notification.FLAG_INSISTENT
        // Ново известие на същото място не звъни пак, докато старото стои.
        manager.cancel(ALONE_ID)
        manager.notify(ALONE_ID, notification)
        return true
    }

    fun stopRingingAlone() = manager.cancel(ALONE_ID)

    private fun ringing(
        channel: String,
        next: Snapshot,
    ): Notification.Builder {
        val shown = next.shown
        val time = context.getString(R.string.ring_title)
        val medicine = shown?.medicine
        val builder =
            builder(channel)
                .setCategory(Notification.CATEGORY_ALARM)
                .setOngoing(true)
                .setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
                .setContentIntent(openWindow())
                .setFullScreenIntent(openWindow(), true)
        return if (shown == null || medicine == null) {
            builder.setContentTitle(time).addAction(action(R.string.ring_unlock, openWindow()))
        } else {
            builder.setContentTitle(medicine).setContentText(time).addAction(action(R.string.ring_taken, taken(shown)))
        }
    }

    /** 7а: приемът чака между звъненията. */
    fun showWaiting(
        shown: ShownIntake,
        problem: PressProblem?,
    ) {
        val medicine = shown.medicine
        val next = nextRingText(context, shown)
        val builder = builder(WAITING).setCategory(Notification.CATEGORY_REMINDER).setContentIntent(openWindow())
        if (medicine == null) {
            builder
                .setContentTitle(context.getString(R.string.ring_title))
                .setContentText(next)
                .addAction(action(R.string.ring_unlock, openWindow()))
        } else {
            builder
                .setContentTitle(context.getString(R.string.waiting_title, medicine))
                .setContentText(if (problem == null) next else context.getString(R.string.not_saved))
                .addAction(action(R.string.ring_taken, taken(shown)))
        }
        manager.notify(WAITING_ID, builder.build())
    }

    fun hideWaiting() = manager.cancel(WAITING_ID)

    /** 8а: текстът идва от Dart и е без имена (BR6.6). */
    fun showMissed(
        title: String,
        body: String,
    ) = manager.notify(
        MISSED_ID,
        builder(MISSED)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setAutoCancel(true)
            .setContentIntent(openApp())
            .addAction(action(R.string.missed_open, openApp()))
            .build(),
    )

    fun hideMissed() = manager.cancel(MISSED_ID)

    /** Името се вижда и на заключен екран (FR3.1); скриването му идва с U7. */
    private fun builder(channel: String) =
        Notification
            .Builder(context, channel)
            .setSmallIcon(R.drawable.ic_notice)
            .setColor(context.getColor(R.color.ring_accent))
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setShowWhen(false)

    private fun action(
        text: Int,
        intent: PendingIntent,
    ) = Notification.Action.Builder(null, context.getString(text), intent).build()

    private fun taken(shown: ShownIntake): PendingIntent =
        PendingIntent.getBroadcast(
            context,
            0,
            PressTarget.of(shown).putInto(
                Intent(context, RingReceiver::class.java)
                    .setAction(RingReceiver.ACTION_TAKEN)
                    .addFlags(Intent.FLAG_RECEIVER_FOREGROUND),
            ),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

    private fun openWindow(): PendingIntent =
        PendingIntent.getActivity(context, 0, RingActivity.intent(context), PendingIntent.FLAG_IMMUTABLE)

    private fun openApp(): PendingIntent =
        PendingIntent.getActivity(context, 0, Intent(context, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)

    companion object {
        const val WORK_ID = 1
        const val RINGING_ID = 2
        const val ALONE_ID = 3
        const val WAITING_ID = 4
        const val MISSED_ID = 5

        private const val RINGING = "ringing"
        private const val RINGING_ALONE = "ringing_alone"
        private const val WAITING = "waiting"
        private const val MISSED = "missed"
        private const val WORK = "work"
    }
}

/** „Ще звънне пак в 9:06.“ или „Няма да звънне пак, чака до 10:00.“ (BR6.5). */
internal fun nextRingText(
    context: Context,
    shown: ShownIntake,
): String =
    shown.nextAttemptAt?.let { context.getString(R.string.next_ring, clockText(it)) }
        ?: context.getString(R.string.no_next_ring, clockText(shown.limitAt))
