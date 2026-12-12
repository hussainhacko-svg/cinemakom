package com.bbflight.background_downloader

import java.util.concurrent.ConcurrentHashMap

/**
 * Cinemakom (patch AC, docs/DOWNLOADS.md §13.40): which WorkManager works of a
 * download's ranges may run: those this process enqueued, each once.
 *
 * WorkManager starts a work it stopped again, within milliseconds and with the
 * work's first start byte, while the stopped run is still ending. That run
 * says it failed and its parent retries the range, so the re-run is always one
 * too many. Both ended as failed (the failure cancels every work of the range),
 * the parent retried the range twice, and two copies of it downloaded the same
 * bytes. A work left by a process that died is never right either: the app
 * continues its range with a new one.
 */
internal object ChunkRuns {
    private val toStart: MutableSet<String> = ConcurrentHashMap.newKeySet()

    /** The work [runId] of a range is about to be enqueued */
    fun enqueued(runId: String) {
        toStart.add(runId)
    }

    /** Whether [runId] was enqueued by this process and hasn't started */
    fun mayRun(runId: String): Boolean = runId in toStart

    /**
     * Starts [runId]: true once only. From here the run reports how it ends;
     * one stopped before this never does, so WorkManager's re-run may start it
     */
    fun start(runId: String): Boolean = toStart.remove(runId)
}
