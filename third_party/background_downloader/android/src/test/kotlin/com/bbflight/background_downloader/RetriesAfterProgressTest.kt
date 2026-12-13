package com.bbflight.background_downloader

import org.junit.Assert.assertEquals
import org.junit.Test

/** Cinemakom (patch AE): a drop after progress doesn't use up the tries. */
class RetriesAfterProgressTest {
    @Test
    fun movedOnGivesEveryTryBack() {
        // Seen on the phone: a cut every 3 minutes, the download moving on
        // between them. The wait is 2 shl (retries - remaining)
        var remaining = 10
        var last = 0.0
        for (cut in 1..20) {
            val progress = cut * 0.04
            remaining = retriesAfterProgress(10, remaining, progress, last)
            assertEquals(10, remaining)
            last = progress
            remaining--
        }
    }

    @Test
    fun noProgressKeepsCountingDown() =
        assertEquals(6, retriesAfterProgress(10, 6, 0.4, 0.4))

    @Test
    fun startedOverIsNotProgress() =
        assertEquals(6, retriesAfterProgress(10, 6, 0.1, 0.4))

    @Test
    fun noneLeftStaysNone() = assertEquals(0, retriesAfterProgress(10, 0, 0.5, 0.4))
}
