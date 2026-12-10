// JNI adapter for Cactus 4.1.0 and the Shruti Hindi .cact model.
// The C ABI in cactus/cactus.h is copied from the pinned upstream release.
// No network, telemetry, or audio upload is performed by this adapter.

#include <jni.h>
#include <android/log.h>
#include <fcntl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

#include <algorithm>
#include <cstdint>
#include <cstring>
#include <mutex>
#include <string>
#include <vector>

#ifdef CACTUS_REAL
#include "cactus.h"
#endif

#define LOG_TAG "CactusJni"
#define LOGE(...) __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, __VA_ARGS__)

namespace {
std::mutex g_mutex;
void* g_model_map = nullptr;
bool g_model_loaded = false;
std::string g_error;

void set_error(const std::string& message) { g_error = message; }

#ifdef CACTUS_REAL
std::string cactus_error() {
    const char* message = cactus_last_error();
    return message != nullptr && message[0] != '\0'
        ? std::string(message)
        : std::string("Cactus returned an unspecified error");
}
#endif
}  // namespace

extern "C" JNIEXPORT jboolean JNICALL
Java_com_nonentity_voice_CactusNative_nativeLinked(JNIEnv*, jclass) {
#ifdef CACTUS_REAL
    return JNI_TRUE;
#else
    return JNI_FALSE;
#endif
}

extern "C" JNIEXPORT jboolean JNICALL
Java_com_nonentity_voice_CactusNative_nativeModelLoaded(JNIEnv*, jclass) {
    std::lock_guard<std::mutex> lock(g_mutex);
    return g_model_loaded ? JNI_TRUE : JNI_FALSE;
}

extern "C" JNIEXPORT jint JNICALL
Java_com_nonentity_voice_CactusNative_nativeLoad(JNIEnv* env, jclass, jstring jpath) {
    std::lock_guard<std::mutex> lock(g_mutex);
#ifndef CACTUS_REAL
    (void)env;
    (void)jpath;
    set_error("Cactus 4.1.0 was not linked. Run tool/setup_shruti_assets_windows.ps1 and rebuild the Android app.");
    return -100;
#else
    if (g_model_loaded) {
        // Cactus exposes no unload API. Never reload/replace a process-global model.
        return 0;
    }
    if (jpath == nullptr) {
        set_error("Model path is missing");
        return -101;
    }

    const char* path = env->GetStringUTFChars(jpath, nullptr);
    if (path == nullptr) {
        set_error("Could not read the model path");
        return -102;
    }
    const int fd = open(path, O_RDONLY | O_CLOEXEC);
    env->ReleaseStringUTFChars(jpath, path);
    if (fd < 0) {
        set_error("Cannot open the Shruti model file");
        return -103;
    }

    struct stat st{};
    if (fstat(fd, &st) != 0 || st.st_size <= 0) {
        close(fd);
        set_error("Shruti model file is empty or unreadable");
        return -104;
    }

    void* mapped = mmap(nullptr, static_cast<size_t>(st.st_size), PROT_READ, MAP_PRIVATE, fd, 0);
    close(fd);
    if (mapped == MAP_FAILED) {
        set_error("Could not map the Shruti model into memory");
        return -105;
    }

    const int rc = cactus_load(
        static_cast<const unsigned char*>(mapped),
        static_cast<unsigned long long>(st.st_size));
    if (rc < 0) {
        set_error(cactus_error());
        munmap(mapped, static_cast<size_t>(st.st_size));
        return rc;
    }

    // The public C API has no unload function. Keep the mapping alive for the
    // process lifetime so the model bytes remain valid even if the engine
    // retains references into the supplied buffer.
    g_model_map = mapped;
    cactus_set_threads(2);
    g_model_loaded = true;
    g_error.clear();
    return rc;
#endif
}

extern "C" JNIEXPORT jbyteArray JNICALL
Java_com_nonentity_voice_CactusNative_nativeTranscribe(
    JNIEnv* env,
    jclass,
    jfloatArray jsamples,
    jstring jlanguage,
    jstring jkeywords) {
    std::lock_guard<std::mutex> lock(g_mutex);
#ifndef CACTUS_REAL
    (void)env;
    (void)jsamples;
    (void)jlanguage;
    (void)jkeywords;
    set_error("Cactus 4.1.0 was not linked. Voice transcription is unavailable in this build.");
    return nullptr;
#else
    if (!g_model_loaded) {
        set_error("Shruti model has not been loaded");
        return nullptr;
    }
    if (jsamples == nullptr) {
        set_error("Audio samples are missing");
        return nullptr;
    }

    const jsize sample_count = env->GetArrayLength(jsamples);
    if (sample_count <= 0) {
        set_error("No audio samples were captured");
        return nullptr;
    }

    jfloat* samples = env->GetFloatArrayElements(jsamples, nullptr);
    if (samples == nullptr) {
        set_error("Could not access captured audio samples");
        return nullptr;
    }

    const char* language = jlanguage != nullptr
        ? env->GetStringUTFChars(jlanguage, nullptr)
        : nullptr;
    const char* keywords = jkeywords != nullptr
        ? env->GetStringUTFChars(jkeywords, nullptr)
        : nullptr;

    constexpr int kOutputCapacity = 65536;
    std::vector<char> output(static_cast<size_t>(kOutputCapacity), '\0');
    const int rc = cactus_transcribe(
        samples,
        static_cast<int>(sample_count),
        language,
        keywords,
        0,
        output.data(),
        kOutputCapacity);

    if (keywords != nullptr) env->ReleaseStringUTFChars(jkeywords, keywords);
    if (language != nullptr) env->ReleaseStringUTFChars(jlanguage, language);
    env->ReleaseFloatArrayElements(jsamples, samples, JNI_ABORT);

    if (rc < 0) {
        set_error(cactus_error());
        LOGE("cactus_transcribe failed (%d): %s", rc, g_error.c_str());
        return nullptr;
    }

    const size_t output_length = strnlen(output.data(), output.size());
    if (output_length == 0) {
        set_error("Shruti returned an empty transcript");
        return nullptr;
    }

    jbyteArray result = env->NewByteArray(static_cast<jsize>(output_length));
    if (result == nullptr) {
        set_error("Could not allocate transcript result");
        return nullptr;
    }
    env->SetByteArrayRegion(
        result,
        0,
        static_cast<jsize>(output_length),
        reinterpret_cast<const jbyte*>(output.data()));
    g_error.clear();
    return result;
#endif
}

extern "C" JNIEXPORT jstring JNICALL
Java_com_nonentity_voice_CactusNative_nativeLastError(JNIEnv* env, jclass) {
    std::lock_guard<std::mutex> lock(g_mutex);
    return env->NewStringUTF(g_error.c_str());
}
