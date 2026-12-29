package io.github.dselenski.kambanka.ringer

/** Какво може да се види в системния дневник: само кодове от този списък. */
internal enum class LogCode {
    MAP_UNREADABLE,
    TEXTS_UNREADABLE,
    PRESSES_UNREADABLE,
    LINE_SKIPPED,
    TRACES_UNREADABLE,
    TRACE_NOT_SAVED,
    WAKE_FILE_UNREADABLE,
    WAKE_FILE_NOT_SAVED,
    OLD_FILES_NOT_REMOVED,
    PRESS_NOT_SAVED,
    MAP_NOT_SAVED,
    SOUND_FAILED,
    SERVICE_REFUSED,
    JOB_REFUSED,
    DART_FAILED,
    DART_TIMEOUT,
    CALL_FAILED,
    WINDOW_REFUSED,
    SETTING_REFUSED,
    UNLOCK_REFUSED,
}

/** Единственият път към системния дневник. Приема код, а не текст. */
internal fun interface RingerLog {
    fun add(code: LogCode)
}
