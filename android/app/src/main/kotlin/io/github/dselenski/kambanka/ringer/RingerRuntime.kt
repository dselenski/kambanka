package io.github.dselenski.kambanka.ringer

import android.app.ForegroundServiceStartNotAllowedException
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import java.io.File
import java.io.IOException
import java.util.concurrent.Executors

/** Защо натискането не се е записало (Т19). */
internal data class PressProblem(
    val action: PressAction,
    val target: PressTarget,
    val isNoSpace: Boolean,
)

/**
 * Ringer в работещото приложение: един за процеса. Свързва логиката с точния
 * час, услугата, прозореца, известията и Dart.
 *
 * Полетата се пипат само от главната нишка, а дискът само от [work].
 */
internal class RingerRuntime private constructor(
    private val context: Context,
) : PhoneActions {
    private val alarms = RingAlarms(context)
    private val main = Handler(Looper.getMainLooper())
    private val work = Executors.newSingleThreadExecutor()
    private val pressLock = Awake(context, "press")

    /**
     * Android държи телефона буден само докато приемникът работи. Това го държи
     * оттам до услугата, която има свое задържане.
     */
    private val serviceLock = Awake(context, "service")
    val isHeldForService: Boolean get() = serviceLock.isHeld
    private val autoStart = AutoStartMemory(context)
    val facts = PhoneFacts(context, alarms, autoStart)
    private val openDisk = FileDisk({ folder(context.createDeviceProtectedStorageContext()) }, ::syncFolder)
    private val lockedDisk = FileDisk({ folder(context) }, ::syncFolder)

    /** null преди първото отключване. */
    private val guardedDisk = { lockedDisk.takeIf { facts.isUnlockedOnce() } }
    val core = RingerCore(RingerStore(openDisk, guardedDisk, JsonCodec, SystemLog), JsonCodec, facts, SystemLog)
    val variant = createVariant(openDisk, guardedDisk, facts)
    val ringer: Ringer = RingerCalls(core, this, variant)
    val notices = RingNotices(context)
    val dart = DartWaker(context, this)

    /** Услугата, докато работи. */
    var service: RingService? = null

    /** Последното решение; null, докато процесът още не е чел картата. */
    var snapshot: Snapshot? = null
        private set
    var problem: PressProblem? = null
        private set

    /** Току-що взетото лекарство, докато стои потвърждението (5а). */
    var takenMedicine: String? = null
        private set
    var isSaving = false
        private set

    /** Последното действие е „Спри звука“ и още не е звънило пак. */
    var isJustSilenced = false
        private set

    /** Опитите, които вече са звънили, и онези, чийто звук е спрян без запис. */
    private val handled = mutableSetOf<RingKey>()
    private val muted = mutableSetOf<RingKey>()
    private val watchers = mutableSetOf<() -> Unit>()

    val isRinging: Boolean get() = service?.isRinging ?: (facts.now() < aloneUntil)

    /** Докога звъни известието, защото услуга не може да има. */
    private var aloneUntil = 0L

    /** Вибрацията без услуга: в разговор Android спира тази на известията (BR4.7). */
    private val aloneVibration = RingSound(context)
    private val aloneEnd =
        Runnable {
            aloneVibration.stop()
            refresh()
        }

    fun onMain(action: () -> Unit) {
        main.post(action)
    }

    fun onWork(action: () -> Unit) = work.execute(action)

    /** Прозорецът следи промените, докато е отворен. */
    fun watch(watcher: () -> Unit) {
        watchers += watcher
    }

    fun stopWatching(watcher: () -> Unit) {
        watchers -= watcher
    }

    // Събуждане: осемте стъпки от reliability-design.md.

    /**
     * Дошло е насроченото за [plannedAt]. Стъпки 1 и 2, а останалите са в
     * услугата.
     */
    fun onAlarm(
        isBackup: Boolean,
        plannedAt: Long,
        finished: () -> Unit,
    ) {
        serviceLock.hold(SERVICE_LOCK_MS)
        problem = null
        if (core.hasMap()) alarms.schedule(WakePlan.backup(facts.now()), isBackup = true)
        variant.onStep(RingPath.WAKE, 1)
        onWork { core.catchUp(plannedAt) }
        if (alarms.canBeExact() && startService(isBackup)) {
            finished()
        } else {
            ringWithoutService(isBackup) {
                serviceLock.release()
                finished()
            }
        }
    }

    /** Услугата вече държи телефона буден сама. */
    fun serviceStarted() = serviceLock.release()

    private fun startService(isBackup: Boolean): Boolean =
        try {
            context.startForegroundService(
                Intent(context, RingService::class.java).putExtra(RingReceiver.EXTRA_BACKUP, isBackup),
            )
            true
        } catch (_: ForegroundServiceStartNotAllowedException) {
            serviceRefused()
            false
        }

    fun serviceRefused() {
        SystemLog.add(LogCode.SERVICE_REFUSED)
        onWork { core.trace(TraceCode.WAKE_FAILED) }
    }

    /** Стъпки 3 до 8 в работещата услуга. */
    fun wakeInService(
        isBackup: Boolean,
        finished: () -> Unit,
    ) = decide(isWake = true) { next ->
        variant.onStep(RingPath.WAKE, 3)
        apply(next, isWake = true, isBackup = isBackup)
        schedule(WakePlan.next(next)) {
            variant.onStep(RingPath.WAKE, 7)
            dart.start()
            finished()
        }
    }

    /** Същото без услуга: звъни известието, а Dart идва със задача (BR4.12). */
    fun ringWithoutService(
        isBackup: Boolean,
        finished: () -> Unit,
    ) = decide(isWake = true) { next ->
        val attempts = next.attempts.filter { it.key !in handled }
        if (attempts.isNotEmpty() || next.map == StoredMap.Unreadable) {
            val left = (attempts.maxOfOrNull { it.endsAt } ?: (next.now + next.attemptMs)) - next.now
            aloneUntil = next.now + left
            main.removeCallbacks(aloneEnd)
            main.postDelayed(aloneEnd, left)
            val isInCall = isInCall(context)
            val isShown = notices.ringAlone(next, left, isInCall)
            if (isShown && isInCall) aloneVibration.vibrateOnly() else aloneVibration.stop()
            val code =
                when {
                    !isShown -> TraceCode.NOT_SHOWN
                    isBackup -> TraceCode.BACKUP_USED
                    else -> TraceCode.NOTIFICATION_ONLY
                }
            traceRing(next, attempts, code, actualAt = if (isShown) facts.now() else null)
        }
        apply(next)
        schedule(WakePlan.next(next)) {
            startDartJob()
            finished()
        }
    }

    /** Чете, решава и записва причините за Dart; [then] е на главната нишка. */
    private fun decide(
        isWake: Boolean = false,
        isAfterBoot: Boolean = false,
        then: (Snapshot) -> Unit,
    ) = onWork {
        val startedAt = facts.elapsedMs()
        val next = core.snapshot(isAfterBoot)
        if (isWake) variant.onTime(RingTime.MAP_READ, facts.elapsedMs() - startedAt)
        if (next.hasMissed) core.addReason(WakeReason.LIMIT)
        if (isWake && next.attempts.isNotEmpty()) core.addReason(WakeReason.RING)
        if (isWake && next.map == StoredMap.Unreadable) core.addReason(WakeReason.MAP_MISSING)
        onMain { then(next) }
    }

    private fun schedule(
        at: Long?,
        then: () -> Unit = {},
    ) = onWork {
        alarms.schedule(at)
        onMain(then)
    }

    /** Решава наново и показва решеното, без ново звънене извън опит. */
    fun refresh(then: () -> Unit = {}) =
        decide { next ->
            apply(next)
            schedule(WakePlan.next(next, isNeededSoon = hasUnrung(next)), then)
        }

    /** Опит тече, а никой не е звънил: приемът е дошъл с нова карта. */
    private fun hasUnrung(next: Snapshot) = service == null && next.attempts.any { it.key !in handled }

    private fun apply(
        next: Snapshot,
        isWake: Boolean = false,
        isBackup: Boolean = false,
    ) {
        snapshot = next
        val current = next.attempts.map { it.key }.toSet()
        handled.retainAll(current)
        muted.retainAll(current)
        service?.apply(next, muted, isWake, isBackup)
        if (service != null || next.map != StoredMap.Unreadable && current.all { it in muted }) {
            stopRingingAlone()
        }
        // Новото звънене идва пред всяко потвърждение (BR6.4).
        if (isRinging) {
            isJustSilenced = false
            takenMedicine = null
        }
        showWaiting()
        watchers.toList().forEach { it() }
    }

    private fun stopRingingAlone() {
        aloneUntil = 0
        main.removeCallbacks(aloneEnd)
        aloneVibration.stop()
        notices.stopRingingAlone()
    }

    private fun showWaiting() {
        val shown = snapshot?.shown
        // Докато звъни услугата, бутоните са в нейното известие.
        if (shown == null || service?.isRinging == true) notices.hideWaiting() else notices.showWaiting(shown, problem)
    }

    /** Следи за всички приеми, които звънят. Моментът е след тръгването на звука. */
    fun traceRing(
        next: Snapshot,
        attempts: List<RingAttempt>,
        code: TraceCode,
        actualAt: Long?,
    ) {
        handled += attempts.map { it.key }
        val intakes = next.waiting.associateBy { it.intake.intakeKey }
        onWork {
            for (attempt in attempts) core.trace(code, intakes[attempt.intakeKey]?.intake, attempt.attempt, actualAt)
            // Общият екран звъни без прием: картата не се чете.
            if (attempts.isEmpty()) core.trace(code, intake = null, attempt = null, actualAt = actualAt)
            variant.onStep(RingPath.WAKE, 5)
        }
    }

    // Съобщенията на системата.

    fun onSystem(
        event: SystemEvent,
        finished: () -> Unit,
    ) = onWork {
        if (event == SystemEvent.STARTED || event == SystemEvent.UNLOCKED) autoStart.change { started(facts.bootCount()) }
        if (!core.hasMap()) {
            finished()
            return@onWork
        }
        // След рестарт Android няма нищо насрочено: резервното е първо (BR4.9).
        if (event == SystemEvent.STARTED) alarms.schedule(WakePlan.backup(facts.now()), isBackup = true)
        if (event.ringsNow) core.markRingNow()
        if (event == SystemEvent.UNLOCKED) core.gatherReasons() else event.reason?.let(core::addReason)
        decide(isAfterBoot = event == SystemEvent.STARTED || event == SystemEvent.UNLOCKED) { next ->
            apply(next)
            val needsRing = next.waiting.isNotEmpty() || next.map == StoredMap.Unreadable
            wakeDart(needsRing, next, finished = finished)
        }
    }

    /** Dart трябва да поработи заради [reason], и когато още няма нито едно име. */
    fun wakeDartFor(
        reason: String,
        finished: () -> Unit,
    ) = onWork {
        core.addReason(reason)
        decide { next ->
            apply(next)
            wakeDart(needsRing = false, next, finished = finished)
        }
    }

    /**
     * Дава причините на Dart: веднага, когато услугата или екранът работят,
     * иначе с точен час „сега“, а без право на точен час със задача.
     */
    private fun wakeDart(
        needsRing: Boolean,
        next: Snapshot,
        scheduled: () -> Unit = {},
        finished: () -> Unit,
    ) {
        val canRunNow = service != null || dart.hasScreen
        val canRun = facts.isUnlockedOnce()
        val byAlarm = canRun && !canRunNow && alarms.canBeExact()
        onWork {
            val isForDart = byAlarm && core.hasReasons()
            alarms.schedule(
                WakePlan.next(next, isNeededSoon = needsRing || isForDart)
                    // И без карта Dart идва с точен час.
                    ?: if (isForDart) WakePlan.soon(next.now) else null,
            )
            onMain {
                scheduled()
                if (canRun && canRunNow) dart.start()
                if (canRun && !canRunNow && !byAlarm) startDartJob()
                finished()
            }
        }
    }

    private fun startDartJob() {
        if (!facts.isUnlockedOnce()) return
        onWork { if (core.hasReasons()) DartJobService.schedule(context) }
    }

    // Натискане: петте стъпки от reliability-design.md.

    /** „Взех“ или „Спри звука“ от прозореца или известието. */
    fun press(
        action: PressAction,
        target: PressTarget,
        isFromWindow: Boolean = false,
        finished: () -> Unit = {},
    ) {
        if (isSaving) return finished()
        isSaving = true
        pressLock.hold(PRESS_LOCK_MS)
        val pressedAt = facts.now()
        var isLate = false
        val late =
            Runnable {
                isLate = true
                onWork { core.trace(TraceCode.PRESS_FAILED) }
                notSaved(PressProblem(action, target, isNoSpace = false))
            }
        main.postDelayed(late, SAVE_LIMIT_MS)
        watchers.toList().forEach { it() }
        onWork {
            val startedAt = facts.elapsedMs()
            val result = core.press(action, target.intakes, target.dataSetId, target.mapVersion, pressedAt)
            if (result is PressResult.Saved) {
                variant.onTime(RingTime.PRESS_SAVED, facts.elapsedMs() - startedAt)
                variant.onStep(RingPath.PRESS, 1)
            }
            onMain {
                main.removeCallbacks(late)
                if (result is PressResult.NotSaved) {
                    if (!isLate) onWork { core.trace(TraceCode.PRESS_FAILED) }
                    notSaved(PressProblem(action, target, result.isNoSpace), finished)
                } else {
                    saved(action, isFromWindow, finished)
                }
            }
        }
    }

    private fun saved(
        action: PressAction,
        isFromWindow: Boolean,
        finished: () -> Unit,
    ) {
        isSaving = false
        problem = null
        isJustSilenced = action == PressAction.SILENCE
        if (isJustSilenced) service?.forgetCall()
        val medicine = snapshot?.shown?.medicine
        onWork { core.addReason(WakeReason.PRESS) }
        decide { next ->
            // Потвърждението идва само след последния чакащ (BR4.8). При бавен
            // диск прозорецът може вече да е затворен; тогава няма къде да се
            // покаже и не бива да дочака следващото напомняне.
            val isShown = isFromWindow && watchers.isNotEmpty()
            takenMedicine = medicine.takeIf { action == PressAction.TAKEN && isShown && next.waiting.isEmpty() && facts.isLocked() }
            apply(next)
            variant.onStep(RingPath.PRESS, 2)
            // Екранът вече е сменен от apply, затова 3 и 4 са една след друга.
            val scheduled = {
                variant.onStep(RingPath.PRESS, 3)
                variant.onStep(RingPath.PRESS, 4)
            }
            wakeDart(needsRing = false, next, scheduled) {
                pressLock.release()
                finished()
            }
        }
    }

    /** Звукът спира, приемът чака, а насроченото остава (BR5.2). */
    private fun notSaved(
        problem: PressProblem,
        finished: () -> Unit = {},
    ) {
        isSaving = false
        this.problem = problem

        fun show(next: Snapshot) {
            muted += next.attempts.map { it.key }
            service?.mute()
            apply(next)
            finished()
        }
        // Бутон на старо известие може да е пуснал нов процес, който още не е
        // чел картата. И тогава човекът вижда, че не се е записало.
        snapshot?.let(::show) ?: decide { next -> if (this.problem === problem) show(next) else finished() }
    }

    /** „Спри звука“, когато картата не се чете: няма какво да се запише. */
    fun silenceWithoutMap() {
        service?.mute()
        stopRingingAlone()
        snapshot?.let(::apply)
    }

    /** Прозорецът с потвърждението или с грешката е затворен. */
    fun closeWindow() {
        takenMedicine = null
        isJustSilenced = false
    }

    // К4: какво иска Dart от телефона. Идва от нишката на извикванията.

    override fun currentZone(): String = facts.zone()

    /** Питат само екраните, докато се виждат: при отваряне може още да е било рано да се съди. */
    override fun permissions(): Map<PermissionKind, PermissionState> {
        appOpened()
        return facts.permissions()
    }

    override fun openSetting(kind: PermissionKind): Boolean = settingScreens(context, kind).any(::open)

    override fun confirmAutoStart() = autoStart.change { confirmed() }

    override fun autoStartGuide(): AutoStartGuide = autoStartGuide(context)

    /** Човек отваря приложението: вижда се дали телефонът го е пуснал след рестарта. */
    fun appOpened() = autoStart.change { appOpened(facts.bootCount(), facts.elapsedMs()) }

    override fun openReminder(): Boolean = open(RingActivity.intent(context))

    private fun open(intent: Intent): Boolean =
        try {
            context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            true
        } catch (_: ActivityNotFoundException) {
            false.also { SystemLog.add(LogCode.SETTING_REFUSED) }
        } catch (_: SecurityException) {
            false.also { SystemLog.add(LogCode.SETTING_REFUSED) }
        }

    override fun showMissed(
        title: String,
        body: String,
    ) = notices.showMissed(title, body)

    override fun hideMissed() = notices.hideMissed()

    override fun ringsChanged() {
        onMain { refresh() }
    }

    private fun folder(storage: Context) = File(storage.filesDir, "ringer").apply { mkdirs() }

    companion object {
        /** Толкова се чака потвърждението от диска (BR5.2). */
        private const val SAVE_LIMIT_MS = 2000L
        private const val PRESS_LOCK_MS = 10_000L
        private const val SERVICE_LOCK_MS = 10_000L

        @Volatile
        private var instance: RingerRuntime? = null

        fun get(context: Context): RingerRuntime =
            instance ?: synchronized(this) {
                instance ?: RingerRuntime(context.applicationContext).also { instance = it }
            }

        /** Смяната на име е сигурна чак когато и папката е на диска. */
        private fun syncFolder(folder: File) {
            try {
                val descriptor = Os.open(folder.path, OsConstants.O_RDONLY, 0)
                try {
                    Os.fsync(descriptor)
                } finally {
                    Os.close(descriptor)
                }
            } catch (failure: ErrnoException) {
                throw IOException(failure)
            }
        }
    }
}

/** Един опит на един прием. */
internal typealias RingKey = Pair<String, Int>

internal val RingAttempt.key: RingKey get() = intakeKey to attempt
