package com.nonentity.nonentity

import com.nonentity.voice.VoiceEngine
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var voiceEngine: VoiceEngine? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        voiceEngine?.close()
        val voice = VoiceEngine(applicationContext)
        voiceEngine = voice

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.nonentity/voice")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "status" -> result.success(voice.status())
                    "load" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.error("ARG", "Model path is missing", null)
                        } else {
                            voice.load(path) { result.success(it) }
                        }
                    }
                    "start" -> result.success(voice.start())
                    "level" -> result.success(voice.level())
                    "stop" -> result.success(voice.stop())
                    "transcribe" -> voice.transcribe(
                        call.argument<String>("keywords"),
                        call.argument<String>("language"),
                        call.argument<Boolean>("retain") ?: false
                    ) { result.success(it) }
                    "cancel" -> {
                        voice.cancel()
                        result.success(null)
                    }
                    "audioCount" -> result.success(voice.audioCount())
                    "clearAudio" -> result.success(voice.clearAudio())
                    else -> result.notImplemented()
                }
            }
    }

    override fun onStop() {
        // Do not leave the microphone running when the app is no longer visible.
        voiceEngine?.cancel()
        super.onStop()
    }

    override fun onDestroy() {
        voiceEngine?.close()
        voiceEngine = null
        super.onDestroy()
    }
}
