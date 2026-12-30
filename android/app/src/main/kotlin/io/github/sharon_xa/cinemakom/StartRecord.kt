package io.github.sharon_xa.cinemakom

import java.io.File
import java.io.FileOutputStream

/**
 * What one start of the app got through, in a small file (docs/CRASHES.md
 * §5.1), so the next start can tell where the last one ended.
 *
 * Kotlin writes the steps up to the plugins and an uncaught Java exception;
 * Dart gets [file]'s path and writes the rest (`start_record.dart`, the same
 * format). A step is written when it begins: the last one is what was running
 * when the app died. Lines go to the system at once but aren't forced to the
 * disk: they outlive the app, not a power cut.
 *
 * One line each: the time in ms, a word, and what it's about. A line that
 * starts with a tab belongs to the one before it (a stack trace).
 *
 * No Android classes here: its tests run on the PC (`src/test`).
 */
class StartRecord(val file: File) {
    /** Never throws: the record must not be what breaks the start. */
    fun write(kind: String, about: String, trace: List<String> = emptyList()) {
        try {
            val text = buildString {
                append(System.currentTimeMillis()).append(' ').append(kind)
                append(' ').append(about).append('\n')
                for (line in trace) append('\t').append(line).append('\n')
            }
            FileOutputStream(file, true).use { it.write(text.toByteArray()) }
        } catch (_: Throwable) {
        }
    }

    /** An uncaught exception: its class and where, never its message, which
     * can hold a title or a path (§5.3). Named after what caused it: Android
     * wraps what a start throws in a `RuntimeException`. */
    fun crash(error: Throwable, onMainThread: Boolean) {
        val chain = try {
            causes(error)
        } catch (_: Throwable) {
            listOf(error)
        }
        write(
            "crash",
            "${chain.last().javaClass.name} ${if (onMainThread) "main" else "other"}",
            try {
                traceOf(chain)
            } catch (_: Throwable) {
                emptyList()
            },
        )
    }

    /** The starts before this one that a person saw, oldest first. */
    fun earlier(): List<Start> = numbered(file.parentFile)
        .filter { it.second != file }
        .mapNotNull { (_, f) -> Start.read(f) }
        .filterNot { it.isNotAStart }

    companion object {
        private fun numbered(dir: File?) = dir?.listFiles().orEmpty()
            .mapNotNull { f -> f.nameWithoutExtension.toIntOrNull()?.let { it to f } }
            .sortedBy { it.first }

        /** Files kept, this start's included. */
        const val KEPT = 6
        private const val FRAMES = 100
        private const val CAUSES = 5

        /**
         * This start's record in [dir], and the last start's, if any. Files
         * are numbered: a TV's clock can start in 1970, so a time can't order
         * them. Starts that were only work behind the app (a download) or
         * the recovery screen are dropped, or they'd push out the others.
         */
        fun open(dir: File, version: String): Pair<StartRecord, Start?> {
            dir.mkdirs()
            val files = numbered(dir)
            val next = (files.lastOrNull()?.first ?: 0) + 1
            val starts = files.map { (_, f) -> f to Start.read(f) }
            val (seen, behind) = starts.partition { (_, s) -> s != null && !s.isNotAStart }
            (behind + seen.dropLast(KEPT - 1)).forEach { (f, _) -> f.delete() }
            val record = StartRecord(File(dir, "$next.txt"))
            record.write("version", version)
            return record to seen.lastOrNull()?.second
        }

        /** [error] and its causes, the deepest last. Causes can loop. */
        fun causes(error: Throwable): List<Throwable> =
            generateSequence(error) { it.cause }.take(CAUSES).toList()

        fun traceOf(chain: List<Throwable>): List<String> = chain.flatMapIndexed { i, e ->
            listOf(if (i == 0) e.javaClass.name else "caused by ${e.javaClass.name}") +
                e.stackTrace.take(FRAMES).map { "at $it" }
        }
    }
}

/** A [StartRecord] read back. */
class Start(
    val version: String?,
    /** The steps since the app was last opened, in order. */
    val steps: List<String>,
    /** The Java exception that ended it (`java.lang.Error main`). */
    val crash: String?,
    /** The Dart error that ended `main()` before it could draw the app. */
    val failed: String?,
    /** Where [crash] or [failed] happened, line by line. */
    val trace: List<String> = emptyList(),
    /** [failed] or [crash] has been handed to the crash reports. */
    val reported: Boolean = false,
    /** When the process began, when the app was last opened, and the last
     * thing written. */
    val processAt: Long? = null,
    val startedAt: Long? = null,
    val endedAt: Long? = null,
    val file: File? = null,
    /** What happened in the app, in fixed words, and when (`ReportNote` in
     * crash_reports.dart). */
    val notes: List<Pair<Long, String>> = emptyList(),
    /** What the next start found out: [NATIVE], [ANR] or [JAVA]
     * (`Recovery.kt`). */
    val died: String? = null,
) {
    /** Where it had got to. The first frame is only told once it's on
     * screen: on a fast phone the parts after it have begun by then, and the
     * last of those says more. */
    val lastStep: String?
        get() = steps.lastOrNull { it != FIRST_FRAME || steps.getOrNull(steps.indexOf(it) - 1) == RUN }
            ?: steps.lastOrNull()

    /** It died before Sentry could catch anything (`CrashReports.kt`). */
    val beforeSentry: Boolean
        get() = lastStep in listOf("process", "providers", SENTRY)

    /** The process was up and nobody opened the app: a download's work. One
     * that died earlier than [READY] may be a start that never got there. */
    val onlyBehind: Boolean
        get() = lastStep == READY && crash == null && failed == null

    /** Nothing was started: work behind the app, or the recovery screen,
     * left as it was. The starts before it still count (§5.2). */
    val isNotAStart: Boolean
        get() = onlyBehind || (lastStep == RECOVERY && crash == null)

    /** Ended without running well for 30 s, and nothing here says why. */
    val mayHaveDied: Boolean
        get() = crash == null && failed == null && died == null &&
            HEALTHY !in steps && !isNotAStart

    /**
     * A crash, an ANR or a failed `main()` before the app had run well for
     * 30 s (§5.2). Not one in a download's work behind the app, and not one
     * of the recovery screen's own: it would come back for ever.
     */
    val wentBadly: Boolean
        get() = (crash != null || failed != null || died != null) &&
            HEALTHY !in steps && lastStep != READY && lastStep != RECOVERY

    /** For the activity log: `3.1.1+5031, last step plugins, crash …`. */
    override fun toString() = listOfNotNull(
        version ?: "unknown version",
        "last step ${lastStep ?: "none"}",
        crash?.let { "crash $it" },
        failed?.let { "failed $it" },
        died?.let { "died $it" },
    ).joinToString(", ")

    companion object {
        const val SENTRY = "sentry"
        const val READY = "ready"
        const val ACTIVITY = "activity"
        const val RECOVERY = "recovery"
        const val HEALTHY = "healthy"
        private const val RUN = "run"
        private const val FIRST_FRAME = "first-frame"

        const val NATIVE = "native"
        const val ANR = "anr"
        const val JAVA = "java"

        /** `null` when the file can't be read. Lines cut short by the app's
         * death are skipped. */
        fun read(file: File): Start? = try {
            parse(file.readLines(), file)
        } catch (_: Exception) {
            null
        }

        fun parse(lines: List<String>, file: File? = null): Start {
            var version: String? = null
            var crash: String? = null
            var failed: String? = null
            val steps = mutableListOf<String>()
            val trace = mutableListOf<String>()
            val notes = mutableListOf<Pair<Long, String>>()
            var reported = false
            var died: String? = null
            var processAt: Long? = null
            var startedAt: Long? = null
            var endedAt: Long? = null
            for (line in lines) {
                if (line.startsWith("\t")) {
                    trace += line.substring(1)
                    continue
                }
                val parts = line.split(' ', limit = 3)
                val time = parts[0].toLongOrNull()
                if (parts.size < 3 || time == null) continue
                val about = parts[2]
                processAt = processAt ?: time
                startedAt = startedAt ?: time
                // Written by the start after it.
                if (parts[1] != "reported" && parts[1] != "died") endedAt = time
                when (parts[1]) {
                    "version" -> version = about
                    "crash" -> {
                        crash = about
                        trace.clear()
                    }
                    "failed" -> {
                        failed = about
                        trace.clear()
                    }
                    "reported" -> reported = true
                    "died" -> died = about
                    "note" -> notes += time to about
                    "step" -> {
                        // Closed with Back and opened again in the same
                        // process: Dart starts over.
                        if (about == ACTIVITY) {
                            steps.clear()
                            failed = null
                            trace.clear()
                            reported = false
                            startedAt = time
                        }
                        steps += about
                    }
                }
            }
            return Start(
                version, steps, crash, failed, trace, reported,
                processAt, startedAt, endedAt, file, notes, died,
            )
        }
    }
}
