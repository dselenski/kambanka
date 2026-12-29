package io.github.dselenski.kambanka.ringer

import android.app.UiAutomation
import android.graphics.Color
import android.graphics.Rect
import io.github.dselenski.kambanka.R
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

/** Прозорецът на напомнянето върху изгасен екран. */
internal class RingWindowTest {
    @get:Rule
    val phone = RingerOnPhone()

    @After
    fun normalLook() {
        phone.shell("settings put system font_scale 1.0")
        phone.shell("cmd uimode night no")
        phone.automation.setRotation(UiAutomation.ROTATION_FREEZE_0)
        phone.automation.setRotation(UiAutomation.ROTATION_UNFREEZE)
    }

    @Test
    fun `звънящото напомняне има всичко и „Спри звука“ го затваря след 10 секунди`() {
        val at = ring()
        phone.see("Време е за лекарство")
        val name = phone.find("Примерол")!!
        assertEquals("${clockText(at)}, Примерол", name.contentDescription.toString())
        phone.see("Не е отговор. Ще звънне пак след 5 минути.")
        assertTrue(phone.find("Взех") != null)

        val before = phone.now()
        phone.tap("Спри звука")
        phone.waitFor("тишина") { !phone.sounds() }
        phone.see("Звукът е спрян.")
        phone.waitFor("час на следващия опит") {
            val next = phone.presses().singleOrNull { it.action == PressAction.SILENCE }?.let { it.pressedAt + 5 * MINUTE_MS }
            next != null && phone.find("Ще звънне пак в ${clockText(next)}.") != null
        }
        phone.waitFor("затваряне") { phone.find("Звукът е спрян.") == null }
        assertTrue("Затвори се рано", phone.now() - before >= 9_000)
        phone.waitFor("известие 7а") { phone.notification(RingNotices.WAITING_ID) != null }
    }

    @Test
    fun `завъртане и двоен текст не крият бутоните`() {
        phone.shell("settings put system font_scale 2.0")
        ring()
        for (rotation in listOf(UiAutomation.ROTATION_FREEZE_0, UiAutomation.ROTATION_FREEZE_90)) {
            phone.automation.setRotation(rotation)
            phone.waitFor("бутоните при завъртане $rotation") { height("Взех") >= 74 && height("Спри звука") >= 48 }
            assertTrue(phone.sounds())
        }
        assertEquals(1, phone.traces().size)
    }

    @Test
    fun `цветовете имат контраст в светъл и тъмен вид`() {
        val pairs =
            listOf(
                R.color.ring_text to R.color.ring_background,
                R.color.ring_button_text to R.color.ring_button,
                R.color.ring_text to R.color.general_background,
                R.color.general_button_text to R.color.general_button,
            )
        for (night in listOf("no", "yes")) {
            phone.shell("cmd uimode night $night")
            // Фонът е различен, затова се вижда, че видът наистина е сменен.
            val expected = Color.parseColor(if (night == "yes") "#17403E" else "#0B6663")
            phone.waitFor("нощен вид $night") { phone.context.getColor(R.color.ring_background) == expected }
            for ((text, background) in pairs) {
                val contrast = contrast(phone.context.getColor(text), phone.context.getColor(background))
                val name = phone.context.resources.getResourceEntryName(background)
                assertTrue("Текст върху $name, нощен вид $night: $contrast", contrast >= 4.5)
            }
        }
    }

    @Test
    fun `отваряне от приложението е без звук и без натискане`() {
        phone.shell("input keyevent KEYCODE_WAKEUP")
        val ring = RingerOnPhone.ring(phone.now() - 3 * MINUTE_MS)
        phone.applyMap(ring)
        val key = org.json.JSONObject().put("intakeKey", ring.intakeKey)
        phone.automation.adoptShellPermissionIdentity()
        try {
            assertEquals("opened", phone.call("openReminder", key).getString("result"))
        } finally {
            phone.automation.dropShellPermissionIdentity()
        }
        phone.see("Звукът е спрян.")
        assertTrue(!phone.sounds() && phone.presses().isEmpty() && phone.traces().isEmpty())
        phone.tap("Взех")
        phone.waitFor("запис") { phone.presses().singleOrNull()?.action == PressAction.TAKEN }
        assertEquals("notWaiting", phone.call("openReminder", key).getString("result"))
        phone.waitFor("затваряне") { phone.find("Звукът е спрян.") == null }
    }

    @Test
    fun `без текстове се вижда само общият екран`() {
        phone.applyMap(RingerOnPhone.ring(phone.now() + 1_000), medicines = emptyMap())
        phone.waitFor("звук") { phone.sounds() }
        phone.see("Отключи, за да видиш и да отговориш.")
        phone.see("Отключи")
        assertNull(phone.find("Взех"))
        phone.tap("Спри звука")
        phone.waitFor("тишина") { !phone.sounds() }
    }

    @Test
    fun `новото звънене сменя потвърждението „Взето“`() {
        phone.applyMap(RingerOnPhone.ring(phone.now() + 3_000, number = 2))
        // Потвърждението стои само при заключен екран, а заключването отвътре
        // не е надеждно. Затова се слага направо. П26 минава през истинското
        // „Взех“ на заключен телефон, но без ново звънене след него.
        val taken = RingerRuntime::class.java.getDeclaredField("takenMedicine").apply { isAccessible = true }
        phone.onMain { taken.set(phone.runtime, "Примерол") }
        phone.waitFor("звук") { phone.sounds() }
        phone.see("Образцин")
        assertTrue(phone.find("Взех") != null)
        assertNull(phone.find("Взето"))
    }

    private fun ring(): Long {
        val at = phone.now() + 1_000
        phone.applyMap(RingerOnPhone.ring(at))
        phone.waitFor("звук") { phone.sounds() }
        phone.see("Примерол")
        return at
    }

    /** Видимата височина в dp или 0, когато го няма на екрана. */
    private fun height(text: String): Int {
        val node = phone.find(text) ?: return 0
        val bounds = Rect().also(node::getBoundsInScreen)
        return Math.round(bounds.height() / phone.context.resources.displayMetrics.density)
    }

    private fun contrast(
        first: Int,
        second: Int,
    ): Double {
        val (dark, light) = listOf(Color.luminance(first), Color.luminance(second)).sorted()
        return (light + 0.05) / (dark + 0.05)
    }
}
