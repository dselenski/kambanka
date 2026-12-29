package io.github.dselenski.kambanka.acceptance

import android.Manifest
import android.app.UiAutomation
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.os.Build
import android.os.ParcelFileDescriptor
import android.view.accessibility.AccessibilityNodeInfo
import androidx.test.platform.app.InstrumentationRegistry
import io.github.dselenski.kambanka.ringer.DartHost
import io.github.dselenski.kambanka.ringer.Ringer
import io.github.dselenski.kambanka.ringer.RingerParts
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import java.util.concurrent.CopyOnWriteArrayList

/**
 * П34: Dart нарочно не тръгва, а Ringer звъни, спира и записва сам.
 *
 * Картата се подава направо през [Ringer.call]. Dart е измислен и мълчи. Две лекарства едно след
 * друго: на първото се отговаря, второто стига до границата си, която тук е след 2 минути.
 */
class SilentDartTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context: Context = instrumentation.targetContext
    private val phone: UiAutomation = instrumentation.uiAutomation
    private val wakes = CopyOnWriteArrayList<Map<String, Any?>>()

    @Before
    fun silence() {
        RingerParts.dartHostForTests =
            object : DartHost {
                override fun wake(
                    wakeJson: String,
                    done: (wakeDoneJson: String) -> Unit,
                ) {
                    wakes += node(MiniJson.parse(wakeJson))
                }
            }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            phone.grantRuntimePermission(context.packageName, Manifest.permission.POST_NOTIFICATIONS)
        }
        // На изгасен екран напомнянето идва като прозорец, а не като изскачащо известие.
        shell("input keyevent KEYCODE_SLEEP")
    }

    @After
    fun restore() {
        RingerParts.dartHostForTests = null
        shell("input keyevent KEYCODE_WAKEUP")
    }

    @Test
    fun `П34 без Dart напомнянето звъни и спира и записва`() {
        val ringer = RingerParts.ringer(context)

        val answered = System.currentTimeMillis() + 10_000
        val dataSetId = apply(ringer, "plan-1|2027-01-12|slot-1", answered, minutes = 60)
        waitFor("звук за първия прием", 70_000) { sounds() }
        waitFor("Dart е събуден", 10_000) { wakes.isNotEmpty() }
        waitFor("бутон „Взех“", 20_000) { press("Взех") }
        waitFor("тишина след „Взех“", 5_000) { !sounds() }
        val taken = presses(ringer, dataSetId).single()
        assertEquals("taken", taken["action"])
        assertEquals("plan-1|2027-01-12|slot-1", node(nodes(taken["intakes"]).single())["intakeKey"])
        waitFor("следа wakeTimeout", 80_000) { "wakeTimeout" in traceCodes(ringer) }

        val missed = System.currentTimeMillis() + 10_000
        apply(ringer, "plan-1|2027-01-13|slot-1", missed, minutes = 2)
        waitFor("звук за втория прием", 70_000) { sounds() }
        waitFor("тишина на границата", missed + 125_000 - System.currentTimeMillis()) { !sounds() }
        waitFor("записано „няма отговор“", 20_000) { presses(ringer, dataSetId).isNotEmpty() }
        val limit = presses(ringer, dataSetId).single()
        assertEquals("noAnswer", limit["action"])
        assertEquals("system", limit["source"])
        assertTrue(
            "„няма отговор“ е записано преди границата",
            limit["pressedAt"] as Long >= missed + 120_000,
        )
        assertTrue("Няма следа rang", traceCodes(ringer).count { it == "rang" } >= 2)
    }

    /** Подава карта с един прием в [at] и връща номера на базата. */
    private fun apply(
        ringer: Ringer,
        intakeKey: String,
        at: Long,
        minutes: Int,
    ): String {
        val state = call(ringer, "ringerState", emptyMap())
        val dataSetId = state["acceptedDataSetId"] as String? ?: "data-set-1"
        val version = state["acceptedMapVersion"] as Long + 1
        val day = 24 * 60 * 60 * 1000L
        val answer =
            call(
                ringer,
                "applyMap",
                mapOf(
                    "ringMap" to
                        mapOf(
                            "formatVersion" to 1,
                            "dataSetId" to dataSetId,
                            "mapVersion" to version,
                            "lastPressNumber" to state["lastPressNumber"],
                            "createdAt" to System.currentTimeMillis(),
                            "coversUntil" to System.currentTimeMillis() + 30 * day,
                            "hideNames" to false,
                            "ringModes" to
                                listOf(
                                    mapOf(
                                        "medicineId" to "medicine-1",
                                        "mode" to "intermittent",
                                        "durationMinutes" to minutes,
                                    ),
                                ),
                            "timing" to
                                mapOf(
                                    "attemptSeconds" to 120,
                                    "retrySeconds" to 600,
                                    "afterSilenceSeconds" to 300,
                                    "snoozeMarginMinutes" to 10,
                                ),
                            "rings" to
                                listOf(
                                    mapOf(
                                        "intakeKey" to intakeKey,
                                        "slotId" to "slot-1",
                                        "planVersionId" to "version-1",
                                        "personId" to "person-1",
                                        "medicineId" to "medicine-1",
                                        "plannedAt" to at,
                                        "at" to at,
                                        "windowStart" to at,
                                        "attemptsFrom" to at,
                                        "countFrom" to at,
                                        "nextIntakeAt" to at + day,
                                    ),
                                ),
                            "followRules" to emptyList<Any>(),
                            "soundChecks" to emptyList<Any>(),
                        ),
                    "ringTexts" to
                        mapOf(
                            "formatVersion" to 1,
                            "dataSetId" to dataSetId,
                            "mapVersion" to version,
                            "people" to emptyList<Any>(),
                            "medicines" to listOf(mapOf("medicineId" to "medicine-1", "name" to "Примерол")),
                            "doses" to emptyList<Any>(),
                            "notes" to emptyList<Any>(),
                        ),
                ),
            )
        assertEquals("accepted", answer["result"])
        return dataSetId
    }

    private fun call(
        ringer: Ringer,
        method: String,
        arguments: Map<String, Any?>,
    ): Map<String, Any?> = node(MiniJson.parse(ringer.call(method, MiniJson.write(arguments))))

    /** Натисканията, които приетата карта още не е погълнала. */
    private fun presses(
        ringer: Ringer,
        dataSetId: String,
    ): List<Map<String, Any?>> =
        nodes(call(ringer, "readPresses", mapOf("dataSetId" to dataSetId, "after" to 0))["presses"])

    private fun traceCodes(ringer: Ringer): List<Any?> =
        nodes(call(ringer, "readTraces", mapOf("after" to 0))["traces"]).map { it["code"] }

    private fun sounds(): Boolean =
        context
            .getSystemService(AudioManager::class.java)
            .activePlaybackConfigurations
            .any { it.audioAttributes.usage == AudioAttributes.USAGE_ALARM }

    private fun press(text: String): Boolean {
        fun find(node: AccessibilityNodeInfo?): AccessibilityNodeInfo? {
            if (node == null) return null
            if (node.text?.toString() == text || node.contentDescription?.toString() == text) return node
            return (0 until node.childCount).firstNotNullOfOrNull { find(node.getChild(it)) }
        }

        var target = find(phone.rootInActiveWindow)
        while (target != null && !target.isClickable) target = target.parent
        return target?.performAction(AccessibilityNodeInfo.ACTION_CLICK) == true
    }

    private fun waitFor(
        what: String,
        withinMs: Long,
        check: () -> Boolean,
    ) {
        val end = System.currentTimeMillis() + withinMs
        while (!check()) {
            assertTrue("$what: не се случи навреме", System.currentTimeMillis() < end)
            Thread.sleep(250)
        }
    }

    private fun shell(command: String) {
        ParcelFileDescriptor.AutoCloseInputStream(phone.executeShellCommand(command)).use { it.readBytes() }
    }
}
