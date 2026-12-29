package io.github.dselenski.kambanka.ringer

import org.json.JSONObject

/** Пътищата със стъпки от reliability-design.md. */
internal enum class RingPath { WAKE, PRESS }

/** Времената с граница от performance-design.md. */
internal enum class RingTime { PRESS_SAVED, DART_WORK, MAP_READ, FIRST_SCREEN }

/**
 * Къде двата варианта се различават. Всеки дава своя `createVariant` в папката
 * си: в изданието той не прави нищо, а пробният слуша за пробите.
 */
internal interface RingerVariant {
    /** Стъпката току-що е свършила. Вика се от нишката, която я е направила. */
    fun onStep(
        path: RingPath,
        step: Int,
    )

    fun onTime(
        time: RingTime,
        ms: Long,
    )

    /** Извикване, което общите договори не познават; null, когато и тук го няма. */
    fun call(
        method: String,
        arguments: JSONObject,
    ): JSONObject?
}
