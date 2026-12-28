package io.github.dselenski.kambanka.ringer

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings

/** Настройката за разрешението, а след нея общите настройки на приложението (BR7.1). */
internal fun settingScreens(
    context: Context,
    kind: PermissionKind,
): List<Intent> {
    val app = Uri.fromParts("package", context.packageName, null)
    val own =
        when (kind) {
            PermissionKind.NOTIFICATIONS ->
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
            // От Android 13 нататък точният час е даден и настройка за него няма.
            PermissionKind.EXACT_ALARM ->
                Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, app)
                    .takeIf { Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU }
            PermissionKind.FULL_SCREEN ->
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                    Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT, app)
                } else {
                    null
                }
            PermissionKind.AUTO_START -> honorStartList().takeIf { autoStartGuide(context) == AutoStartGuide.HONOR }
        }
    return listOfNotNull(own, Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, app))
}
