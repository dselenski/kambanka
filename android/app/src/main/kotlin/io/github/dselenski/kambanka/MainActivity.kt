package io.github.dselenski.kambanka

import android.content.Context
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.github.dselenski.kambanka.ringer.RingTime
import io.github.dselenski.kambanka.ringer.RingerRuntime

/** Екраните на приложението. Ползват същото копие на Flutter като услугата. */
class MainActivity : FlutterActivity() {
    private val runtime by lazy { RingerRuntime.get(this) }

    /** Откога се отваря екранът; null, след като се е показал. */
    private var openedAt: Long? = null

    override fun provideFlutterEngine(context: Context): FlutterEngine = runtime.dart.attachScreen()

    override fun shouldDestroyEngineWithHost(): Boolean = false

    override fun onCreate(savedInstanceState: Bundle?) {
        openedAt = runtime.facts.elapsedMs()
        runtime.appOpened()
        super.onCreate(savedInstanceState)
    }

    override fun onFlutterUiDisplayed() {
        super.onFlutterUiDisplayed()
        openedAt?.let { runtime.variant.onTime(RingTime.FIRST_SCREEN, runtime.facts.elapsedMs() - it) }
        openedAt = null
    }

    override fun onDestroy() {
        super.onDestroy()
        runtime.dart.detachScreen()
    }
}
