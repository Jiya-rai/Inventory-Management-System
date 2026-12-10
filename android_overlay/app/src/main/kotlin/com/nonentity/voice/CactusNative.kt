package com.nonentity.voice

/** JNI surface of libcactus.a (Cactus 4.1.0, see src/main/cpp/cactus/cactus.h). */
object CactusNative {
    private val libraryLoaded: Boolean = try {
        System.loadLibrary("cactus_jni")
        true
    } catch (_: UnsatisfiedLinkError) {
        false
    }

    /** The JNI wrapper loaded and was compiled with the real Cactus archive. */
    val available: Boolean get() = libraryLoaded && nativeLinked()

    @JvmStatic external fun nativeLinked(): Boolean
    @JvmStatic external fun nativeModelLoaded(): Boolean
    @JvmStatic external fun nativeLoad(path: String): Int
    @JvmStatic external fun nativeTranscribe(
        samples: FloatArray,
        language: String?,
        keywords: String?
    ): ByteArray?
    @JvmStatic external fun nativeLastError(): String
}
