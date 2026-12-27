package io.github.sharon_xa.cinemakom

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/** When the recovery screen comes (docs/CRASHES.md §5.2). */
class RecoveryTest {
    private val now = 1_800_000_000_000L
    private val hour = 3_600_000L

    private fun start(vararg lines: String, ago: Long = 60_000, version: String = "4") = Start.parse(
        listOf("version $version", "step process", "step ready", "step activity", *lines)
            .mapIndexed { i, l -> "${now - ago + i} $l" },
    )

    private val crash = arrayOf("step plugins", "crash java.lang.Error main")
    private val fine = arrayOf("step home", "step healthy")
    private fun needed(vararg starts: Start) = Recovery.needed(starts.toList(), "4", now)

    @Test
    fun `two bad starts in a row, of any kind`() {
        val bad = listOf(
            start(*crash),
            start("step dart", "failed StateError"),
            start("step engine", "died native"),
            start("step home", "died anr"),
            start("step home", "crash java.lang.Error other"),
        )
        for (a in bad) for (b in bad) assertTrue(needed(a, b))
        assertTrue("three", needed(start(*fine), bad[0], bad[1]))
    }

    @Test
    fun `not after one, nor when either was fine or unexplained`() {
        assertFalse(needed())
        assertFalse(needed(start(*crash)))
        assertFalse(needed(start(*crash), start(*fine)))
        assertFalse(needed(start(*fine), start(*crash)))
        assertFalse("closed by hand", needed(start(*crash), start("step home")))
        assertFalse("it ran well first", needed(start(*crash), start(*fine, "crash java.lang.Error main")))
    }

    @Test
    fun `not from another version, another day or a clock that jumped`() {
        assertFalse(needed(start(*crash, version = "3"), start(*crash)))
        assertFalse(needed(start(*crash, version = "3"), start(*crash, version = "3")))
        assertFalse(needed(start(*crash, ago = 25 * hour), start(*crash)))
        assertTrue(needed(start(*crash, ago = 23 * hour), start(*crash)))
        assertTrue("the clock went back an hour", needed(start(*crash, ago = -hour), start(*crash)))
        assertFalse("1970", needed(start(*crash, ago = now), start(*crash, ago = now)))
    }

    @Test
    fun `a download's crash behind the app isn't a start`() {
        val behind = Start.parse(
            listOf("$now version 4", "$now step process", "$now step ready", "$now crash java.lang.Error other"),
        )
        assertFalse(needed(start(*crash), behind))
        assertFalse(behind.wentBadly)
    }

    @Test
    fun `leaving the recovery screen changes nothing, its own crash stops it`() {
        val dir = File.createTempFile("starts", "").apply { delete(); mkdirs() }
        try {
            fun run(vararg lines: String): Pair<Boolean, Start?> {
                val (record, last) = StartRecord.open(dir, "4")
                val time = System.currentTimeMillis()
                val asks = Recovery.needed(record.earlier(), "4", time)
                for (l in listOf("step process", "step ready", "step activity", *lines)) {
                    record.write(l.substringBefore(' '), l.substringAfter(' '))
                }
                return asks to last
            }
            assertFalse(run(*crash).first)
            assertFalse(run(*crash).first)
            repeat(8) { assertTrue(run("step recovery").first) }
            // Try again in that process, and it fails: straight back.
            assertTrue(run("step recovery", "step activity", *crash).first)
            assertTrue(run("step recovery", "step activity", *fine).first)
            assertFalse(run(*crash).first)
            assertFalse(run(*crash).first)
            assertTrue(run("step recovery", "crash java.lang.Error main").first)
            assertFalse(run(*fine).first)
        } finally {
            dir.deleteRecursively()
        }
    }

    @Test
    fun `what Android says, as a way to die`() {
        assertEquals("native", Recovery.howItDied(5, 11))
        assertEquals("anr", Recovery.howItDied(6, 0))
        assertEquals("java", Recovery.howItDied(4, 0))
        assertEquals("native", Recovery.howItDied(2, 11))
        // Killed, low memory, closed by the person, stopped, updated.
        for ((reason, status) in listOf(2 to 9, 3 to 0, 10 to 0, 11 to 0, 1 to 0, 13 to 0, 0 to 0)) {
            assertNull(Recovery.howItDied(reason, status))
        }
    }
}
