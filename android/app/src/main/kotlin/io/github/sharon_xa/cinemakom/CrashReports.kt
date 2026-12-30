package io.github.sharon_xa.cinemakom

import android.app.ActivityManager
import android.app.Application
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.annotation.RequiresApi
import io.sentry.Sentry
import io.sentry.SentryEvent
import io.sentry.SentryLevel
import io.sentry.SentryOptions
import io.sentry.android.core.SentryAndroid
import java.io.File
import java.io.StringWriter
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger

/**
 * Catches crashes with Sentry's SDK (docs/CRASHES.md §5). Every report, Dart's
 * too, goes through [prepare]: there's one place that decides what leaves.
 *
 * Off unless the build has an address (`--dart-define=CRASH_REPORTS=…`): no
 * release has one until the relay is up (C6).
 */
object CrashReports {
    @Volatile
    var started = false
        private set
    private val worker = Executors.newSingleThreadExecutor { work ->
        Thread(work, "crash-reports").apply { isDaemon = true }
    }

    /** There when the person turned reports off (Settings → Help). */
    private val off by lazy { File(app.noBackupFilesDir, "crash-reports-off") }

    /** When they were turned on again: what happened while they were off is
     * never sent, though Android remembers it. */
    private val since by lazy { File(app.noBackupFilesDir, "crash-reports-since") }
    private val waiting by lazy { File(app.cacheDir, "sentry") }
    private val limits by lazy { ReportLimits(File(app.noBackupFilesDir, "crash-reports-sent")) }
    private lateinit var app: Application
    private var record: StartRecord? = null
    private val processStart = System.currentTimeMillis()
    private val updatedAt by lazy {
        app.packageManager.getPackageInfo(app.packageName, 0).lastUpdateTime
    }

    /** Before Flutter and every plugin. Never throws. */
    fun start(app: Application, record: StartRecord?, last: Start?) {
        // The recovery screen asks for the language, address or not.
        this.app = app
        if (BuildConfig.CRASH_REPORTS.isEmpty()) return
        this.record = record
        try {
            if (off.exists()) return
            val from = System.nanoTime()
            ReportLimits.forgetOld(waiting)
            // The start sends what waits. After a crash within 2 s of the
            // last one it holds the app for it, 5 s at most.
            SentryAndroid.init(app, ::configure)
            started = Sentry.isEnabled()
            Log.i("cinemakom", "crash reports: ${(System.nanoTime() - from) / 1_000_000} ms")
        } catch (e: Throwable) {
            Log.w("cinemakom", "no crash reports", e)
        }
        if (!started) return
        worker.execute {
            try {
                last?.let(::reportStart)
                if (Build.VERSION.SDK_INT >= 30) reportExits()
            } catch (e: Throwable) {
                Log.w("cinemakom", "can't read the last exits", e)
            }
        }
    }

    /** For Dart's arguments: `null` when this build has nowhere to send. */
    val state: String?
        get() = when {
            BuildConfig.CRASH_REPORTS.isEmpty() -> null
            started -> "on"
            else -> "off"
        }

    /** Settings → Help. Off also deletes what was waiting to be sent. */
    fun turn(on: Boolean) {
        if (state == null) return
        worker.execute {
            try {
                if (on) {
                    if (off.exists()) since.writeText("${System.currentTimeMillis()}")
                    off.delete()
                    if (!started) start(app, record, null)
                } else {
                    off.writeText("")
                    started = false
                    Sentry.close()
                    waiting.deleteRecursively()
                }
            } catch (e: Throwable) {
                Log.w("cinemakom", "can't turn crash reports ${if (on) "on" else "off"}", e)
            }
        }
    }

    /** The recovery screen has a report to offer. */
    val canSend: Boolean get() = state != null

    /** While a person's own request is being sent: the time from which. */
    @Volatile
    private var asked: Long? = null
    private val passed = AtomicInteger()

    /**
     * The recovery screen's Send report: what waits is sent now. With
     * automatic reports off, the crash that led here is, and nothing else is
     * caught or kept. [done] says whether it left, on the main thread.
     */
    fun sendNow(last: Start?, online: Boolean, done: (Boolean) -> Unit) {
        worker.execute {
            val sent = try {
                if (off.exists()) sendAsked(last, online) else sendWaiting(online)
            } catch (e: Throwable) {
                Log.w("cinemakom", "the report wasn't sent", e)
                false
            }
            Log.i("cinemakom", "send report: ${if (sent) "sent" else "not sent"}")
            Handler(Looper.getMainLooper()).post { done(sent) }
        }
    }

    private fun sendWaiting(online: Boolean): Boolean {
        Sentry.flush(3000)
        if (nothingWaits()) return true
        if (!online) return false
        // Starting again is what makes it look at them.
        Sentry.close()
        SentryAndroid.init(app, ::configure)
        started = Sentry.isEnabled()
        return leaves()
    }

    private fun sendAsked(last: Start?, online: Boolean): Boolean {
        if (last == null || !online) return false
        try {
            asked = last.processAt ?: return false
            passed.set(0)
            SentryAndroid.init(app, ::configure)
            // Android 12+ kept a native crash's trace, or an ANR's, and
            // Sentry reads it: better than what the record has.
            if (Build.VERSION.SDK_INT >= 31 && last.died in listOf(Start.NATIVE, Start.ANR)) {
                waitFor(6000) { passed.get() > 0 }
            }
            if (passed.get() == 0) Sentry.captureEvent(CrashEvents.asked(last))
            return passed.get() > 0 && leaves()
        } finally {
            asked = null
            Sentry.close()
            waiting.deleteRecursively()
        }
    }

    private fun leaves(): Boolean {
        Sentry.flush(5000)
        return waitFor(12_000, ::nothingWaits)
    }

    private fun nothingWaits() = waiting.walk().none { it.extension == "envelope" }

    private fun waitFor(ms: Long, done: () -> Boolean): Boolean {
        val end = System.nanoTime() + ms * 1_000_000
        while (!done()) {
            if (System.nanoTime() > end) return false
            Thread.sleep(100)
        }
        return true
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
     * The last thing before a report is saved to be sent: says how far that
     * run of the app had got, keeps only what a report may hold, and drops
     * it when this crash, or enough others, was reported today.
     */
    private fun prepare(event: SentryEvent): SentryEvent? {
        val now = System.currentTimeMillis()
        val at = event.timestamp?.time ?: now
        // Off: one that was on its way as the person turned them off.
        val since = asked
        if (if (since != null) at < since else off.exists() || at < turnedOnAt(now)) return null
        val start = startAt(at)
        describe(event, at, start)
        CrashEvents.nameMapping(event)
        ReportFilter.only(event, start)
        val ended = at.takeIf { it < processStart }
        if (since == null && !CrashTest.unlimited && !limits.allow(ReportLimits.keyOf(event), ended)) return null
        ReportFilter.fit(event) { sizeOf(it) }
        passed.incrementAndGet()
        return event
    }

    /** 0 when they never were off, or the clock was ahead then. */
    private fun turnedOnAt(now: Long): Long = try {
        since.readText().trim().toLong().takeIf { it <= now } ?: 0
    } catch (_: Exception) {
        0
    }

    private fun describe(event: SentryEvent, at: Long, start: Start?) {
        start?.lastStep?.let { event.setTag("step", it) }
        start?.startedAt?.let { event.setTag("seconds", "${(at - it) / 1000}") }
        event.setTag("ui", ui)
        event.setTag("apk", File(app.applicationInfo.nativeLibraryDir).name)
        event.setTag("language", language)
        if (lowRam) event.setTag("low_ram", "yes")
        if (start?.version != null) {
            event.release = "${app.packageName}@${start.version}"
            event.dist = start.version.substringAfter('+')
            if (start.version == VERSION) event.setTag("commit", BuildConfig.COMMIT)
        } else if (at < updatedAt) {
            // An older version's, and nothing says which.
            event.release = null
            event.dist = null
        } else {
            return
        }
        event.contexts.app?.apply {
            appVersion = start?.version?.substringBefore('+')
            appBuild = start?.version?.substringAfter('+')
        }
    }

    private fun sizeOf(event: SentryEvent): Int = StringWriter().use {
        Sentry.getCurrentScopes().options.serializer.serialize(event, it)
        it.buffer.length
    }

    /** An Android Go class device: about 2 GB or less. */
    private val lowRam by lazy {
        (app.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager).isLowRamDevice
    }

    private val ui: String by lazy {
        when {
            app.isTvDevice() -> "tv"
            app.resources.configuration.smallestScreenWidthDp >= 600 -> "tablet"
            else -> "phone"
        }
    }

    /** The app's language, else the device's. Kept for before Flutter. */
    val language: String
        get() = try {
            languageFile.readText().trim().takeIf { it in setOf("ar", "en") }
        } catch (_: Exception) {
            null
        } ?: if (Locale.getDefault().language == "ar") "ar" else "en"

    private val languageFile by lazy { File(app.noBackupFilesDir, "app-language") }

    fun setLanguage(code: String) {
        worker.execute {
            try {
                if (language != code || !languageFile.exists()) languageFile.writeText(code)
            } catch (_: Exception) {
            }
        }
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
    const val VERSION = "${BuildConfig.VERSION_NAME}+${BuildConfig.VERSION_CODE}"
}
