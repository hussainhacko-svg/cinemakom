package io.github.sharon_xa.cinemakom

import io.sentry.SentryLevel
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** `cd android && ./gradlew :app:testDebugUnitTest` (docs/CRASHES.md C3). */
class CrashEventsTest {
    private val dartTrace = """
        #0      _HomeState.build (package:cinemakom/features/home/home_screen.dart:12:5)
        <asynchronous suspension>
        #1      _rootRun (dart:async/zone.dart:1399:13)
        #2      new Future.<anonymous closure> (dart:async/future.dart:252)
    """.trimIndent().lines()

    private fun event(type: String, trace: List<String>) =
        CrashEvents.of(type, trace, "dart", false, SentryLevel.ERROR).exceptions!!.single()

    @Test
    fun `a Dart error keeps its file and line, the crashing frame last`() {
        val e = event("StateError", dartTrace)
        assertEquals("StateError", e.type)
        val frames = e.stacktrace!!.frames!!
        assertEquals(3, frames.size)
        frames.last().let {
            assertEquals("_HomeState.build", it.function)
            assertEquals("home_screen.dart", it.filename)
            assertEquals("package:cinemakom/features/home/home_screen.dart", it.absPath)
            assertEquals(12, it.lineno)
            assertEquals(5, it.colno)
            assertEquals(true, it.isInApp)
        }
        assertEquals("new Future.<anonymous closure>", frames.first().function)
        assertEquals(252, frames.first().lineno)
        assertEquals(false, frames.first().isInApp)
    }

    @Test
    fun `a Java crash from the record`() {
        fun deepest() = RuntimeException("SECRET")
        val error = IllegalStateException("SECRET", deepest())
        val e = event("java.lang.RuntimeException", StartRecord.traceOf(StartRecord.causes(error)))
        assertEquals("RuntimeException", e.type)
        assertEquals("java.lang", e.module)
        val top = e.stacktrace!!.frames!!.last()
        assertEquals("io.github.sharon_xa.cinemakom.CrashEventsTest", top.module)
        assertEquals("CrashEventsTest.kt", top.filename)
        assertTrue("the cause's own lines: ${top.function}", "deepest" in top.function!!)
        assertTrue(top.lineno!! > 0)
        assertEquals(true, top.isInApp)
    }

    @Test
    fun `a very deep trace keeps its top`() {
        val frames = event("StateError", List(1500) { "#$it      f$it (package:cinemakom/a.dart:$it:1)" })
            .stacktrace!!.frames!!
        assertEquals(100, frames.size)
        assertEquals("f0", frames.last().function)
    }

    @Test
    fun `the cause names the report, not Android's wrapper`() {
        fun one(type: String, line: String) = event(type, listOf(line))
        val cause = one("java.lang.UnsatisfiedLinkError", "at a.b.load(C.java:1)")
        val wrapper = one(
            "java.lang.RuntimeException",
            "at android.app.ActivityThread.performLaunchActivity(ActivityThread.java:2646)",
        )
        assertEquals(listOf(wrapper, cause), CrashEvents.causeLast(listOf(cause, wrapper)))
        assertEquals(listOf(wrapper, cause), CrashEvents.causeLast(listOf(wrapper, cause)))
        assertEquals(listOf(wrapper), CrashEvents.causeLast(listOf(wrapper)))
        val ours = one("java.lang.RuntimeException", "at io.github.sharon_xa.cinemakom.X.y(X.kt:1)")
        assertEquals(listOf(cause, ours), CrashEvents.causeLast(listOf(cause, ours)))
    }

    @Test
    fun `Java's odd frames`() {
        CrashEvents.frame("at java.base/java.lang.Thread.run(Thread.java:840)")!!.let {
            assertEquals("java.lang.Thread", it.module)
            assertEquals("run", it.function)
        }
        CrashEvents.frame("at a.b.<init>(Unknown Source:3)")!!.let {
            assertEquals("a.b", it.module)
            assertEquals("<init>", it.function)
            assertEquals(3, it.lineno)
        }
        assertEquals(true, CrashEvents.frame("at a.b.load(Native Method)")!!.isNative)
        assertNull(CrashEvents.frame("caused by java.lang.Error"))
        assertNull(CrashEvents.frame("java.lang.Error"))
    }

    private fun start(vararg lines: String) =
        Start.parse(listOf("100 version 3.2.0+5032") + lines)

    @Test
    fun `a start that died before Sentry is reported from its record`() {
        val died = start("110 step process", "120 crash java.lang.Error main", "\tat a.b.c(D.kt:1)")
        val event = CrashEvents.ofStart(died, systemKnows = true)!!
        assertEquals("Error", event.exceptions!!.single().type)
        assertEquals(120L, event.timestamp!!.time)
        assertEquals("c", event.exceptions!!.single().stacktrace!!.frames!!.single().function)
        // Gone without a word: from Android 11 the system says why.
        val gone = start("110 step process", "115 step providers")
        assertNull(CrashEvents.ofStart(gone, systemKnows = true))
        assertEquals("StartEnded", CrashEvents.ofStart(gone, false)!!.exceptions!!.single().type)
    }

    @Test
    fun `what Sentry caught is not reported again`() {
        val opened = arrayOf("110 step ready", "120 step activity", "130 step plugins")
        assertNull(CrashEvents.ofStart(start(*opened, "140 crash java.lang.Error main"), false))
        assertNull(CrashEvents.ofStart(start(*opened), false))
        val failed = arrayOf(*opened, "140 failed StateError", "\t#0 main (a.dart:1:2)")
        assertEquals("StateError", CrashEvents.ofStart(start(*failed), true)!!.exceptions!!.single().type)
        assertNull(CrashEvents.ofStart(start(*failed, "141 reported now"), true))
        // Opened again in the same process, and it failed again.
        val again = arrayOf("150 step activity", "160 failed StateError")
        val twice = start(*failed, "141 reported now", *again)
        assertEquals(160L, CrashEvents.ofStart(twice, true)!!.timestamp!!.time)
        assertEquals(150L, twice.startedAt)
        assertEquals(100L, twice.processAt)
    }

    private fun exit(
        reason: Int,
        status: Int = 0,
        importance: Int = CrashEvents.ON_SCREEN,
        hasTrace: Boolean = false,
        saysLowMemory: Boolean = true,
        start: Start? = null,
    ) = CrashEvents.exit(reason, status, importance, hasTrace, saysLowMemory, start)

    @Test
    fun `the exits only the system knows about`() {
        val ran = start("110 step ready", "120 step activity", "130 step home")
        assertEquals("LowMemoryKill", exit(CrashEvents.LOW_MEMORY, start = ran))
        assertNull(exit(CrashEvents.LOW_MEMORY, importance = 400))
        assertNull(exit(CrashEvents.SIGNALED, status = 9))
        assertEquals("Killed", exit(CrashEvents.SIGNALED, status = 9, saysLowMemory = false))
        assertNull(exit(CrashEvents.SIGNALED, 9, importance = 400, saysLowMemory = false))
        // Sentry reports these two when it can.
        assertNull(exit(CrashEvents.NATIVE_CRASH, hasTrace = true))
        assertNull(exit(CrashEvents.NATIVE_CRASH, start = ran))
        assertEquals("NativeCrash", exit(CrashEvents.NATIVE_CRASH))
        assertEquals("JavaCrash", exit(CrashEvents.JAVA_CRASH))
        assertNull(exit(CrashEvents.JAVA_CRASH, start = ran))
        assertNull("closed by the user", exit(10))
    }
}
