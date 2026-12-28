package io.github.dselenski.kambanka.ringer

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class AutoStartTest {
    private val installed = AutoStart().appOpened(boot = 7, sinceBootMs = HOUR)

    @Test
    fun `след инсталиране настройката се иска само където я има`() {
        assertEquals(PermissionState.UNKNOWN, installed.state(hasSetting = true))
        assertNull(installed.state(hasSetting = false))
    }

    @Test
    fun `рестарт без събуждане се вижда при отваряне на всеки телефон`() {
        val missed = installed.confirmed().appOpened(boot = 8, sinceBootMs = HOUR)
        assertEquals(PermissionState.BLOCKED, missed.state(hasSetting = true))
        assertEquals(PermissionState.BLOCKED, missed.state(hasSetting = false))
        // Закъснялото съобщение от същото пускане не го оправя.
        assertEquals(PermissionState.BLOCKED, missed.started(boot = 8).state(hasSetting = true))
        assertEquals(PermissionState.OK, missed.started(boot = 9).state(hasSetting = true))
    }

    @Test
    fun `събуждането след рестарт е доказателство`() {
        val proven = installed.started(boot = 8).appOpened(boot = 8, sinceBootMs = HOUR)
        assertEquals(PermissionState.OK, proven.state(hasSetting = true))
        assertNull(proven.state(hasSetting = false))
    }

    @Test
    fun `съобщение, дошло заради отварянето, не доказва нищо`() {
        assertEquals(PermissionState.UNKNOWN, installed.started(boot = 7).state(hasSetting = true))
        assertEquals(PermissionState.UNKNOWN, AutoStart().started(boot = 7).appOpened(boot = 7, sinceBootMs = HOUR).state(hasSetting = true))
    }

    @Test
    fun `веднага след рестарта още не се съди`() {
        val early = installed.appOpened(boot = 8, sinceBootMs = 30_000)
        assertEquals(PermissionState.UNKNOWN, early.state(hasSetting = true))
        assertEquals(PermissionState.BLOCKED, early.appOpened(boot = 8, sinceBootMs = HOUR).state(hasSetting = true))
    }

    @Test
    fun `съобщение към вече отворено приложение не доказва нищо`() {
        val proven = installed.started(boot = 8)
        val opened = proven.appOpened(boot = 9, sinceBootMs = 42_000).started(boot = 9)
        assertEquals(PermissionState.UNKNOWN, opened.state(hasSetting = true))
        assertNull(opened.state(hasSetting = false))
        assertEquals(PermissionState.UNKNOWN, opened.appOpened(boot = 9, sinceBootMs = HOUR).state(hasSetting = true))
        assertEquals(PermissionState.OK, opened.confirmed().state(hasSetting = true))
        assertEquals(PermissionState.OK, opened.started(boot = 10).state(hasSetting = true))
    }

    @Test
    fun `потвърдената настройка стига до следващия рестарт`() {
        assertEquals(PermissionState.OK, installed.confirmed().state(hasSetting = true))
    }

    @Test
    fun `настройка има само при някои производители`() {
        assertEquals(true, hasAutoStartSetting("HONOR"))
        assertEquals(false, hasAutoStartSetting("Google"))
        assertEquals(true, hasAutoStartSetting("Xiaomi"))
    }

    private companion object {
        const val HOUR = 60 * MINUTE_MS
    }
}
