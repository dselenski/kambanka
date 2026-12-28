package io.github.dselenski.kambanka.ringer

import android.content.Context
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.util.concurrent.Executors

/**
 * Единственото копие на Flutter: общо за услугата и за екраните (BR10.1).
 * Работи на главната нишка.
 */
internal class DartEngine(
    private val context: Context,
    private val ringer: () -> Ringer,
) : DartHost {
    /** Извикванията на Dart пишат на диска и не бива да спират екрана. */
    private val calls = Executors.newSingleThreadExecutor()
    private var engine: FlutterEngine? = null
    private var channel: MethodChannel? = null
    private var screens = 0

    val hasScreen: Boolean get() = screens > 0

    fun attachScreen(): FlutterEngine {
        screens++
        return start()
    }

    fun detachScreen() {
        screens--
    }

    fun release() {
        channel?.setMethodCallHandler(null)
        channel = null
        engine?.destroy()
        engine = null
    }

    private fun start(): FlutterEngine =
        engine ?: FlutterEngine(context).also { new ->
            engine = new
            channel = MethodChannel(new.dartExecutor.binaryMessenger, CHANNEL).apply { setMethodCallHandler(::onCall) }
            new.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
        }

    private fun onCall(
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        val arguments = call.arguments as? String ?: return result.error("badCall", null, null)
        calls.execute {
            val answer = runCatching { ringer().call(call.method, arguments) }
            context.mainExecutor.execute {
                answer.fold(result::success) { failure ->
                    SystemLog.add(LogCode.CALL_FAILED)
                    // Само видът: съобщението може да носи път или текст.
                    result.error(failure.javaClass.simpleName, null, null)
                }
            }
        }
    }

    override fun wake(
        wakeJson: String,
        done: (wakeDoneJson: String) -> Unit,
    ) {
        try {
            start()
        } catch (_: RuntimeException) {
            // Неуспешно пускане на Dart не бива да спира звука.
            return done(failed(wakeJson))
        } catch (_: LinkageError) {
            return done(failed(wakeJson))
        }
        val answer =
            object : MethodChannel.Result {
                override fun success(result: Any?) = done(result as? String ?: failed(wakeJson))

                override fun error(
                    errorCode: String,
                    errorMessage: String?,
                    errorDetails: Any?,
                ) = done(failed(wakeJson))

                override fun notImplemented() = done(failed(wakeJson))
            }
        channel?.invokeMethod(WAKE, wakeJson, answer)
    }

    private fun failed(wakeJson: String): String =
        JSONObject().put("wakeId", JSONObject(wakeJson).getLong("wakeId")).put("result", "failed").toString()

    private companion object {
        /** Същите имена са в lib/phone/phone_channel.dart. */
        const val CHANNEL = "io.github.dselenski.kambanka/phone"
        const val WAKE = "wake"
    }
}
