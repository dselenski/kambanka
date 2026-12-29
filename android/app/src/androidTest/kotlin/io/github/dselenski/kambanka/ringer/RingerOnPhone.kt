package io.github.dselenski.kambanka.ringer

import android.Manifest
import android.app.AlarmManager
import android.app.NotificationManager
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.os.Build
import android.os.ParcelFileDescriptor
import android.service.notification.StatusBarNotification
import android.view.accessibility.AccessibilityNodeInfo
import androidx.test.platform.app.InstrumentationRegistry
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.rules.ExternalResource
import java.time.LocalDate
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * Истинският Ringer на телефона с измислен Dart. Всеки тест започва и свършва
 * с празна карта, без звук и без известия.
 */
internal class RingerOnPhone : ExternalResource() {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    val context: Context = instrumentation.targetContext
    val automation = instrumentation.uiAutomation
    val runtime get() = RingerRuntime.get(context)
    val dart = FakeDart()

    override fun before() {
        day = day.plusDays(1)
        RingerParts.dartHostForTests = dart
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            automation.grantRuntimePermission(context.packageName, Manifest.permission.POST_NOTIFICATIONS)
        }
        // Без мрежа: съобщение до услугите на Google светва екрана, а при
        // светнал отключен телефон Android дава известие вместо прозорец.
        // Истинският телефон остава с мрежата си.
        if (Build.HARDWARE == "ranchu") {
            shell("svc wifi disable")
            shell("svc data disable")
        }
        shell("input keyevent KEYCODE_SLEEP")
        // Чисто нов телефон мълчи за всички известия до края на първоначалната
        // настройка, а емулаторът няма такава. Само смяна на забраната го включва.
        shell("cmd statusbar send-disable-flag notification-alerts")
        shell("cmd statusbar send-disable-flag")
        clear()
    }

    override fun after() {
        clear()
        RingerParts.dartHostForTests = null
        shell("input keyevent KEYCODE_WAKEUP")
    }

    private fun clear() {
        dart.result = "done"
        dart.answer()
        if (call("ringerState").getInt("acceptedMapVersion") > 0) applyMap()
        // Мълчащ Dart от предишен тест стои до края на своите 60 секунди.
        waitFor("тишина и край на услугата", withinMs = 75_000) { !sounds() && onMain { runtime.service == null && !runtime.dart.isBusy } }
        runtime.core.startWake()?.let { runtime.core.finishWake(it.wakeId) }
        runtime.core.traces(after = 0).lastOrNull()?.let { runtime.core.dropTraces(it.ringTraceId) }
        dart.wakes.clear()
        dart.result = "done"
    }

    fun call(
        method: String,
        arguments: JSONObject = JSONObject(),
    ) = JSONObject(runtime.ringer.call(method, arguments.toString()))

    /** Подава карта с тези приеми. Имената са „Примерол“ и „Образцин“. */
    fun applyMap(
        vararg rings: Ring,
        medicines: Map<String, String> = mapOf("medicine-1" to "Примерол", "medicine-2" to "Образцин"),
        attemptSeconds: Int = 120,
        retrySeconds: Int = 600,
    ) {
        val state = call("ringerState")
        val dataSetId = state.optString("acceptedDataSetId").takeIf { it.startsWith("data") } ?: "data-set-1"
        val head =
            { JSONObject().put("formatVersion", 1).put("dataSetId", dataSetId).put("mapVersion", state.getInt("acceptedMapVersion") + 1) }
        val map =
            head()
                .put("lastPressNumber", state.getInt("lastPressNumber"))
                .put("createdAt", now())
                .put("coversUntil", now() + 30 * DAY_MS)
                .put("ringModes", JSONArray(MEDICINES.map { JSONObject().put("medicineId", it).put("durationMinutes", 60) }))
                .put(
                    "timing",
                    JSONObject().put("attemptSeconds", attemptSeconds).put("retrySeconds", retrySeconds).put("afterSilenceSeconds", 300),
                )
                .put("rings", JSONArray(rings.map(::json)))
        val names = medicines.map { (id, name) -> JSONObject().put("medicineId", id).put("name", name) }
        val texts = head().put("medicines", JSONArray(names)).put("doses", JSONArray())
        val answer = call("applyMap", JSONObject().put("ringMap", map).put("ringTexts", texts))
        assertEquals("accepted", answer.getString("result"))
        settle()
    }

    private fun json(ring: Ring) =
        JSONObject()
            .put("intakeKey", ring.intakeKey)
            .put("planVersionId", ring.planVersionId)
            .put("personId", ring.personId)
            .put("medicineId", ring.medicineId)
            .put("plannedAt", ring.plannedAt)
            .put("at", ring.at)
            .put("windowStart", ring.windowStart)
            .put("attemptsFrom", ring.attemptsFrom)
            .put("countFrom", ring.countFrom)
            .put("nextIntakeAt", ring.nextIntakeAt)

    /** Изчаква работата, която вече е на опашка при Ringer. */
    fun settle() =
        repeat(3) {
            val latch = CountDownLatch(1)
            onMain { runtime.onWork { runtime.onMain(latch::countDown) } }
            assertTrue(latch.await(20, TimeUnit.SECONDS))
        }

    fun <T> onMain(action: () -> T): T {
        var result: Result<T>? = null
        instrumentation.runOnMainSync { result = runCatching(action) }
        return result!!.getOrThrow()
    }

    fun now() = System.currentTimeMillis()

    fun nextAlarm(): Long? = context.getSystemService(AlarmManager::class.java).nextAlarmClock?.triggerTime

    fun sounds(): Boolean =
        context
            .getSystemService(AudioManager::class.java)
            .activePlaybackConfigurations
            .any { it.audioAttributes.usage == AudioAttributes.USAGE_ALARM }

    fun vibrates(): Boolean =
        shell("dumpsys vibrator_manager")
            .lines()
            .dropWhile { !Regex("\\s*m?CurrentVibration:.*").matches(it) }
            .drop(1)
            .take(12)
            .let { lines -> lines.firstOrNull()?.trim() != "null" && lines.any { "ALARM" in it } }

    fun traces(): List<RingTrace> = runtime.core.traces(after = 0)

    fun presses(): List<RingPress> = runtime.core.presses("data-set-1", after = 0)

    fun notification(id: Int): StatusBarNotification? =
        context.getSystemService(NotificationManager::class.java).activeNotifications.firstOrNull { it.id == id }

    fun see(text: String) = waitFor("на екрана „$text“") { find(text) != null }

    fun find(text: String): AccessibilityNodeInfo? = find(automation.rootInActiveWindow, text)

    private fun find(
        node: AccessibilityNodeInfo?,
        text: String,
    ): AccessibilityNodeInfo? {
        if (node == null || node.isVisibleToUser && node.text?.toString() == text) return node
        return (0 until node.childCount).firstNotNullOfOrNull { find(node.getChild(it), text) }
    }

    fun tap(text: String) {
        see(text)
        assertTrue("„$text“ не приема докосване", find(text)?.performAction(AccessibilityNodeInfo.ACTION_CLICK) == true)
    }

    fun waitFor(
        what: String,
        withinMs: Long = 20_000,
        check: () -> Boolean,
    ) {
        val end = now() + withinMs
        while (!check()) {
            assertTrue("$what: не се случи навреме", now() < end)
            Thread.sleep(100)
        }
    }

    fun shell(command: String): String =
        ParcelFileDescriptor.AutoCloseInputStream(automation.executeShellCommand(command)).use { it.readBytes().decodeToString() }

    companion object {
        const val DAY_MS = 24 * 60 * MINUTE_MS
        private val MEDICINES = listOf("medicine-1", "medicine-2")

        /** Всеки тест е в свой ден: отговорен прием не се връща с друга карта. */
        private var day = LocalDate.of(2027, 1, 12)

        fun ring(
            at: Long,
            number: Int = 1,
            attemptsFrom: Long = at,
            nextIntakeAt: Long? = null,
        ) = Ring(
            intakeKey = "plan-$number|$day|slot-$number",
            slotId = null,
            planVersionId = "version-$number",
            personId = "person-1",
            medicineId = "medicine-$number",
            plannedAt = at,
            at = at,
            windowStart = at,
            attemptsFrom = attemptsFrom,
            countFrom = at,
            nextIntakeAt = nextIntakeAt,
        )
    }
}

/** Dart, който отговаря веднага с [result], а при null мълчи до [answer]. */
internal class FakeDart : DartHost {
    val wakes = CopyOnWriteArrayList<JSONObject>()
    private val waiting = CopyOnWriteArrayList<() -> Unit>()
    var result: String? = "done"
    val reasons get() = wakes.flatMap { wake -> wake.getJSONArray("reasons").let { list -> List(list.length(), list::getString) } }

    fun answer() {
        waiting.forEach { it() }
        waiting.clear()
    }

    override fun wake(
        wakeJson: String,
        done: (wakeDoneJson: String) -> Unit,
    ) {
        val wake = JSONObject(wakeJson)
        wakes += wake
        val finish = { result: String -> done(JSONObject().put("wakeId", wake.getLong("wakeId")).put("result", result).toString()) }
        val now = result
        if (now == null) waiting.add { finish("done") } else finish(now)
    }
}
