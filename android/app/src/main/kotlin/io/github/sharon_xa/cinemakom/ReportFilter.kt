package io.github.sharon_xa.cinemakom

import io.sentry.Breadcrumb
import io.sentry.SentryEvent
import io.sentry.SentryLevel
import io.sentry.protocol.App
import io.sentry.protocol.DebugImage
import io.sentry.protocol.DebugMeta
import io.sentry.protocol.Device
import io.sentry.protocol.Mechanism
import io.sentry.protocol.OperatingSystem
import io.sentry.protocol.SentryException
import io.sentry.protocol.SentryStackFrame
import io.sentry.protocol.SentryStackTrace
import io.sentry.protocol.SentryThread
import java.util.Date

/**
 * What a crash report may hold (docs/CRASHES.md §5.3). Everything that's
 * allowed is copied, and the rest is gone: a field a new Sentry version adds
 * doesn't leave by itself. The relay has the same list (C6).
 *
 * No Android classes here: its tests run on the PC.
 */
object ReportFilter {
    /** Tags of ours. */
    private val tags = setOf("step", "seconds", "memory_mb", "ui", "apk", "language", "commit", "low_ram")

    /** Threads whose names say something; others can hold a server's or a
     * file's name (OkHttp's do). */
    private val threads = Regex(
        "main|[0-9]+\\.(ui|raster|io|platform|profiler)|io\\.flutter.*|Dart.*|DartWorker.*|" +
            "ExoPlayer:[A-Za-z:]+|RenderThread|Binder:.*|HwBinder:.*|FinalizerDaemon|" +
            "FinalizerWatchdogDaemon|ReferenceQueueDaemon|HeapTaskDaemon|Signal Catcher|" +
            "WM\\.task-[0-9]+|MediaCodec.*|CodecLooper|AudioTrack.*|mali-.*|Jit thread.*",
    )

    /** The words of a note (`ReportNote` in crash_reports.dart, whose test
     * compares the two). A detail is one of [details] or a number. */
    val notes = setOf(
        "app", "page", "player", "phase", "quality", "engine", "recover",
        "network", "http", "download", "memory",
    )
    val details = setOf(
        // app
        "detached", "resumed", "inactive", "hidden", "paused",
        // page
        "language", "home", "search", "library", "downloads", "settings", "title",
        "list", "watch", "log", "other",
        // player, engine
        "open", "close", "error",
        // phase
        "loading", "ready", "recovering", "failed", "ended",
        // network
        "unknown", "reachable", "noNetwork", "unreachable",
        // download
        "queued", "running", "checking", "complete",
    )

    fun allowedNote(note: String): Boolean {
        val words = note.split(' ')
        return words.first() in notes && words.size <= 3 && words.drop(1).all { word ->
            word in details || (word.length in 1..6 && word.all(Char::isDigit))
        }
    }

    fun only(event: SentryEvent, start: Start?) {
        event.user = null
        event.request = null
        event.serverName = null
        event.message = null
        event.logger = null
        event.transaction = null
        event.setModules(null)
        event.unknown = null
        event.setExtras(null)
        event.setTags(event.tags?.filterKeys { it in tags })
        // Sentry's own groups for ANRs, never ours.
        event.fingerprints = event.fingerprints?.filter { it == "{{ default }}" || it.endsWith("-anr") }
            ?.ifEmpty { null }

        val contexts = event.contexts
        val device = contexts.device?.let(::device)
        val system = contexts.operatingSystem?.let(::system)
        val app = contexts.app?.let(::app)
        for (key in contexts.keys().toList()) contexts.remove(key)
        device?.let(contexts::setDevice)
        system?.let(contexts::setOperatingSystem)
        app?.let(contexts::setApp)

        event.exceptions = event.exceptions?.map(::exception)?.let(CrashEvents::causeLast)
        event.threads = event.threads?.map(::thread)
        event.debugMeta = event.debugMeta?.let { meta ->
            DebugMeta().apply { images = meta.images?.map(::image) }
        }
        event.breadcrumbs = start?.notes?.filter { allowedNote(it.second) }?.takeLast(MOST_NOTES)
            ?.map { (time, note) ->
                Breadcrumb(Date(time)).apply {
                    category = note.substringBefore(' ')
                    message = note
                    level = SentryLevel.INFO
                }
            }
    }

    private fun device(d: Device) = Device().apply {
        manufacturer = short(d.manufacturer)
        brand = short(d.brand)
        model = short(d.model)
        archs = d.archs?.map { short(it)!! }?.toTypedArray()
        memorySize = d.memorySize
        freeMemory = d.freeMemory
        isLowMemory = d.isLowMemory
        storageSize = d.storageSize
        freeStorage = d.freeStorage
        isSimulator = d.isSimulator
    }

    private fun system(o: OperatingSystem) = OperatingSystem().apply {
        name = short(o.name)
        version = short(o.version)
    }

    private fun app(a: App) = App().apply {
        appVersion = short(a.appVersion)
        appBuild = short(a.appBuild)
        inForeground = a.inForeground
    }

    private fun exception(e: SentryException) = SentryException().apply {
        type = e.type?.takeIf(name::matches) ?: "Error"
        module = e.module?.takeIf(name::matches)
        threadId = e.threadId
        mechanism = e.mechanism?.let { m ->
            Mechanism().apply {
                type = short(m.type)
                isHandled = m.isHandled
                // Not which wraps which: Sentry would name the report after
                // the outermost, a RuntimeException, not the cause.
                // Which signal: SIGSEGV, 11, SEGV_MAPERR. Never its address.
                (m.meta?.get("signal") as? Map<*, *>)?.let { signal ->
                    meta = mapOf(
                        "signal" to signal.filter { (key, value) ->
                            key in setOf("number", "code", "name", "code_name") &&
                                (value is Number || (value as? String)?.matches(name) == true)
                        },
                    )
                }
            }
        }
        stacktrace = e.stacktrace?.let(::trace)
    }

    private fun thread(t: SentryThread) = SentryThread().apply {
        id = t.id
        name = t.name?.takeIf(threads::matches)
        isCrashed = t.isCrashed
        isCurrent = t.isCurrent
        isMain = t.isMain
        state = t.state?.takeIf(ReportFilter.name::matches)
        stacktrace = t.stacktrace?.let(::trace)
    }

    /** Without the registers: they hold pieces of memory. */
    private fun trace(s: SentryStackTrace) = SentryStackTrace(
        s.frames?.takeLast(MOST_FRAMES)?.map(::frame),
    ).apply {
        snapshot = s.snapshot
        instructionAddressAdjustment = s.instructionAddressAdjustment
    }

    private fun frame(f: SentryStackFrame) = SentryStackFrame().apply {
        function = f.function?.take(300)
        module = f.module?.take(300)
        filename = base(f.filename)
        lineno = f.lineno
        colno = f.colno
        // `package:cinemakom/…`; a real path never.
        absPath = f.absPath?.takeIf { it.startsWith("package:") || it.startsWith("dart:") }
        setPackage(base(f.getPackage()))
        platform = short(f.platform)
        isInApp = f.isInApp
        isNative = f.isNative
        imageAddr = f.imageAddr
        symbolAddr = f.symbolAddr
        instructionAddr = f.instructionAddr
        addrMode = short(f.addrMode)
    }

    private fun image(i: DebugImage) = DebugImage().apply {
        type = short(i.type)
        uuid = short(i.uuid)
        debugId = short(i.debugId)
        codeId = short(i.codeId)
        debugFile = base(i.debugFile)
        codeFile = base(i.codeFile)
        imageAddr = i.imageAddr
        setImageSize(i.imageSize)
        arch = short(i.arch)
    }

    /** The library's own name, if it's named like code: its folder has a
     * random part, made when the app was installed. An ANR's trace has
     * `base.apk (offset 0x5c000)` or `base.apk!libapp.so (offset …)`. */
    fun base(path: String?): String? =
        path?.substringBefore(" (offset ")?.substringAfterLast('/')?.substringAfterLast('!')
            ?.take(120)?.takeIf(file::matches)

    private val file = Regex("[A-Za-z0-9_.+@:$\\[\\]-]+")

    private fun short(text: String?): String? = text?.take(80)

    /** A class, a signal, a state. A message doesn't fit. */
    private val name = Regex("[A-Za-z0-9_$.<>?]{1,80}(, [A-Za-z0-9_$.<>?]{1,80}){0,3}")

    /** Too big: first the threads that didn't crash, then half the trace. */
    fun fit(event: SentryEvent, size: (SentryEvent) -> Int) {
        if (size(event) <= MOST_BYTES) return
        event.threads = event.threads?.filter {
            it.isCrashed == true || it.isMain == true || it.isCurrent == true || it.name == "main"
        }
        if (size(event) <= MOST_BYTES) return
        for (s in event.exceptions.orEmpty().map { it.stacktrace } +
            event.threads.orEmpty().map { it.stacktrace }) {
            s?.frames = s?.frames?.takeLast(MOST_FRAMES / 4)
        }
        if (size(event) <= MOST_BYTES) return
        event.threads = null
        event.breadcrumbs = null
    }

    private const val MOST_NOTES = 50
    private const val MOST_FRAMES = 100
    const val MOST_BYTES = 200_000
}
