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

    companion object {
        /** Files kept, this start's included. */
        const val KEPT = 6
        private const val FRAMES = 100
        private const val CAUSES = 5

        /**
         * This start's record in [dir], and the last start's, if any. Files
         * are numbered: a TV's clock can start in 1970, so a time can't order
         * them. Starts that were only work behind the app (a download) are
         * dropped, or they'd push out the ones a person saw.
         */
        fun open(dir: File, version: String): Pair<StartRecord, Start?> {
            dir.mkdirs()
            val files = dir.listFiles().orEmpty()
                .mapNotNull { f -> f.nameWithoutExtension.toIntOrNull()?.let { it to f } }
                .sortedBy { it.first }
            val next = (files.lastOrNull()?.first ?: 0) + 1
            val starts = files.map { (_, f) -> f to Start.read(f) }
            val (seen, behind) = starts.partition { (_, s) -> s != null && !s.onlyBehind }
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
) {
    val lastStep: String? get() = steps.lastOrNull()

    /** The process was up and nobody opened the app: a download's work. One
     * that died earlier than [READY] may be a start that never got there. */
    val onlyBehind: Boolean
        get() = lastStep == READY && crash == null && failed == null

    /** For the activity log: `3.1.1+5031, last step plugins, crash …`. */
    override fun toString() = listOfNotNull(
        version ?: "unknown version",
        "last step ${lastStep ?: "none"}",
        crash?.let { "crash $it" },
        failed?.let { "failed $it" },
    ).joinToString(", ")

    companion object {
        const val READY = "ready"
        const val ACTIVITY = "activity"

        /** `null` when the file can't be read. Lines cut short by the app's
         * death are skipped. */
        fun read(file: File): Start? = try {
            parse(file.readLines())
        } catch (_: Exception) {
            null
        }

        fun parse(lines: List<String>): Start {
            var version: String? = null
            var crash: String? = null
            var failed: String? = null
            val steps = mutableListOf<String>()
            for (line in lines) {
                if (line.startsWith("\t")) continue
                val parts = line.split(' ', limit = 3)
                if (parts.size < 3 || parts[0].toLongOrNull() == null) continue
                val about = parts[2]
                when (parts[1]) {
                    "version" -> version = about
                    "crash" -> crash = about
                    "failed" -> failed = about
                    "step" -> {
                        // Closed with Back and opened again in the same
                        // process: Dart starts over.
                        if (about == ACTIVITY) {
                            steps.clear()
                            failed = null
                        }
                        steps += about
                    }
                }
            }
            return Start(version, steps, crash, failed)
        }
    }
}
