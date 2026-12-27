package io.github.dselenski.kambanka.acceptance

import androidx.test.platform.app.InstrumentationRegistry
import io.github.dselenski.kambanka.ringer.RingMap
import io.github.dselenski.kambanka.ringer.RingPress
import io.github.dselenski.kambanka.ringer.RingerParts
import io.github.dselenski.kambanka.ringer.RingerWake

/** Същите примери в емулатора, прочетени с истинския четец на Ringer. Така пазят и формата. */
class WhatRingsExamplesOnDeviceTest : WhatRingsExamples() {
    override fun contract(path: String): String =
        InstrumentationRegistry
            .getInstrumentation()
            .context.assets
            .open(path)
            .use { it.readBytes().decodeToString() }

    override fun readMap(node: Map<String, Any?>): RingMap = RingerParts.json().map(MiniJson.write(node))

    override fun readPress(node: Map<String, Any?>): RingPress = RingerParts.json().press(MiniJson.write(node))

    override fun readWake(node: Map<String, Any?>): RingerWake = RingerParts.json().wake(MiniJson.write(node))
}
