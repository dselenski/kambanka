package io.github.dselenski.kambanka.ringer

import android.app.KeyguardManager
import android.app.NotificationManager
import android.content.Context
import android.os.Build
import android.os.PowerManager
import android.os.SystemClock
import android.os.UserManager
import android.provider.Settings
import android.util.Log
import java.time.Instant
import java.time.ZoneId

/** Какво казва Android в момента. Пита се всеки път и не се помни. */
internal class PhoneFacts(
    private val context: Context,
    private val alarms: RingAlarms,
    private val autoStart: AutoStartMemory,
) : PhoneTime {
    private val users = context.getSystemService(UserManager::class.java)
    private val keyguard = context.getSystemService(KeyguardManager::class.java)
    private val notifications = context.getSystemService(NotificationManager::class.java)

    override fun now(): Long = System.currentTimeMillis()

    override fun bootCount(): Int = Settings.Global.getInt(context.contentResolver, Settings.Global.BOOT_COUNT, 0)

    override fun elapsedMs(): Long = SystemClock.elapsedRealtime()

    /** Телефонът е отключван след пускането: имената и Dart са достъпни. */
    fun isUnlockedOnce(): Boolean = users.isUserUnlocked

    fun isLocked(): Boolean = keyguard.isKeyguardLocked

    fun zone(): String = ZoneId.systemDefault().id

    fun permissions(): Map<PermissionKind, PermissionState> =
        buildMap {
            put(PermissionKind.NOTIFICATIONS, state(notifications.areNotificationsEnabled()))
            put(PermissionKind.EXACT_ALARM, state(alarms.canBeExact()))
            put(PermissionKind.FULL_SCREEN, state(canUseFullScreen()))
            autoStart.read().state(hasAutoStartSetting())?.let { put(PermissionKind.AUTO_START, it) }
        }

    private fun canUseFullScreen() =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE || notifications.canUseFullScreenIntent()

    private fun state(isAllowed: Boolean) = if (isAllowed) PermissionState.OK else PermissionState.BLOCKED
}

/** Час за екран: „9:00“, винаги 24-часов, каквото и да е избрано в телефона. */
internal fun clockText(moment: Long): String {
    val time = Instant.ofEpochMilli(moment).atZone(ZoneId.systemDefault())
    return "${time.hour}:${time.minute.toString().padStart(2, '0')}"
}

/** Държи телефона буден, винаги с краен срок. */
internal class Awake(
    context: Context,
    purpose: String,
) {
    private val lock =
        context
            .getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "kambanka:$purpose")
            .apply { setReferenceCounted(false) }

    val isHeld: Boolean get() = lock.isHeld

    fun hold(ms: Long) = lock.acquire(ms)

    fun release() {
        if (lock.isHeld) lock.release()
    }
}

/** Системният дневник получава само имената на кодовете. */
internal object SystemLog : RingerLog {
    override fun add(code: LogCode) {
        Log.w("Kambanka", code.name)
    }
}
