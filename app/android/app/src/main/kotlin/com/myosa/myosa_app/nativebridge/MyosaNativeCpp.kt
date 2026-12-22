package com.myosa.myosa_app.nativebridge

/**
 * MyosaNativeCpp — jembatan JNI ke libmyosa_native.so (C++/NDK, v7.3.0).
 *
 * Semua fungsi mengembalikan hasil nyata dari kode C++; bila library gagal
 * dimuat, `available` false dan pesan galat disimpan di `loadError` (tidak
 * pernah pura-pura sukses).
 */
object MyosaNativeCpp {
    @Volatile
    var available: Boolean = false
        private set

    @Volatile
    var loadError: String = ""
        private set

    init {
        try {
            System.loadLibrary("myosa_native")
            available = true
        } catch (e: Throwable) {
            available = false
            loadError = "${e.javaClass.simpleName}: ${e.message}"
        }
    }

    private external fun nativeVersion(): String
    private external fun nativeEcho(text: String): String
    private external fun nativeSum(a: Long, b: Long): Long

    fun version(): String = if (available) nativeVersion() else "unavailable ($loadError)"
    fun echo(text: String): String = if (available) nativeEcho(text) else "ERROR: $loadError"
    fun sum(a: Long, b: Long): Long = if (available) nativeSum(a, b) else -1L
}
