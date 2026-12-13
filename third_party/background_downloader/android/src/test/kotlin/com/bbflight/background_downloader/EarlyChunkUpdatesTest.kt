package com.bbflight.background_downloader

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Cinemakom (patch AD): a range that ran before its download's run is heard. */
class EarlyChunkUpdatesTest {
    private val early = EarlyChunkUpdates<String>()

    @Test
    fun aRangeThatFailedFirstIsHeardOnceItsDownloadRuns() {
        early.enqueued("film", "r1")
        assertTrue(early.hold("film", "r1", "running"))
        assertTrue(early.hold("film", "r1", "failed"))
        assertEquals(mapOf("r1" to "failed"), early.ready("film", setOf("r1", "r2")))
        assertFalse("from now on they go straight to it", early.hold("film", "r1", "running"))
        assertEquals(emptyMap<String, String>(), early.ready("film", setOf("r1", "r2")))
    }

    @Test
    fun aLateFailureOfAnEndedRunIsNotHeld() {
        // Held, it would retry a range the next run has running already
        early.enqueued("film", "r1")
        early.ready("film", setOf("r1"))
        early.ended("film")
        assertFalse(early.hold("film", "r1", "failed"))
        assertEquals(emptyMap<String, String>(), early.ready("film", setOf("r1")))
    }

    @Test
    fun aRangeEnqueuedAgainForgetsWhatItSaid() {
        early.enqueued("film", "r1")
        early.hold("film", "r1", "failed")
        early.enqueued("film", "r1")
        assertEquals(emptyMap<String, String>(), early.ready("film", setOf("r1")))
    }
}
