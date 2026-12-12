package com.bbflight.background_downloader

import org.junit.Assert.assertEquals
import org.junit.Test

/** Cinemakom (patch AA): a download's progress, its ranges of any size. */
class ProgressBySizeTest {
    private val gib = 1L shl 30

    @Test
    fun rangesOfDifferentSizesCountByTheirBytes() {
        // Resident Evil in 4K: 15 parts of 1 GiB, the last one short, in 4
        // ranges of whole parts; each has 500 MB
        val size = 15_560_779_827L
        val ranges = listOf(4 * gib, 4 * gib, 4 * gib, size - 12 * gib)
        val got = progressBySize(ranges.map { Pair(it, 500_000_000.0 / it) })
        assertEquals(2_000_000_000.0, got * size, 1.0)
    }

    @Test
    fun allDoneIsExactlyOne() {
        // The bar and the app's "every byte is in" ask for 1, not almost 1
        val ranges = listOf(4 * gib, 4 * gib, 4 * gib, 2_675_877_939L)
        assertEquals(1.0, progressBySize(ranges.map { Pair(it, 1.0) }), 0.0)
    }

    @Test
    fun noRangesIsNothing() = assertEquals(0.0, progressBySize(emptyList()), 0.0)
}
