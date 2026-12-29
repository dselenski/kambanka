package io.github.dselenski.kambanka.ringer

import android.content.Context

/** Чете документите от К1, К2 и К3 от техния JSON. */
interface RingerJson {
    /** @throws UnreadableDocument когато документът е повреден или от по-нова версия. */
    fun map(text: String): RingMap

    /** @throws UnreadableDocument когато редът е повреден или от по-нова версия. */
    fun press(text: String): RingPress

    /** @throws UnreadableDocument когато документът е повреден или от по-нова версия. */
    fun wake(text: String): RingerWake
}

class UnreadableDocument(
    message: String,
) : Exception(message)

/**
 * Ringer, гледан от Dart: извикванията от К1, К2 и К5 с техния JSON.
 * Имената им са в contracts/README.md, раздел „Извиквания от Dart към Kotlin“.
 */
interface Ringer {
    /** Изпълнява извикването и връща отговора. Не се вика от главната нишка. */
    fun call(
        method: String,
        argumentsJson: String,
    ): String
}

/** Пуска Dart и му дава събуждането (К3). */
interface DartHost {
    /**
     * [wakeJson] е съобщението `wake`. Когато Dart приключи, се вика [done] със
     * съобщението `wakeDone`. Мълчание значи, че Dart не е тръгнал.
     */
    fun wake(
        wakeJson: String,
        done: (wakeDoneJson: String) -> Unit,
    )
}

/** Мястото, откъдето тестовете и приложението взимат частите на Ringer. */
object RingerParts {
    /** Тестът слага тук измислен Dart. Когато е null, Ringer пуска истинския. */
    @Volatile
    var dartHostForTests: DartHost? = null

    fun whatRings(): WhatRings = WhatRingsRule

    fun mapGate(): MapGate = WhatRingsMapGate

    fun json(): RingerJson = JsonCodec

    fun ringer(context: Context): Ringer = RingerRuntime.get(context).ringer
}
