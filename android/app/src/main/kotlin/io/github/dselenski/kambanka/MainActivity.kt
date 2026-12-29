package io.github.dselenski.kambanka

import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.FlutterActivityLaunchConfigs.BackgroundMode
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

    // Flutter го чете от намерението и се срива при непозната стойност.
    override fun getBackgroundMode() = BackgroundMode.opaque

    override fun onCreate(savedInstanceState: Bundle?) {
        intent = withoutData(intent)
        openedAt = runtime.facts.elapsedMs()
        runtime.appOpened()
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) = super.onNewIntent(withoutData(intent))

    /**
     * Екранът е отворен за всички приложения, а Flutter чете настройки от
     * намерението. Чужда стойност не бива да спре процеса, докато звъни. В
     * компилацията за разработка данните остават: с тях работят тестовете на
     * Flutter.
     */
    private fun withoutData(from: Intent): Intent {
        val isDebuggable = applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0
        return if (isDebuggable) from else Intent(this, MainActivity::class.java)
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
