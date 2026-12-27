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
    private val wanted: String by lazy { property("debug.cinemakom.crash") }

    /** The same crash can be reported again and again: the test repeats them. */
    val unlimited: Boolean by lazy { property("debug.cinemakom.crash.unlimited") == "1" }

    /** Off for the tests that crash many starts in a row. */
    val recovery: Boolean by lazy { property("debug.cinemakom.crash.recovery") != "0" }

    private fun property(name: String) = Runtime.getRuntime().exec(arrayOf("getprop", name))
        .inputStream.bufferedReader().readText().trim()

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
