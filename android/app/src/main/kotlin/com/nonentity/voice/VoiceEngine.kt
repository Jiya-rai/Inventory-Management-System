package com.nonentity.voice

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Debug
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import androidx.core.content.ContextCompat
import org.json.JSONObject
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.sqrt

/**
 * Short, foreground-only microphone capture and on-device Shruti transcription.
 * Audio is captured as mono 16 kHz PCM and never sent off-device.
 */
class VoiceEngine(private val context: Context) {
    companion object {
        const val SAMPLE_RATE = 16_000
        const val MAX_SECONDS = 30
        private const val MIN_TRANSCRIPTION_SAMPLES = SAMPLE_RATE * 3 / 10
    }

    private val worker = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val captureLock = Any()
    private val audioBuffer = ShortArray(SAMPLE_RATE * MAX_SECONDS)

    @Volatile private var recorder: AudioRecord? = null
    @Volatile private var recording = false
    @Volatile private var disposed = false
    @Volatile var loaded: Boolean = false
        private set

    private var captureThread: Thread? = null
    private var sampleCount = 0
    private var startedAtMs = 0L
    private var lastRms = 0f
    private var noiseFloor = 0f
    private var calibrationChunks = 0
    private var speechSeen = false
    private var lastSpeechAtMs = 0L
    private var bufferFull = false
    private var captureError: String? = null

    fun linked(): Boolean = CactusNative.available

    fun status(): Map<String, Any?> {
        loaded = linked() && CactusNative.nativeModelLoaded()
        return mapOf("linked" to linked(), "loaded" to loaded)
    }

    private fun lastError(): String = try {
        CactusNative.nativeLastError()
    } catch (_: Throwable) {
        "Unknown Cactus engine error"
    }

    fun load(modelPath: String, callback: (Map<String, Any?>) -> Unit) {
        if (disposed) {
            callback(mapOf("ok" to false, "error" to "Voice engine has been closed"))
            return
        }
        worker.execute {
            val result = try {
                if (!linked()) {
                    mapOf(
                        "ok" to false,
                        "error" to "Cactus 4.1.0 is not linked. Run the Shruti asset setup script and rebuild."
                    )
                } else {
                    val rc = CactusNative.nativeLoad(modelPath)
                    loaded = CactusNative.nativeModelLoaded()
                    if (rc >= 0 && loaded) {
                        mapOf("ok" to true, "error" to null)
                    } else {
                        val engineError = lastError()
                        mapOf("ok" to false, "error" to "Model load failed ($rc): $engineError")
                    }
                }
            } catch (t: Throwable) {
                loaded = false
                mapOf("ok" to false, "error" to (t.message ?: "Model load failed"))
            }
            mainHandler.post { callback(result) }
        }
    }

    @SuppressLint("MissingPermission")
    fun start(): Map<String, Any?> {
        if (disposed) return mapOf("ok" to false, "error" to "Voice engine has been closed")
        if (!linked()) return mapOf("ok" to false, "error" to "Cactus native engine is unavailable")
        if (!loaded || !CactusNative.nativeModelLoaded()) {
            loaded = false
            return mapOf("ok" to false, "error" to "Shruti model is not loaded yet")
        }
        if (ContextCompat.checkSelfPermission(context, Manifest.permission.RECORD_AUDIO)
            != PackageManager.PERMISSION_GRANTED
        ) {
            return mapOf("ok" to false, "error" to "Microphone permission is not granted")
        }
        if (recording) return mapOf("ok" to false, "error" to "Already recording")

        val minBufferBytes = AudioRecord.getMinBufferSize(
            SAMPLE_RATE,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT
        )
        if (minBufferBytes <= 0) {
            return mapOf("ok" to false, "error" to "This device does not support 16 kHz microphone capture")
        }

        val audioRecord = try {
            AudioRecord(
                MediaRecorder.AudioSource.VOICE_RECOGNITION,
                SAMPLE_RATE,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
                max(minBufferBytes, SAMPLE_RATE * 2)
            )
        } catch (t: Throwable) {
            return mapOf("ok" to false, "error" to (t.message ?: "Could not create microphone recorder"))
        }

        if (audioRecord.state != AudioRecord.STATE_INITIALIZED) {
            audioRecord.release()
            return mapOf("ok" to false, "error" to "Could not initialize the microphone")
        }

        synchronized(captureLock) {
            audioBuffer.fill(0)
            sampleCount = 0
            lastRms = 0f
            noiseFloor = 0f
            calibrationChunks = 0
            speechSeen = false
            lastSpeechAtMs = 0L
            bufferFull = false
            captureError = null
            startedAtMs = SystemClock.elapsedRealtime()
        }

        try {
            audioRecord.startRecording()
            if (audioRecord.recordingState != AudioRecord.RECORDSTATE_RECORDING) {
                audioRecord.release()
                return mapOf("ok" to false, "error" to "Microphone did not enter recording state")
            }
        } catch (t: Throwable) {
            audioRecord.release()
            return mapOf("ok" to false, "error" to (t.message ?: "Could not start microphone"))
        }

        recorder = audioRecord
        recording = true
        val thread = Thread({ captureLoop(audioRecord) }, "shruti-audio-capture")
        captureThread = thread
        thread.start()
        return mapOf("ok" to true)
    }

    private fun captureLoop(audioRecord: AudioRecord) {
        val chunk = ShortArray(SAMPLE_RATE / 10)
        while (recording && !disposed) {
            val readCount = try {
                // Non-blocking reads make stop/cancel deterministic and avoid a stuck mic thread.
                audioRecord.read(chunk, 0, chunk.size, AudioRecord.READ_NON_BLOCKING)
            } catch (t: Throwable) {
                synchronized(captureLock) { captureError = t.message ?: "Microphone read failed" }
                -1
            }

            if (readCount < 0) {
                synchronized(captureLock) {
                    captureError = "Microphone read failed ($readCount)"
                }
                recording = false
                break
            }
            if (readCount == 0) {
                try { Thread.sleep(5) } catch (_: InterruptedException) { break }
                continue
            }

            var sumSquares = 0.0
            for (index in 0 until readCount) {
                val value = chunk[index] / 32768.0
                sumSquares += value * value
            }
            val rms = sqrt(sumSquares / readCount).toFloat()
            synchronized(captureLock) {
                val remaining = audioBuffer.size - sampleCount
                if (remaining <= 0) {
                    bufferFull = true
                    recording = false
                } else {
                    val copied = minOf(readCount, remaining)
                    System.arraycopy(chunk, 0, audioBuffer, sampleCount, copied)
                    sampleCount += copied
                    if (copied < readCount || sampleCount >= audioBuffer.size) {
                        bufferFull = true
                        recording = false
                    }
                }

                lastRms = rms
                if (calibrationChunks < 4) {
                    noiseFloor = (noiseFloor * calibrationChunks + rms) / (calibrationChunks + 1)
                    calibrationChunks++
                } else if (rms > max(0.015f, noiseFloor * 2.5f)) {
                    speechSeen = true
                    lastSpeechAtMs = SystemClock.elapsedRealtime()
                }
            }
        }
    }

    fun level(): Map<String, Any?> = synchronized(captureLock) {
        val now = SystemClock.elapsedRealtime()
        mapOf(
            "recording" to recording,
            "rms" to lastRms.toDouble(),
            "speech" to speechSeen,
            "silenceMs" to (if (speechSeen) now - lastSpeechAtMs else 0L),
            "elapsedMs" to (if (recording || startedAtMs > 0L) now - startedAtMs else 0L),
            "full" to bufferFull,
            "error" to captureError
        )
    }

    fun stop(): Map<String, Any?> {
        recording = false
        val activeRecorder = recorder
        val activeThread = captureThread
        try {
            activeRecorder?.let {
                if (it.recordingState == AudioRecord.RECORDSTATE_RECORDING) it.stop()
            }
        } catch (_: IllegalStateException) {
            // The recorder may already have stopped after reaching the 30 s cap.
        } catch (_: SecurityException) {
            // Permission may have been revoked while the screen was open.
        }
        try { activeThread?.join(1_200) } catch (_: InterruptedException) { Thread.currentThread().interrupt() }
        activeThread?.interrupt()
        try { activeRecorder?.release() } catch (_: Throwable) {}
        recorder = null
        captureThread = null
        val n = synchronized(captureLock) { sampleCount }
        return mapOf("samples" to n, "seconds" to n / SAMPLE_RATE.toDouble())
    }

    fun cancel() {
        stop()
        synchronized(captureLock) {
            audioBuffer.fill(0)
            sampleCount = 0
        }
    }

    fun transcribe(
        keywords: String?,
        language: String?,
        retainAudio: Boolean,
        callback: (Map<String, Any?>) -> Unit
    ) {
        if (disposed) {
            callback(mapOf("ok" to false, "error" to "Voice engine has been closed"))
            return
        }
        worker.execute {
            val result: Map<String, Any?> = try {
                if (!loaded || !CactusNative.nativeModelLoaded()) {
                    mapOf("ok" to false, "error" to "Shruti model is not loaded")
                } else {
                    val samples: FloatArray
                    val capturedCount: Int
                    synchronized(captureLock) {
                        capturedCount = sampleCount
                        samples = FloatArray(capturedCount) { index -> audioBuffer[index] / 32768f }
                        // Clear the mutable PCM buffer after taking the private inference copy.
                        audioBuffer.fill(0)
                        sampleCount = 0
                    }

                    if (capturedCount < MIN_TRANSCRIPTION_SAMPLES) {
                        mapOf("ok" to false, "error" to "Recording was too short - speak after tapping the mic")
                    } else {
                        if (retainAudio) saveWav(samples)
                        val started = SystemClock.elapsedRealtime()
                        val bytes = CactusNative.nativeTranscribe(samples, language, keywords)
                        val latencyMs = SystemClock.elapsedRealtime() - started
                        if (bytes == null) {
                            mapOf("ok" to false, "error" to lastError())
                        } else {
                            val raw = String(bytes, Charsets.UTF_8)
                            var transcript = raw
                            var detectedLanguage: String? = null
                            if (raw.trimStart().startsWith("{")) {
                                try {
                                    val json = JSONObject(raw)
                                    transcript = json.optString("text", raw)
                                    detectedLanguage = json.optString("language", "").ifEmpty { null }
                                } catch (_: Exception) {
                                    // Some engine builds may return plain text rather than JSON.
                                }
                            }
                            val memoryInfo = Debug.MemoryInfo()
                            Debug.getMemoryInfo(memoryInfo)
                            mapOf(
                                "ok" to true,
                                "text" to transcript.trim(),
                                "language" to detectedLanguage,
                                "raw" to raw,
                                "latencyMs" to latencyMs,
                                "audioSeconds" to capturedCount / SAMPLE_RATE.toDouble(),
                                "pssKb" to memoryInfo.totalPss
                            )
                        }
                    }
                }
            } catch (t: Throwable) {
                mapOf("ok" to false, "error" to (t.message ?: "Transcription failed"))
            }
            mainHandler.post { callback(result) }
        }
    }

    private fun audioDirectory(): File = File(context.filesDir, "voice_audio").apply { mkdirs() }

    fun audioCount(): Int = audioDirectory().listFiles()?.count { it.isFile && it.extension == "wav" } ?: 0

    fun clearAudio(): Int {
        val files = audioDirectory().listFiles() ?: return 0
        var deleted = 0
        for (file in files) {
            if (file.isFile && file.extension == "wav" && file.delete()) deleted++
        }
        return deleted
    }

    private fun saveWav(samples: FloatArray) {
        val file = File(audioDirectory(), "clip_${System.currentTimeMillis()}.wav")
        val dataLength = samples.size * 2
        val header = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
        header.put("RIFF".toByteArray()).putInt(36 + dataLength).put("WAVE".toByteArray())
        header.put("fmt ".toByteArray()).putInt(16).putShort(1).putShort(1)
            .putInt(SAMPLE_RATE).putInt(SAMPLE_RATE * 2).putShort(2).putShort(16)
        header.put("data".toByteArray()).putInt(dataLength)

        RandomAccessFile(file, "rw").use { output ->
            output.write(header.array())
            val pcm = ByteBuffer.allocate(dataLength).order(ByteOrder.LITTLE_ENDIAN)
            for (sample in samples) {
                val value = (sample * 32767f).toInt().coerceIn(-32768, 32767)
                pcm.putShort(value.toShort())
            }
            output.write(pcm.array())
        }
    }

    fun close() {
        if (disposed) return
        cancel()
        disposed = true
        worker.shutdown()
    }
}
