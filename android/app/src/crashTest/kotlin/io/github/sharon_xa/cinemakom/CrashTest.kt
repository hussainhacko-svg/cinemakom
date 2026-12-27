package io.github.sharon_xa.cinemakom

import android.os.Process

/**
 * Crashes the app at a chosen step. Only in builds made with
 * `--dart-define=CRASH_TEST=true` (app/build.gradle.kts picks this folder over
 * `src/noCrashTest`); tool/check_no_crash_test.sh keeps it out of releases.
 *
 * `adb shell setprop debug.cinemakom.crash plugins:throw`, on every start
 * until it's set to `''`. Also `:signal` (a native crash), `:kill` and
 * `:freeze` (an ANR). Dart's
 * steps are in `lib/core/diagnostics/crash_test.dart`.
 */
object CrashTest {
    private val wanted: String by lazy {
        Runtime.getRuntime().exec(arrayOf("getprop", "debug.cinemakom.crash"))
            .inputStream.bufferedReader().readText().trim()
    }

    fun at(step: String) {
        if (wanted.substringBefore(':') != step) return
        when (wanted.substringAfter(':')) {
            // The message stands for private data: no report may hold it.
            "throw" -> throw IllegalStateException("SECRET-TITLE")
            "signal" -> Process.sendSignal(Process.myPid(), 11)
            "kill" -> Process.killProcess(Process.myPid())
            // Longer than Android waits before it says so.
            "freeze" -> Thread.sleep(25_000)
        }
        // The signal ends the app from another thread; go no further.
        Thread.sleep(5000)
    }
}
