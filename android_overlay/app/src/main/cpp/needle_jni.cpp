// JNI wrapper around the Cactus Needle C API (libneedle.a + needle.h from the
// android-arm64 folder of Cactus-Compute/needle3).
//
// The call signatures used below follow the documented Needle C API:
//   int         needle_load(const unsigned char* data, uint64_t len);   // .cact BYTES, not a path
//   int         needle_transcribe(const float* samples, int count, const char* language,
//                                 const char* keywords, int word_timestamps,
//                                 char* out, int out_len);
//   const char* needle_last_error(void);
// If your needle.h differs, change ONLY the two call sites marked "NEEDLE API".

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

#define LOG_TAG "NeedleJni"
#define LOGE(...) __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, __VA_ARGS__)

#ifdef NEEDLE_REAL
extern "C" {
#include "needle/needle.h"
}
#endif

static std::mutex g_mutex;
static void* g_map = nullptr;
static size_t g_len = 0;
static std::string g_err;

extern "C" JNIEXPORT jboolean JNICALL
Java_com_nonentity_voice_NeedleNative_nativeLinked(JNIEnv*, jclass) {
#ifdef NEEDLE_REAL
    return JNI_TRUE;
#else
    return JNI_FALSE;
#endif
}

extern "C" JNIEXPORT jint JNICALL
Java_com_nonentity_voice_NeedleNative_nativeLoad(JNIEnv* env, jclass, jstring jpath) {
    std::lock_guard<std::mutex> lock(g_mutex);
#ifndef NEEDLE_REAL
    (void)env; (void)jpath;
    g_err = "libneedle.a / needle.h were not found at build time (STUB build)";
    return -100;
#else
    const char* path = env->GetStringUTFChars(jpath, nullptr);
    int fd = open(path, O_RDONLY);
    env->ReleaseStringUTFChars(jpath, path);
    if (fd < 0) { g_err = "cannot open the model file"; return -101; }
    struct stat st;
    if (fstat(fd, &st) != 0 || st.st_size <= 0) { close(fd); g_err = "model file is empty"; return -102; }
    // The engine reads the model in place, so map it read-only and keep it mapped.
    void* m = mmap(nullptr, (size_t)st.st_size, PROT_READ, MAP_PRIVATE, fd, 0);
    close(fd);
    if (m == MAP_FAILED) { g_err = "cannot map the model file"; return -103; }

    // ---- NEEDLE API (1/2)
    int rc = needle_load(static_cast<const unsigned char*>(m), static_cast<uint64_t>(st.st_size));
    if (rc < 0) {
        const char* e = needle_last_error();
        g_err = e ? e : "needle_load failed";
        munmap(m, (size_t)st.st_size);
        return rc;
    }
    if (g_map) munmap(g_map, g_len);
    g_map = m;
    g_len = (size_t)st.st_size;
    return rc;
#endif
}

extern "C" JNIEXPORT jbyteArray JNICALL
Java_com_nonentity_voice_NeedleNative_nativeTranscribe(JNIEnv* env, jclass, jfloatArray jsamples,
                                                       jstring jlang, jstring jkeywords) {
    std::lock_guard<std::mutex> lock(g_mutex);
#ifndef NEEDLE_REAL
    (void)env; (void)jsamples; (void)jlang; (void)jkeywords;
    g_err = "libneedle.a / needle.h were not found at build time (STUB build)";
    return nullptr;
#else
    const jsize n = env->GetArrayLength(jsamples);
    jfloat* samples = env->GetFloatArrayElements(jsamples, nullptr);
    const char* lang = jlang ? env->GetStringUTFChars(jlang, nullptr) : nullptr;
    const char* kw = jkeywords ? env->GetStringUTFChars(jkeywords, nullptr) : nullptr;

    std::vector<char> out(32768, 0);
    // ---- NEEDLE API (2/2)
    int rc = needle_transcribe(samples, (int)n, lang, kw, 0, out.data(), (int)out.size());
    if (rc < 0 && kw != nullptr) {
        // keyword biasing is optional: retry plain if the engine rejected the keyword string
        std::fill(out.begin(), out.end(), 0);
        rc = needle_transcribe(samples, (int)n, lang, nullptr, 0, out.data(), (int)out.size());
    }
    if (kw) env->ReleaseStringUTFChars(jkeywords, kw);
    if (lang) env->ReleaseStringUTFChars(jlang, lang);
    env->ReleaseFloatArrayElements(jsamples, samples, JNI_ABORT);

    if (rc < 0) {
        const char* e = needle_last_error();
        g_err = e ? e : "needle_transcribe failed";
        LOGE("needle_transcribe rc=%d err=%s", rc, g_err.c_str());
        return nullptr;
    }
    const size_t len = strnlen(out.data(), out.size());
    jbyteArray arr = env->NewByteArray((jsize)len);
    env->SetByteArrayRegion(arr, 0, (jsize)len, reinterpret_cast<const jbyte*>(out.data()));
    return arr;
#endif
}

extern "C" JNIEXPORT jstring JNICALL
Java_com_nonentity_voice_NeedleNative_nativeLastError(JNIEnv* env, jclass) {
    std::lock_guard<std::mutex> lock(g_mutex);
    return env->NewStringUTF(g_err.c_str());
}
