package io.github.dselenski.kambanka

import android.content.Context
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.github.dselenski.kambanka.ringer.RingerRuntime

/** Екраните на приложението. Ползват същото копие на Flutter като услугата. */
class MainActivity : FlutterActivity() {
    private val dart by lazy { RingerRuntime.get(this).dart }

    override fun provideFlutterEngine(context: Context): FlutterEngine = dart.attachScreen()

    override fun shouldDestroyEngineWithHost(): Boolean = false

    override fun onDestroy() {
        super.onDestroy()
        dart.detachScreen()
    }
}
