package io.github.sharon_xa.cinemakom

import io.sentry.SentryEvent
import java.io.File

/**
 * The same crash once a day, and at most [A_DAY] reports a day from one
 * device (docs/CRASHES.md §5.3): an app that crashes at every start says so
 * once. [file] has a line for each report: when it was made, what it was
 * and, for a run that had ended, when that was.
 */
class ReportLimits(private val file: File, private val now: () -> Long = System::currentTimeMillis) {
    /**
     * Whether [key] may be sent; if so it's counted. [ended] is for what
     * Android remembers of an earlier run, which is sent once and never
     * again: Sentry's own note of it is in the cache, which Android empties
     * when a device is full. A file that can't be read or written never
     * holds a report back.
     */
    @Synchronized
    fun allow(key: String, ended: Long? = null): Boolean {
        val time = now()
        val sent = try {
            file.readLines().map { it.split(' ') }.filter { it.size >= 2 && it[0].toLongOrNull() != null }
        } catch (_: Exception) {
            emptyList()
        }
        if (ended != null && sent.any { it.getOrNull(2) == "$ended" }) return false
        // A TV's clock can jump years when it finds the network.
        val today = sent.filter { it[0].toLong() in (time - DAY)..(time + HOUR) }
        val hash = "%08x".format(key.hashCode())
        if (today.size >= A_DAY || today.any { it[1] == hash }) return false
        try {
            val lines = sent.takeLast(MOST_KEPT - 1).map { it.joinToString(" ") } +
                listOfNotNull(time, hash, ended).joinToString(" ")
            file.writeText(lines.joinToString("\n", postfix = "\n"))
        } catch (_: Exception) {
        }
        return true
    }

    companion object {
        const val A_DAY = 5

        /** More than Android remembers (16 exits, 32 tombstones). */
        private const val MOST_KEPT = 60
        private const val HOUR = 3_600_000L
        private const val DAY = 24 * HOUR

        /** The error and the three calls it happened in. Without a trace,
         * the step it got to. */
        fun keyOf(event: SentryEvent): String {
            val e = event.exceptions?.lastOrNull()
            val crashed = e?.stacktrace ?: event.threads?.firstOrNull { it.isCrashed == true }?.stacktrace
            val top = crashed?.frames.orEmpty().takeLast(3)
                .map { "${it.module ?: it.getPackage()}.${it.function ?: ""}" }
            return (listOf(e?.type) + top.ifEmpty { listOf(event.getTag("step")) }).joinToString("|")
        }

        /** Reports that waited [days] for a network are too old to matter. */
        fun forgetOld(dir: File, days: Int = 30, now: Long = System.currentTimeMillis()) {
            dir.walkBottomUp().filter { it.isFile && now - it.lastModified() > days * DAY }
                .forEach { it.delete() }
        }
    }
}
