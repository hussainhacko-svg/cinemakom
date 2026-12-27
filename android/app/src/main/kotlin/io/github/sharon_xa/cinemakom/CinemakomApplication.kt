package io.github.sharon_xa.cinemakom

import android.app.Application
import android.content.Context
import android.os.Looper
import android.util.Log
import java.io.File

/**
 * Runs before every content provider, plugin and Flutter: opens the start
 * record and catches Java exceptions from the first moment
 * (docs/CRASHES.md §5.1).
 */
class CinemakomApplication : Application() {
    override fun attachBaseContext(base: Context) {
        super.attachBaseContext(base)
        try {
            // Not backed up: restored on a new phone, it would look like that
            // phone's own crash.
            val (opened, last) = StartRecord.open(
                File(base.noBackupFilesDir, "starts"),
                CrashReports.VERSION,
            )
            record = opened
            lastStart = last
            Log.i("cinemakom", "last start: ${last ?: "none"}")
        } catch (e: Throwable) {
            Log.w("cinemakom", "no start record", e)
        }
        val before = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, error ->
            record?.crash(error, thread === Looper.getMainLooper().thread)
            // Android's own: it logs the crash and ends the app.
            before?.uncaughtException(thread, error)
        }
        startStep("process")
        // Android creates the content providers next, then calls onCreate.
        startStep("providers")
    }

    override fun onCreate() {
        super.onCreate()
        startStep(Start.SENTRY)
        CrashReports.start(this, record, lastStart)
        try {
            val opened = record
            val last = lastStart
            if (opened != null && last != null) {
                recover = CrashTest.recovery && Recovery.look(this, opened, last)
                last.file?.let { lastStart = Start.read(it) }
            }
        } catch (e: Throwable) {
            Log.w("cinemakom", "can't tell how the last start ended", e)
        }
        startStep(Start.READY)
    }

    companion object {
        var record: StartRecord? = null
            private set
        var lastStart: Start? = null
            private set

        /** The next activity is the recovery screen (`Recovery.kt`), until
         * the person presses Try again. */
        var recover = false

        fun startStep(name: String) {
            record?.write("step", name)
            CrashTest.at(name)
        }

        /** For Dart's `main` (`StartRecord.fromArgs` in start_record.dart). */
        fun dartArgs(): List<String> = listOfNotNull(
            record?.let { "--start-record=${it.file.path}" },
            lastStart?.let { "--last-start=$it" },
            CrashReports.state?.let { "--crash-reports=$it" },
        )
    }
}
