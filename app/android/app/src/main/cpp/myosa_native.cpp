// myosa_native.cpp — library native Myosa (NDK / C++), v7.3.0.
//
// Dipanggil dari Kotlin lewat JNI (MyosaNativeCpp.kt).
// Fungsi: echo teks + info versi + hitung cepat.
#include <jni.h>
#include <string>
#include <algorithm>

extern "C" JNIEXPORT jstring JNICALL
Java_com_myosa_myosa_1app_nativebridge_MyosaNativeCpp_nativeVersion(JNIEnv *env, jobject /* this */) {
    const char *v = "myosa-native/1.0 (C++17 NDK)";
    return env->NewStringUTF(v);
}

extern "C" JNIEXPORT jstring JNICALL
Java_com_myosa_myosa_1app_nativebridge_MyosaNativeCpp_nativeEcho(JNIEnv *env, jobject /* this */,
                                                              jstring text) {
    if (text == nullptr) return env->NewStringUTF("");
    const char *c = env->GetStringUTFChars(text, nullptr);
    std::string s(c ? c : "");
    if (c) env->ReleaseStringUTFChars(text, c);
    std::reverse(s.begin(), s.end()); // membuktikan kode C++ benar-benar jalan
    return env->NewStringUTF(s.c_str());
}

extern "C" JNIEXPORT jlong JNICALL
Java_com_myosa_myosa_1app_nativebridge_MyosaNativeCpp_nativeSum(JNIEnv *env, jobject /* this */,
                                                             jlong a, jlong b) {
    return a + b;
}
