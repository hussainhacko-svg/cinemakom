package io.github.sharon_xa.cinemakom

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

/** `cd android && ./gradlew :app:testDebugUnitTest` (docs/CRASHES.md C2). */
class StartRecordTest {
    @get:Rule
    val tmp = TemporaryFolder()
    private val dir get() = File(tmp.root, "starts")

    private fun start(vararg steps: String): Pair<StartRecord, Start?> {
        val opened = StartRecord.open(dir, "3.2.0+5032")
        steps.forEach { opened.first.write("step", it) }
        return opened
    }

    @Test
    fun `the first start has none before it`() {
        assertNull(start("process").second)
    }

    @Test
    fun `the next start reads the last step, the version and the crash`() {
        val (record, _) = start("process", "providers", "ready", "activity", "engine")
        record.crash(RuntimeException("SECRET", IllegalStateException("SECRET")), true)
        val last = start().second!!
        assertEquals("engine", last.lastStep)
        assertEquals("java.lang.IllegalStateException main", last.crash)
        assertEquals(
            "3.2.0+5032, last step engine, crash java.lang.IllegalStateException main",
            "$last",
        )
        val text = record.file.readText()
        assertFalse("messages can hold titles", "SECRET" in text)
        assertTrue("\tat io.github.sharon_xa.cinemakom.StartRecordTest." in text)
        assertTrue("\tjava.lang.RuntimeException\n" in text && "\tcaused by java.lang.IllegalStateException\n" in text)
    }

    @Test
    fun `work behind the app doesn't hide the start before it`() {
        start("process", "providers", "ready", "activity", "dart")
        repeat(10) { start("process", "providers", "ready") }
        assertEquals("dart", start().second!!.lastStep)
        assertEquals(2, dir.list()!!.size)
    }

    @Test
    fun `a start that died in the providers is kept`() {
        start("process", "providers")
        assertEquals("providers", start().second!!.lastStep)
    }

    @Test
    fun `opened again in the same process, the steps start over`() {
        start("process", "ready", "activity", "dart", "healthy", "activity", "engine")
        assertEquals(listOf("activity", "engine"), start().second!!.steps)
    }

    @Test
    fun `a first frame told late doesn't hide the part that had begun`() {
        fun last(vararg steps: String) = Start.parse(steps.mapIndexed { i, s -> "$i step $s" }).lastStep
        assertEquals("home", last("dart", "run", "settings", "database", "home", "first-frame"))
        assertEquals("first-frame", last("dart", "run", "first-frame"))
        assertEquals("home", last("dart", "run", "first-frame", "settings", "home"))
        assertEquals("healthy", last("run", "home", "first-frame", "healthy"))
        assertEquals("first-frame", last("first-frame"))
        assertNull(last())
    }

    @Test
    fun `only the last few files stay, and numbers go on past nine`() {
        repeat(12) { start("process", "ready", "activity", "s$it") }
        assertEquals(StartRecord.KEPT, dir.list()!!.size)
        assertEquals("s11", start().second!!.lastStep)
    }

    @Test
    fun `a stack overflow and a loop of causes stay small`() {
        fun deep(): Int = deep() + 1
        val error = try {
            deep()
            throw AssertionError()
        } catch (e: StackOverflowError) {
            e
        }
        assertTrue(StartRecord.traceOf(StartRecord.causes(error)).size <= 101)
        val a = RuntimeException()
        val b = RuntimeException(a)
        a.initCause(b)
        assertTrue(StartRecord.traceOf(StartRecord.causes(a)).size <= 5 * 101)
    }

    @Test
    fun `broken lines are skipped`() {
        val start = Start.parse(
            listOf("", "garbage", "5 step process", "\tstep no", "x step no", "6 step", "7 ste"),
        )
        assertEquals(listOf("process"), start.steps)
        assertNull(start.version)
    }

    @Test
    fun `Dart's failed line ends the start`() {
        val (record, _) = start("process", "ready", "activity", "dart", "run")
        record.write("failed", "StateError", listOf("#0 main (package:cinemakom/main.dart:1:2)"))
        assertEquals("StateError", start().second!!.failed)
    }

    @Test
    fun `a folder that can't be written throws nothing`() {
        StartRecord(File(tmp.root, "none/1.txt")).write("step", "process")
    }
}
