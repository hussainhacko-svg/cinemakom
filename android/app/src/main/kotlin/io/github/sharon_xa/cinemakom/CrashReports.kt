package io.github.sharon_xa.cinemakom

import android.app.ActivityManager
import android.app.Application
import android.content.Context
import android.os.Build
import android.util.Log
import androidx.annotation.RequiresApi
import io.sentry.Sentry
import io.sentry.SentryEvent
import io.sentry.SentryLevel
import io.sentry.SentryOptions
import io.sentry.android.core.SentryAndroid
import java.io.File
import java.util.Date
import kotlin.concurrent.thread

/**
 * Catches crashes with Sentry's SDK (docs/CRASHES.md §5). Every report, Dart's
 * too, goes through [prepare]: there's one place that decides what leaves.
 *
 * Off unless the build has an address (`--dart-define=CRASH_REPORTS=…`): no
 * release has one until the relay is up (C6).
 */
object CrashReports {
    var started = false
        private set
    private lateinit var app: Application
    private var record: StartRecord? = null
    private val processStart = System.currentTimeMillis()
    private val updatedAt by lazy {
        app.packageManager.getPackageInfo(app.packageName, 0).lastUpdateTime
    }

    /** Before Flutter and every plugin. Never throws. */
    fun start(app: Application, record: StartRecord?, last: Start?) {
        if (BuildConfig.CRASH_REPORTS.isEmpty()) return
        this.app = app
        this.record = record
        try {
            val from = System.nanoTime()
            SentryAndroid.init(app, ::configure)
            started = Sentry.isEnabled()
            Log.i("cinemakom", "crash reports: ${(System.nanoTime() - from) / 1_000_000} ms")
        } catch (e: Throwable) {
            Log.w("cinemakom", "no crash reports", e)
        }
        if (!started) return
        thread(name = "last-exits", isDaemon = true) {
            try {
                last?.let(::reportStart)
                if (Build.VERSION.SDK_INT >= 30) reportExits()
            } catch (e: Throwable) {
                Log.w("cinemakom", "can't read the last exits", e)
            }
        }
    }

    private fun configure(o: io.sentry.android.core.SentryAndroidOptions) {
        o.dsn = BuildConfig.CRASH_REPORTS
        o.beforeSend = SentryOptions.BeforeSendCallback { event, _ -> prepare(event) }
        // The system's own records: a native crash with every thread, and
        // those of runs before this version was installed (§3).
        o.isTombstoneEnabled = true
        o.isReportHistoricalTombstones = true
        o.isReportHistoricalAnrs = true
        o.maxCacheItems = 10
        // Crashes only: nothing about how the app is used, and no work for it.
        o.isEnableAutoSessionTracking = false
        o.isSendClientReports = false
        o.isEnableActivityLifecycleBreadcrumbs = false
        o.isEnableAppLifecycleBreadcrumbs = false
        o.isEnableSystemEventBreadcrumbs = false
        o.isEnableAppComponentBreadcrumbs = false
        o.isEnableNetworkEventBreadcrumbs = false
        o.isEnableUserInteractionBreadcrumbs = false
        o.isEnableAutoActivityLifecycleTracing = false
        o.isEnableFramesTracking = false
        o.isEnablePerformanceV2 = false
        o.isEnableRootCheck = false
    }

    /**
     * The last thing before a report is saved to be sent. Takes out what can
     * hold a title, a path or who it is (C4 replaces this with the list of
     * what may stay), and says how far that run of the app had got.
     */
    private fun prepare(event: SentryEvent): SentryEvent {
        event.user = null
        event.request = null
        event.serverName = null
        event.message = null
        event.breadcrumbs = null
        event.setExtras(null)
        event.contexts.device?.apply {
            id = null
            name = null
        }
        event.exceptions?.let { all ->
            all.forEach { it.value = null }
            event.exceptions = CrashEvents.causeLast(all)
        }

        val at = event.timestamp?.time ?: return event
        val start = startAt(at)
        start?.lastStep?.let { event.setTag("step", it) }
        start?.startedAt?.let { event.setTag("seconds", "${(at - it) / 1000}") }
        if (start?.version != null) {
            event.release = "${app.packageName}@${start.version}"
            event.dist = start.version.substringAfter('+')
        } else if (at < updatedAt) {
            // An older version's, and nothing says which.
            event.release = null
            event.dist = null
        } else {
            return event
        }
        event.contexts.app?.apply {
            appVersion = start?.version?.substringBefore('+')
            appBuild = start?.version?.substringAfter('+')
        }
        return event
    }

    /** The record of the run that was going at [time]. */
    private fun startAt(time: Long): Start? {
        val current = record?.file ?: return null
        if (time >= processStart) return Start.read(current)
        return current.parentFile?.listFiles().orEmpty()
            .filter { it != current }
            .mapNotNull(Start::read)
            .filter { (it.processAt ?: Long.MAX_VALUE) <= time }
            .maxByOrNull { it.processAt!! }
    }

    private fun reportStart(last: Start) {
        val event = CrashEvents.ofStart(last, systemKnows = Build.VERSION.SDK_INT >= 30) ?: return
        Sentry.captureEvent(event)
        // Work behind the app may start next, and leaves no record itself.
        last.file?.let { StartRecord(it).write("reported", "later") }
    }

    /** Exits since the last look that Sentry doesn't report itself. */
    @RequiresApi(30)
    private fun reportExits() {
        val seen = File(app.noBackupFilesDir, "exits-seen")
        val before = try {
            seen.readText().trim().toLong()
        } catch (_: Exception) {
            0L
        }
        val exits = (app.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager)
            .getHistoricalProcessExitReasons(null, 0, 0)
            .filter { it.timestamp > before }
        if (exits.isEmpty()) return
        // First, so an exit that breaks this can't do it at every start.
        seen.writeText("${exits.maxOf { it.timestamp }}")
        for (e in exits.take(MOST_EXITS)) {
            val name = CrashEvents.exit(
                e.reason,
                e.status,
                e.importance,
                hasTrace = Build.VERSION.SDK_INT >= 31 && try {
                    e.traceInputStream?.use { true } ?: false
                } catch (_: Exception) {
                    false
                },
                saysLowMemory = ActivityManager.isLowMemoryKillReportSupported(),
                start = startAt(e.timestamp),
            ) ?: continue
            Sentry.captureEvent(
                CrashEvents.of(
                    name,
                    emptyList(),
                    "exit",
                    handled = false,
                    SentryLevel.FATAL,
                    Date(e.timestamp),
                ).apply { if (e.rss > 0) setTag("memory_mb", "${e.rss / 1024}") },
            )
        }
    }

    /** From Dart (`CrashReports` in crash_reports.dart). */
    fun dartError(type: String, stack: String, handled: Boolean, fatal: Boolean) {
        if (!started) return
        Sentry.captureEvent(
            CrashEvents.of(
                type,
                stack.lines(),
                if (fatal) "main" else "dart",
                handled,
                if (fatal) SentryLevel.FATAL else SentryLevel.ERROR,
            ),
        )
        // Or the next start would send what the record says of it again.
        if (fatal) record?.write("reported", "now")
    }

    private const val MOST_EXITS = 5
}
