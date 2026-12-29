package io.github.dselenski.kambanka.ringer

import android.app.ForegroundServiceStartNotAllowedException
import android.app.Notification
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.media.AudioManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper

/**
 * Държи процеса жив, докато звъни, докато се чака край на разговор и докато
 * Dart работи. Пуска я само точният час. Работи на главната нишка.
 */
class RingService : Service() {
    /** Приемите, на които се дължи звук след разговор, и докога (BR4.7). */
    private class AfterCall(
        val intakeKeys: Set<String>,
        val until: Long,
    )

    private lateinit var runtime: RingerRuntime
    private lateinit var sound: RingSound
    private lateinit var audio: AudioManager
    private lateinit var ringLock: Awake
    private lateinit var wakeLock: Awake
    private val main = Handler(Looper.getMainLooper())
    private val attemptEnd = Runnable { runtime.refresh() }
    private val callWatcher = AudioManager.OnModeChangedListener { onCallChanged() }
    private var lastStartId = 0
    private var startsInWork = 0

    /** Какво вече има следа: повторно решение в същия опит не прави нова. */
    private val traced = mutableSetOf<Pair<RingKey?, Boolean>>()
    private var generalUntil = 0L
    private var afterCall: AfterCall? = null
    private var waitsForCall = false

    /** Свири или вибрира. */
    internal var isRinging = false
        private set

    private val unlocked =
        object : BroadcastReceiver() {
            override fun onReceive(
                context: Context,
                intent: Intent,
            ) {
                runtime.refresh()
            }
        }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        runtime = RingerRuntime.get(this)
        sound = RingSound(this)
        audio = getSystemService(AudioManager::class.java)
        ringLock = Awake(this, "ring")
        wakeLock = Awake(this, "wake")
        audio.addOnModeChangedListener(mainExecutor, callWatcher)
        registerReceiver(unlocked, IntentFilter(Intent.ACTION_USER_UNLOCKED))
    }

    override fun onStartCommand(
        intent: Intent?,
        flags: Int,
        startId: Int,
    ): Int {
        lastStartId = startId
        runtime.service = this
        val isBackup = intent?.getBooleanExtra(RingReceiver.EXTRA_BACKUP, false) == true
        wakeLock.hold(WAKE_LOCK_MS)
        runtime.serviceStarted()
        // Докато звъни, известието вече е на мястото си.
        if (!isRinging && !show(RingNotices.WORK_ID, runtime.notices.work())) {
            runtime.service = null
            runtime.serviceRefused()
            runtime.ringWithoutService(isBackup) { stopSelf() }
            return START_NOT_STICKY
        }
        startsInWork++
        runtime.variant.onStep(RingPath.WAKE, 2)
        runtime.wakeInService(isBackup) {
            startsInWork--
            finishIfDone()
        }
        return START_NOT_STICKY
    }

    /** Android може да откаже и вече пусната услуга. */
    private fun show(
        id: Int,
        notification: Notification,
    ): Boolean =
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                startForeground(id, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SYSTEM_EXEMPTED)
            } else {
                startForeground(id, notification)
            }
            true
        } catch (_: ForegroundServiceStartNotAllowedException) {
            false
        } catch (_: SecurityException) {
            false
        }

    /** Прилага решението: стъпки 4, 5 и 6. */
    internal fun apply(
        next: Snapshot,
        muted: Set<RingKey>,
        isWake: Boolean,
        isBackup: Boolean,
    ) {
        if (isWake && next.map == StoredMap.Unreadable) {
            generalUntil = next.now + next.attemptMs
            traced -= null to true
            traced -= null to false
        }
        afterCall =
            afterCall?.takeIf { debt ->
                debt.until > next.now && next.waiting.any { it.intake.intakeKey in debt.intakeKeys && it.lastAttempt != null }
            }
        val attempts = next.attempts.filter { it.key !in muted }
        val until = (attempts.map { it.endsAt } + generalUntil + (afterCall?.until ?: 0)).max()
        if (until > next.now) ring(next, attempts, until, isBackup) else stopRinging(next)
        if (isBackup && !isRinging) runtime.traceRing(next, emptyList(), TraceCode.BACKUP_USED, actualAt = null)
        finishIfDone()
    }

    private fun ring(
        next: Snapshot,
        attempts: List<RingAttempt>,
        until: Long,
        isBackup: Boolean,
    ) {
        val wasRinging = isRinging
        val left = until - next.now
        ringLock.hold(left + LOCK_SPARE_MS)
        isRinging = true
        val isCall = isInCall(this)
        waitsForCall = isCall
        val isHeard = if (isCall) sound.vibrateOnly().let { true } else sound.play()
        runtime.variant.onStep(RingPath.WAKE, 4)
        val code =
            when {
                !isHeard -> TraceCode.SOUND_FAILED
                isBackup -> TraceCode.BACKUP_USED
                isCall -> TraceCode.VIBRATE_ONLY
                else -> TraceCode.RANG
            }
        trace(next, attempts, code, isCall)
        val notification = runtime.notices.ringing(next, isUpdate = wasRinging)
        if (!show(RingNotices.RINGING_ID, notification)) SystemLog.add(LogCode.SERVICE_REFUSED)
        // Стъпката е след записа на следата, а той чака реда си.
        runtime.onWork { runtime.variant.onStep(RingPath.WAKE, 6) }
        main.removeCallbacks(attemptEnd)
        main.postDelayed(attemptEnd, left)
    }

    /** Един ред за опит със звук и още един, ако същият опит е бил и в разговор. */
    private fun trace(
        next: Snapshot,
        attempts: List<RingAttempt>,
        code: TraceCode,
        isCall: Boolean,
    ) {
        val debt = afterCall
        val ringing =
            when {
                attempts.isNotEmpty() -> attempts
                debt != null ->
                    next.waiting
                        .filter { it.intake.intakeKey in debt.intakeKeys }
                        .mapNotNull { waiting -> waiting.lastAttempt?.let { RingAttempt(waiting.intake.intakeKey, it, debt.until) } }
                else -> emptyList()
            }
        val new = ringing.filter { traced.add(it.key to isCall) }
        val isGeneral = ringing.isEmpty() && traced.add(null to isCall)
        val actualAt = if (code == TraceCode.SOUND_FAILED) null else runtime.facts.now()
        if (new.isNotEmpty() || isGeneral) runtime.traceRing(next, new, code, actualAt)
    }

    private fun stopRinging(next: Snapshot) {
        sound.stop()
        ringLock.release()
        main.removeCallbacks(attemptEnd)
        val limitAt = next.waiting.filter { it.lastAttempt != null }.maxOfOrNull { it.limitAt }
        waitsForCall = waitsForCall && limitAt != null && isInCall(this)
        if (waitsForCall && limitAt != null) ringLock.hold(limitAt - next.now + LOCK_SPARE_MS)
        if (!isRinging) return
        isRinging = false
        if (!show(RingNotices.WORK_ID, runtime.notices.work())) SystemLog.add(LogCode.SERVICE_REFUSED)
    }

    private fun onCallChanged() {
        val next = runtime.snapshot ?: return
        if (isInCall(this)) {
            if (isRinging) runtime.refresh()
        } else if (waitsForCall) {
            val owed = next.waiting.filter { it.lastAttempt != null }
            val now = runtime.facts.now()
            if (owed.isNotEmpty()) {
                afterCall =
                    AfterCall(owed.map { it.intake.intakeKey }.toSet(), minOf(now + next.attemptMs, owed.maxOf { it.limitAt }))
            }
            runtime.refresh()
        }
    }

    /** „Спри звука“ важи и за звука, който се дължи след разговора. */
    internal fun forgetCall() {
        waitsForCall = false
        afterCall = null
    }

    /** Звукът спира без запис; следващият опит остава. */
    internal fun mute() {
        forgetCall()
        generalUntil = 0
    }

    /** Краят на Dart не спира звука, а краят на звука не спира Dart. */
    internal fun finishIfDone() {
        if (isRinging || waitsForCall || startsInWork > 0 || runtime.dart.isBusy) return
        wakeLock.release()
        // Дошло междувременно ново пускане оставя услугата.
        if (stopSelfResult(lastStartId)) runtime.service = null
    }

    override fun onDestroy() {
        if (runtime.service === this) runtime.service = null
        main.removeCallbacks(attemptEnd)
        audio.removeOnModeChangedListener(callWatcher)
        unregisterReceiver(unlocked)
        sound.stop()
        ringLock.release()
        wakeLock.release()
        stopForeground(STOP_FOREGROUND_REMOVE)
        super.onDestroy()
    }

    private companion object {
        /** До решението и пускането на Dart; той има свой срок. */
        const val WAKE_LOCK_MS = 30_000L
        const val LOCK_SPARE_MS = 10_000L
    }
}
