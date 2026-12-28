package io.github.dselenski.kambanka.ringer

import android.app.Activity
import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.content.res.ColorStateList
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.View
import android.view.WindowManager
import android.widget.Button
import android.widget.TextView
import io.github.dselenski.kambanka.MainActivity
import io.github.dselenski.kambanka.R

/**
 * Напомнянето: прозорец над заключването в своя задача. Състоянието е в
 * [RingerRuntime], затова завъртането не губи нищо.
 */
class RingActivity : Activity() {
    private val runtime by lazy { RingerRuntime.get(this) }
    private val main = Handler(Looper.getMainLooper())
    private val closing = Runnable { close() }
    private val watcher = { render() }
    private var screen: RingScreen? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setShowWhenLocked(true)
        setTurnScreenOn(true)
        setContentView(R.layout.ring)
        view<View>(R.id.ring_taken).setOnClickListener { onTaken() }
        view<View>(R.id.ring_silence).setOnClickListener { onSilence() }
        runtime.watch(watcher)
        // Нов процес още не е чел картата.
        if (runtime.snapshot == null) runtime.refresh() else render()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        render()
    }

    private fun render() {
        val snapshot = runtime.snapshot ?: return
        val before = screen
        val next = RingScreen.of(snapshot, runtime.isRinging, runtime.problem, runtime.takenMedicine)
        screen = next
        // След опит без отговор прозорецът се затваря веднага (BR6.4).
        val isAttemptOver = before is RingScreen.Ringing && next is RingScreen.Silent && !runtime.isJustSilenced
        if (next == null || isAttemptOver) return close()
        show(next)
        val isRinging = next is RingScreen.Ringing || next == RingScreen.General(isRinging = true)
        window.setKeepScreenOn(isRinging)
        val closesItself = next is RingScreen.Taken || next is RingScreen.Silent && runtime.isJustSilenced
        when {
            !closesItself -> main.removeCallbacks(closing)
            before == null || before::class != next::class -> main.postDelayed(closing, CLOSE_AFTER_MS)
        }
    }

    /** Докосването спира отброяването; потвърждението се затваря винаги. */
    override fun onUserInteraction() {
        super.onUserInteraction()
        if (screen is RingScreen.Silent) main.removeCallbacks(closing)
    }

    private fun show(next: RingScreen) {
        val isGeneral = next is RingScreen.General
        val background = getColor(if (isGeneral) R.color.general_background else R.color.ring_background)
        view<View>(R.id.ring_root).setBackgroundColor(background)
        window.setBackgroundDrawableResource(if (isGeneral) R.color.general_background else R.color.ring_background)
        colorMainButton(isGeneral)

        val shown = (next as? RingScreen.Ringing)?.shown ?: (next as? RingScreen.Silent)?.shown
        setText(R.id.ring_title, title(next))
        setText(R.id.ring_medicine, shown?.medicine ?: (next as? RingScreen.Taken)?.medicine)
        view<TextView>(R.id.ring_medicine).contentDescription =
            shown?.let { getString(R.string.ring_spoken, clockText(it.intake.plannedAt), it.medicine) }
        setText(
            R.id.ring_dose,
            if (isGeneral) getString(R.string.general_note) else shown?.dose,
        )
        setText(R.id.ring_message, message(next))
        setText(R.id.ring_silence, getString(R.string.ring_silence).takeIf { hasSilence(next) })
        setText(R.id.ring_taken, mainAction(next))
        view<View>(R.id.ring_taken).isEnabled = !runtime.isSaving
        view<View>(R.id.ring_silence).isEnabled = !runtime.isSaving
    }

    private fun title(next: RingScreen): String =
        getString(
            when (next) {
                is RingScreen.Taken -> R.string.taken_title
                is RingScreen.NotSaved -> R.string.not_saved
                is RingScreen.Silent -> R.string.silent_title
                is RingScreen.Ringing, is RingScreen.General -> R.string.ring_title
            },
        )

    private fun message(next: RingScreen): String? =
        when (next) {
            is RingScreen.Ringing ->
                if (next.ringsAfterSilence) {
                    // Под минута е само в пробите; пише се нагоре.
                    val minutes = ((runtime.snapshot?.silenceMs ?: 0) + MINUTE_MS - 1).div(MINUTE_MS).toInt()
                    resources.getQuantityString(R.plurals.silence_note, minutes, minutes)
                } else {
                    getString(R.string.silence_note_last, clockText(next.shown.limitAt))
                }
            is RingScreen.Silent -> nextRingText(this, next.shown)
            is RingScreen.General -> null
            is RingScreen.Taken -> getString(R.string.taken_note)
            is RingScreen.NotSaved -> if (next.problem.isNoSpace) getString(R.string.not_saved_no_space) else null
        }

    private fun hasSilence(next: RingScreen) = next is RingScreen.Ringing || next == RingScreen.General(isRinging = true)

    private fun mainAction(next: RingScreen): String? =
        when (next) {
            is RingScreen.Ringing, is RingScreen.Silent -> getString(R.string.ring_taken)
            is RingScreen.General -> getString(R.string.ring_unlock)
            is RingScreen.NotSaved -> getString(R.string.retry)
            is RingScreen.Taken -> null
        }

    private fun colorMainButton(isGeneral: Boolean) {
        val button = view<Button>(R.id.ring_taken)
        button.backgroundTintList =
            ColorStateList.valueOf(getColor(if (isGeneral) R.color.general_button else R.color.ring_button))
        button.setTextColor(getColor(if (isGeneral) R.color.general_button_text else R.color.ring_button_text))
    }

    /** Празно поле се маха от екрана и от екранния четец. */
    private fun setText(
        id: Int,
        text: String?,
    ) {
        val view = view<TextView>(id)
        view.visibility = if (text == null) View.GONE else View.VISIBLE
        if (view.text.toString() != text.orEmpty()) view.text = text
    }

    /** Голямото копче: „Взех“, „Отключи“ или „Опитай пак“. */
    private fun onTaken() {
        when (val now = screen) {
            is RingScreen.Ringing -> take(now.shown)
            is RingScreen.Silent -> take(now.shown)
            is RingScreen.General -> unlock()
            is RingScreen.NotSaved -> press(now.problem.action, now.problem.target)
            is RingScreen.Taken, null -> Unit
        }
    }

    private fun take(shown: ShownIntake) = press(PressAction.TAKEN, PressTarget.of(shown))

    private fun onSilence() {
        val snapshot = runtime.snapshot ?: return
        val shown = snapshot.shown ?: return runtime.silenceWithoutMap()
        // „Спри звука“ е за всички чакащи (BR4.5).
        val intakes = snapshot.waiting.map { it.intake }
        press(PressAction.SILENCE, PressTarget(shown.dataSetId, shown.mapVersion, intakes))
    }

    private fun press(
        action: PressAction,
        target: PressTarget,
    ) = runtime.press(action, target, isFromWindow = true)

    /** Стандартното отключване на Android; после идва името или приложението. */
    private fun unlock() {
        val keyguard = getSystemService(KeyguardManager::class.java)
        if (!keyguard.isKeyguardLocked) return afterUnlock()
        keyguard.requestDismissKeyguard(
            this,
            object : KeyguardManager.KeyguardDismissCallback() {
                override fun onDismissSucceeded() = afterUnlock()

                override fun onDismissError() = SystemLog.add(LogCode.UNLOCK_REFUSED)
            },
        )
    }

    private fun afterUnlock() =
        runtime.refresh {
            // Текстовете ги няма и след отключване: остава приложението (BR6.1).
            if (screen is RingScreen.General && runtime.facts.isUnlockedOnce()) {
                startActivity(Intent(this, MainActivity::class.java))
                close()
            }
        }

    private fun close() {
        if (screen !is RingScreen.NotSaved) runtime.closeWindow()
        finishAndRemoveTask()
    }

    override fun onDestroy() {
        main.removeCallbacks(closing)
        runtime.stopWatching(watcher)
        // „Назад“ не минава през close(). Завъртането не е затваряне.
        if (isFinishing) runtime.closeWindow()
        super.onDestroy()
    }

    private fun <T : View> view(id: Int): T = requireViewById(id)

    private fun android.view.Window.setKeepScreenOn(isOn: Boolean) =
        if (isOn) {
            addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        } else {
            clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        }

    internal companion object {
        /** Без докосване след „Спри звука“ и след „Взех“ (BR6.2, BR6.4). */
        private const val CLOSE_AFTER_MS = 10_000L

        fun intent(context: Context): Intent = Intent(context, RingActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    }
}
