package io.github.sharon_xa.cinemakom

import android.app.ActivityManager
import android.content.Context
import android.os.Build
import androidx.annotation.RequiresApi
import io.sentry.Sentry
import kotlin.math.abs

/**
 * Whether the next thing on screen is the recovery screen instead of Flutter
 * (docs/CRASHES.md §5.2): the app's last two starts ended badly.
 */
object Recovery {
    private const val DAY = 24 * 3_600_000L

    /** [starts], oldest first, are the ones a person saw before this one. */
    fun needed(starts: List<Start>, version: String, now: Long): Boolean {
        val two = starts.takeLast(2)
        return two.size == 2 && two.all {
            it.wentBadly && it.version == version &&
                abs(now - (it.startedAt ?: return false)) <= DAY
        }
    }

    /**
     * Looks at the starts before [record]'s. A crash the last one couldn't
     * write down itself (native code, an ANR) is added to its file first, for
     * this look and the next.
     */
    fun look(app: Context, record: StartRecord, last: Start): Boolean {
        val sentrySaw = CrashReports.started && Sentry.isCrashedLastRun() == true
        if (last.mayHaveDied) {
            val how = if (Build.VERSION.SDK_INT >= 30) systemSays(app, last)
            else if (sentrySaw) Start.NATIVE else null
            how?.let { last.file?.let(::StartRecord)?.write("died", it) }
        }
        return needed(record.earlier(), CrashReports.VERSION, System.currentTimeMillis())
    }

    @RequiresApi(30)
    private fun systemSays(app: Context, last: Start): String? =
        (app.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager)
            .getHistoricalProcessExitReasons(null, 0, 10)
            // Newest first: the one that ended [last] is the first after it.
            .lastOrNull { it.timestamp >= (last.processAt ?: Long.MAX_VALUE) }
            ?.let { howItDied(it.reason, it.status) }

    /** `null` for a normal end, or one we can't explain: never counted. */
    fun howItDied(reason: Int, status: Int): String? = when (reason) {
        CrashEvents.JAVA_CRASH -> Start.JAVA
        CrashEvents.NATIVE_CRASH -> Start.NATIVE
        // Where Android's own crash catcher didn't get to it: SIGILL,
        // SIGABRT, SIGBUS, SIGFPE, SIGSEGV.
        CrashEvents.SIGNALED -> if (status in setOf(4, 6, 7, 8, 11)) Start.NATIVE else null
        CrashEvents.ANR -> Start.ANR
        CrashEvents.NOT_INITIALIZED -> Start.JAVA
        else -> null
    }
}
