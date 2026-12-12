package com.bbflight.background_downloader

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Cinemakom (patch AC): a range's work runs once, in the process that enqueued it. */
class ChunkRunsTest {
    @Test
    fun aWorkStoppedWhileRunningDoesNotRunAgain() {
        ChunkRuns.enqueued("a")
        assertTrue(ChunkRuns.mayRun("a"))
        assertTrue(ChunkRuns.start("a"))
        // WorkManager's re-run has the same id
        assertFalse(ChunkRuns.mayRun("a"))
        assertFalse(ChunkRuns.start("a"))
    }

    @Test
    fun aWorkStoppedBeforeItStartedMayRunAgain() {
        // It never said it failed, so nothing else would continue the range
        ChunkRuns.enqueued("b")
        assertTrue(ChunkRuns.mayRun("b"))
        assertTrue(ChunkRuns.mayRun("b"))
        assertTrue(ChunkRuns.start("b"))
    }

    @Test
    fun aWorkOfAnotherProcessNeverRuns() {
        assertFalse(ChunkRuns.mayRun("left over"))
        assertFalse(ChunkRuns.start("left over"))
    }
}
