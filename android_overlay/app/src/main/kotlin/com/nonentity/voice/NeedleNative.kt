package com.nonentity.voice

/** JNI surface of libneedle_jni.so (see src/main/cpp/needle_jni.cpp). */
object NeedleNative {
    private var libLoaded = false

    init {
        libLoaded = try {
            System.loadLibrary("needle_jni")
            true
        } catch (e: UnsatisfiedLinkError) {
            false
        }
    }

    /** The JNI wrapper itself loaded. */
    val available: Boolean get() = libLoaded

    @JvmStatic external fun nativeLinked(): Boolean
    @JvmStatic external fun nativeLoad(path: String): Int
    @JvmStatic external fun nativeTranscribe(samples: FloatArray, language: String?, keywords: String?): ByteArray?
    @JvmStatic external fun nativeLastError(): String
}
