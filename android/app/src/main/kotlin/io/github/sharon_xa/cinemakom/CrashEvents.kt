package io.github.sharon_xa.cinemakom

import io.sentry.SentryEvent
import io.sentry.SentryLevel
import io.sentry.protocol.DebugImage
import io.sentry.protocol.DebugMeta
import io.sentry.protocol.Mechanism
import io.sentry.protocol.SentryException
import io.sentry.protocol.SentryStackFrame
import io.sentry.protocol.SentryStackTrace
import java.util.Date
import java.util.UUID

/**
 * The reports Sentry doesn't make itself: Dart's errors, a start that died
 * before Sentry was up, and what the system says about the app's last exits
 * (docs/CRASHES.md C3). No Android classes here: its tests run on the PC.
 */
object CrashEvents {
    private const val FRAMES = 100

    // #3      _HomeState.build (package:cinemakom/features/home.dart:12:5)
    private val dartFrame = Regex("""^#\d+\s+(.+?) \((.+?)(?::(\d+))?(?::(\d+))?\)$""")

    // at a.b.Class.method(File.kt:12), also (Native Method), (Unknown Source:3)
    private val javaFrame = Regex("""^at (?:.*/)?([^/(]+)\.([^.(]+)\((.*?)(?::(\d+))?\)$""")

    /** [trace] is Dart's or Java's, as in the start record. */
    fun of(
        type: String,
        trace: List<String>,
        how: String,
        handled: Boolean,
        level: SentryLevel,
        at: Date = Date(),
    ) = SentryEvent(at).apply {
        this.level = level
        // The deepest cause's lines: [type] is that one's. A widget deep in
        // the tree has over a thousand; the top ones say where it was.
        val from = trace.indexOfLast { it.trim().startsWith("caused by ") } + 1
        val frames = trace.drop(from).map { it.trim() }.mapNotNull(::frame).take(FRAMES)
        // A dot only in a Java class (`java.lang.Error`), not in Dart's types.
        val java = trace.any { javaFrame.matches(it.trim()) }
        exceptions = listOf(
            SentryException().apply {
                this.type = if (java) type.substringAfterLast('.') else type
                if (java) module = type.substringBeforeLast('.', "").ifEmpty { null }
                mechanism = Mechanism().apply {
                    this.type = how
                    isHandled = handled
                }
                // Sentry wants the crashing frame last.
                if (frames.isNotEmpty()) stacktrace = SentryStackTrace(frames.reversed())
            },
        )
    }

    /**
     * Puts what really went wrong last, which names the report, when Android
     * wrapped it ("Unable to start activity"). Sentry does this itself, but
     * not on Android 7. Theirs is last already: nothing changes.
     */
    fun causeLast(exceptions: List<SentryException>): List<SentryException> {
        val last = exceptions.lastOrNull() ?: return exceptions
        val thrownBy = last.stacktrace?.frames?.lastOrNull()?.module.orEmpty()
        return if (exceptions.size > 1 && last.type == "RuntimeException" &&
            thrownBy.startsWith("android.app.")
        ) exceptions.reversed() else exceptions
    }

    /**
     * Which of R8's mappings turns `zn.b0` back into our Kotlin's names: the
     * one of the version that crashed, perhaps not this one. The ID is made
     * from the version, and tool/crash_symbols.py uploads the release's
     * mapping under the same (C7).
     */
    fun nameMapping(event: SentryEvent) {
        val others = event.debugMeta?.images.orEmpty().filter { it.type != DebugImage.PROGUARD }
        val mapping = event.release?.let { release ->
            DebugImage().apply {
                type = DebugImage.PROGUARD
                uuid = "${UUID.nameUUIDFromBytes(release.toByteArray())}"
            }
        }
        event.debugMeta = DebugMeta().apply { images = others + listOfNotNull(mapping) }
    }

    fun frame(line: String): SentryStackFrame? {
        dartFrame.find(line)?.let { m ->
            val (function, file, row, column) = m.destructured
            return SentryStackFrame().apply {
                platform = "dart"
                this.function = function
                absPath = file
                filename = file.substringAfterLast('/')
                lineno = row.toIntOrNull()
                colno = column.toIntOrNull()
                isInApp = file.startsWith("package:cinemakom/")
            }
        }
        javaFrame.find(line)?.let { m ->
            val (owner, function, file, row) = m.destructured
            return SentryStackFrame().apply {
                platform = "java"
                module = owner
                this.function = function
                filename = file
                lineno = row.toIntOrNull()
                isInApp = owner.startsWith("io.github.sharon_xa.")
                isNative = file == "Native Method"
            }
        }
        return null
    }

    /** What the start record says about [last], a start that never got as far
     * as Sentry; `null` when Sentry had it, or it was sent already. */
    fun ofStart(last: Start, systemKnows: Boolean): SentryEvent? {
        if (last.reported) return null
        val at = Date(last.endedAt ?: return null)
        last.failed?.let {
            return of(it, last.trace, "main", false, SentryLevel.FATAL, at)
        }
        if (!last.beforeSentry) return null
        last.crash?.let {
            return of(it.substringBefore(' '), last.trace, "start", false, SentryLevel.FATAL, at)
        }
        // Gone within milliseconds of being made, before anyone could close
        // it. From Android 11 the system says why ([exit]).
        return if (systemKnows) null
        else of("StartEnded", emptyList(), "start", false, SentryLevel.FATAL, at)
    }

    /** What the record knows of [last], for a person who pressed Send report
     * with automatic reports off: Sentry wasn't there to catch it. */
    fun asked(last: Start): SentryEvent = of(
        last.failed ?: last.crash?.substringBefore(' ') ?: when (last.died) {
            Start.NATIVE -> "NativeCrash"
            Start.ANR -> "ApplicationNotResponding"
            Start.JAVA -> "JavaCrash"
            else -> "StartEnded"
        },
        last.trace,
        "asked",
        false,
        SentryLevel.FATAL,
        Date(last.endedAt ?: last.startedAt ?: 0),
    )

    /** `android.app.ApplicationExitInfo`'s reasons. */
    const val SIGNALED = 2
    const val LOW_MEMORY = 3
    const val JAVA_CRASH = 4
    const val NATIVE_CRASH = 5
    const val ANR = 6
    const val NOT_INITIALIZED = 7
    const val ON_SCREEN = 100
    private const val SIGKILL = 9

    /**
     * What to call an exit Sentry doesn't report itself, or `null`: it does
     * (an ANR, a native crash the system kept the trace of), or it's normal.
     * [start] is that run's record; 3.1.1 and older had none.
     */
    fun exit(
        reason: Int,
        status: Int,
        importance: Int,
        hasTrace: Boolean,
        saysLowMemory: Boolean,
        start: Start?,
    ): String? = when (reason) {
        // Behind another app it's normal.
        LOW_MEMORY -> if (importance == ON_SCREEN) "LowMemoryKill" else null
        // Devices that can't tell a low-memory kill say only this.
        SIGNALED ->
            if (importance == ON_SCREEN && status == SIGKILL && !saysLowMemory) "Killed" else null
        NOT_INITIALIZED -> "NotInitialized"
        NATIVE_CRASH ->
            if (!hasTrace && (start == null || start.beforeSentry)) "NativeCrash" else null
        // Ours had no way to keep the trace.
        JAVA_CRASH -> if (start == null) "JavaCrash" else null
        else -> null
    }
}
