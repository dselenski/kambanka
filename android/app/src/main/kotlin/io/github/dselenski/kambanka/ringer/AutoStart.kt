package io.github.dselenski.kambanka.ringer

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build

/** Толкова след пускането на телефона съобщението за него вече трябва да е дошло. */
private const val BOOT_NEWS_MS = 2 * MINUTE_MS

/**
 * Дали телефонът пуска приложението след рестарт.
 *
 * Android не казва дали производителят го спира. Знае се само дали съобщението
 * за пускането е дошло, преди човек да отвори приложението.
 */
internal data class AutoStart(
    /** Последното пускане на телефона, за което приложението знае. */
    val seenBoot: Int? = null,
    /** Пускането, при което човек е отворил приложението преди съобщението. */
    val openedBoot: Int? = null,
    val isProven: Boolean = false,
    val isMissed: Boolean = false,
    /** Човекът е казал, че я е включил; друг начин да се разбере няма. */
    val isConfirmed: Boolean = false,
) {
    /**
     * Дошло е съобщението за пускане номер [boot].
     *
     * Доказва нещо само за пускане, което приложението още не е виждало: след
     * „Force stop“ Android праща същото съобщение, когато човек отвори
     * приложението, а преди първото отваряне няма с какво да се сравни.
     * Вече отворено приложение получава съобщението и когато телефонът не би го
     * пуснал. Тогава не се знае нищо и човек пак се пита за настройката.
     */
    fun started(boot: Int): AutoStart =
        when {
            seenBoot == null || boot <= seenBoot -> this
            boot == openedBoot -> AutoStart(seenBoot = boot)
            else -> copy(seenBoot = boot, isProven = true, isMissed = false)
        }

    /** Човек отваря приложението, [sinceBootMs] след пускане номер [boot]. */
    fun appOpened(
        boot: Int,
        sinceBootMs: Long,
    ): AutoStart =
        when {
            seenBoot == null -> copy(seenBoot = boot)
            boot == seenBoot -> this
            sinceBootMs < BOOT_NEWS_MS -> copy(openedBoot = boot)
            else -> AutoStart(seenBoot = boot, isMissed = true)
        }

    fun confirmed(): AutoStart = copy(isMissed = false, isConfirmed = true)

    /** null, когато няма какво да се иска от човека. */
    fun state(hasSetting: Boolean): PermissionState? =
        when {
            isMissed -> PermissionState.BLOCKED
            !hasSetting -> null
            isProven || isConfirmed -> PermissionState.OK
            else -> PermissionState.UNKNOWN
        }
}

/** Помни [AutoStart] и преди първото отключване. */
internal class AutoStartMemory(
    context: Context,
) {
    private val saved = context.createDeviceProtectedStorageContext().getSharedPreferences("background-start", Context.MODE_PRIVATE)

    @Synchronized
    fun read(): AutoStart =
        AutoStart(
            seenBoot = saved.getInt("seenBoot", -1).takeIf { it >= 0 },
            openedBoot = saved.getInt("openedBoot", -1).takeIf { it >= 0 },
            isProven = saved.getBoolean("isProven", false),
            isMissed = saved.getBoolean("isMissed", false),
            isConfirmed = saved.getBoolean("isConfirmed", false),
        )

    @Synchronized
    fun change(next: AutoStart.() -> AutoStart) {
        val before = read()
        val after = before.next()
        if (after == before) return
        saved
            .edit()
            .putInt("seenBoot", after.seenBoot ?: -1)
            .putInt("openedBoot", after.openedBoot ?: -1)
            .putBoolean("isProven", after.isProven)
            .putBoolean("isMissed", after.isMissed)
            .putBoolean("isConfirmed", after.isConfirmed)
            .apply()
    }
}

/** Как се стига до настройката. */
internal enum class AutoStartGuide(
    val text: String,
) {
    /** Списъкът с приложенията, които телефонът пуска, се отваря направо. */
    HONOR("honor"),
    OTHER("other"),
}

/** Производители със собствена настройка за пускане. Проверен е само Honor. */
private val withSetting = setOf("honor", "huawei", "xiaomi", "oppo", "realme", "oneplus", "vivo")

internal fun hasAutoStartSetting(maker: String = Build.MANUFACTURER): Boolean = maker.lowercase() in withSetting

/** Списъкът на Honor. Страницата само за едно приложение приема единствено негови програми. */
internal fun honorStartList(): Intent =
    Intent().setComponent(
        ComponentName("com.hihonor.systemmanager", "com.hihonor.systemmanager.startupmgr.ui.StartupNormalAppListActivity"),
    )

/** На телефон без този списък човек минава през общите настройки на приложението. */
internal fun autoStartGuide(context: Context): AutoStartGuide =
    if (honorStartList().resolveActivity(context.packageManager) != null) AutoStartGuide.HONOR else AutoStartGuide.OTHER
