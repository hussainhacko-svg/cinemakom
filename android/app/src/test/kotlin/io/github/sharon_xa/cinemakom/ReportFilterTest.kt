package io.github.sharon_xa.cinemakom

import io.sentry.Breadcrumb
import io.sentry.JsonSerializer
import io.sentry.SentryEvent
import io.sentry.SentryOptions
import io.sentry.protocol.App
import io.sentry.protocol.Browser
import io.sentry.protocol.DebugImage
import io.sentry.protocol.DebugMeta
import io.sentry.protocol.Device
import io.sentry.protocol.Geo
import io.sentry.protocol.Gpu
import io.sentry.protocol.Mechanism
import io.sentry.protocol.Message
import io.sentry.protocol.OperatingSystem
import io.sentry.protocol.Request
import io.sentry.protocol.SentryException
import io.sentry.protocol.SentryRuntime
import io.sentry.protocol.SentryStackFrame
import io.sentry.protocol.SentryStackTrace
import io.sentry.protocol.SentryThread
import io.sentry.protocol.User
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.io.StringWriter

/** What leaves the device (docs/CRASHES.md §5.3 and C4). */
class ReportFilterTest {
    // A title, a search, a path with a person's name, a signed link, an ID.
    private val secret =
        "SECRET Paper Tiger https://cdn/x.mp4?token=SECRET /home/SECRET/Videos/SECRET film.mp4"

    /** Sets every text, list and map there is, whatever Sentry's version. */
    private fun <T : Any> fill(o: T): T {
        for (m in o.javaClass.methods) {
            if (!m.name.startsWith("set") || m.parameterCount != 1) continue
            val value: Any = when (m.parameterTypes[0]) {
                String::class.java -> secret
                Map::class.java -> mutableMapOf<String, Any>(secret to secret)
                Array<String>::class.java -> continue
                else -> continue
            }
            try {
                m.invoke(o, value)
            } catch (_: ReflectiveOperationException) {
                // A setter that wants something else of its text.
            }
        }
        return o
    }

    private fun trace() = SentryStackTrace(listOf(fill(SentryStackFrame()))).apply {
        registers = mapOf("x0" to secret)
    }

    private fun full() = fill(SentryEvent()).apply {
        user = fill(User()).apply { geo = fill(Geo()) }
        request = fill(Request())
        message = fill(Message()).apply { params = listOf(secret) }
        setExtra(secret, secret)
        setTag("isSideLoaded", secret)
        fingerprints = listOf(secret, "{{ default }}")
        breadcrumbs = listOf(fill(Breadcrumb()))
        exceptions = listOf(
            fill(SentryException()).apply {
                mechanism = fill(Mechanism()).apply {
                    meta = mapOf("signal" to mapOf("name" to "SIGSEGV", "number" to 11, "x" to secret))
                }
                stacktrace = trace()
            },
        )
        threads = listOf(fill(SentryThread()).apply { stacktrace = trace() })
        debugMeta = DebugMeta().apply { images = listOf(fill(DebugImage())) }
        contexts.setDevice(fill(Device()))
        contexts.setOperatingSystem(fill(OperatingSystem()))
        contexts.setApp(fill(App()).apply { viewNames = listOf(secret) })
        contexts.setBrowser(fill(Browser()))
        contexts.setRuntime(fill(SentryRuntime()))
        contexts.setGpu(fill(Gpu()))
        contexts.put(secret, secret)
    }

    private fun json(event: SentryEvent) = StringWriter().also {
        JsonSerializer(SentryOptions()).serialize(event, it)
    }.toString()

    @Test
    fun `nothing private leaves, wherever it was`() {
        assertTrue(json(full()).split("SECRET").size > 100)
        // What code and devices are called stays; this device is called that.
        val named = full()
        ReportFilter.only(named, null)
        val stays = setOf(
            "manufacturer", "brand", "model", "version", "name", "app_version", "app_build",
            "function", "module", "platform", "addr_mode", "image_addr", "symbol_addr",
            "instruction_addr", "type", "uuid", "debug_id", "code_id", "arch", "release",
            "dist", "environment", "instruction_addr_adjustment",
        )
        val left = Regex(""""(\w+)":"[^"]*SECRET[^"]*"""").findAll(json(named))
            .map { it.groupValues[1] }.toSet()
        assertEquals(emptySet<String>(), left - stays)
    }

    @Test
    fun `a real report keeps what explains it`() {
        val event = SentryEvent().apply {
            exceptions = listOf(
                SentryException().apply {
                    type = "UnsatisfiedLinkError"
                    module = "java.lang"
                    value = secret
                    stacktrace = SentryStackTrace(
                        listOf(
                            SentryStackFrame().apply {
                                setPackage("/data/app/~~RANDOM==/io.github-RANDOM==/lib/arm64/libapp.so")
                                function = "_HomeState.build"
                                absPath = "package:cinemakom/features/home/home_screen.dart"
                                filename = "home_screen.dart"
                                lineno = 12
                                instructionAddr = "0x7f00"
                            },
                        ),
                    )
                },
            )
            threads = listOf("main", "1.raster", "OkHttp cndw2.shabakaty.com", "SECRET").map {
                SentryThread().apply { name = it }
            }
            setTag("step", "home")
            contexts.setDevice(Device().apply { model = "TCL"; id = "RANDOM"; memorySize = 5 })
        }
        val start = Start.parse(
            listOf("1 step home", "2 note page title", "3 note page SECRET", "4 note http 503"),
        )
        ReportFilter.only(event, start)
        val text = json(event)
        for (word in listOf(
            "UnsatisfiedLinkError", "_HomeState.build", "\"lineno\":12", "0x7f00", "libapp.so",
            "TCL", "\"step\":\"home\"", "page title", "http 503",
            "package:cinemakom/features/home/home_screen.dart",
        )) assertTrue(word, word in text)
        assertFalse(text, "SECRET" in text || "RANDOM" in text || "shabakaty" in text)
        assertEquals(listOf("main", "1.raster", null, null), event.threads!!.map { it.name })
        assertEquals(2, event.breadcrumbs!!.size)
    }

    @Test
    fun `a report names the mapping of the version that crashed`() {
        fun mappings(e: SentryEvent) = e.debugMeta?.images.orEmpty().filter { it.type == "proguard" }.map { it.uuid }
        val event = SentryEvent().apply {
            // An older version's crash, told by this one after an update.
            release = "io.github.sharon_xa.cinemakom@3.2.0+5077"
            debugMeta = DebugMeta().apply {
                images = listOf(
                    DebugImage().apply { type = "elf"; codeFile = "libapp.so" },
                    DebugImage().apply { type = "proguard"; uuid = "this-version" },
                )
            }
        }
        CrashEvents.nameMapping(event)
        ReportFilter.only(event, null)
        // The same as tool/crash_symbols.py makes of it.
        assertEquals(listOf("d9c6c024-ea58-3929-a8bc-80ffed5db3bd"), mappings(event))
        assertEquals("libapp.so", event.debugMeta!!.images!!.first().codeFile)
        event.release = null
        CrashEvents.nameMapping(event)
        assertEquals("nobody knows which version", emptyList<String>(), mappings(event))
        val dart = SentryEvent().apply { release = "a@1+1" }
        CrashEvents.nameMapping(dart)
        assertEquals(1, mappings(dart).size)
    }

    @Test
    fun `a frame keeps its library's name, however Android writes it`() {
        for ((path, name) in listOf(
            "/data/app/~~R4ND0M==/io.github-R4ND0M==/base.apk (offset 0x5c000)" to "base.apk",
            "/data/app/~~R4ND0M==/io.github-R4ND0M==/base.apk!libapp.so (offset 0x5c000)" to "libapp.so",
            "/data/app/~~R4ND0M==/io.github-R4ND0M==/lib/arm/libflutter.so" to "libflutter.so",
            "/apex/com.android.runtime/lib64/bionic/libc.so" to "libc.so",
            "/storage/emulated/0/Movies/Paper Tiger (2026)" to null,
        )) assertEquals(path, name, ReportFilter.base(path))
    }

    @Test
    fun `an exception's type can't carry a message`() {
        val e = SentryEvent().apply {
            exceptions = listOf(SentryException().apply { type = "Error: could not open /home/x" })
        }
        ReportFilter.only(e, null)
        assertEquals("Error", e.exceptions!!.single().type)
        assertNull(e.exceptions!!.single().value)
        for ((type, sent) in listOf(
            "could not open Paper Tiger" to "Error",
            "_TypeError" to "_TypeError",
            "Foo<Map<String, int>>" to "Foo<Map<String, int>>",
        )) {
            e.exceptions = listOf(SentryException().apply { this.type = type })
            ReportFilter.only(e, null)
            assertEquals(sent, e.exceptions!!.single().type)
        }
    }

    @Test
    fun `notes are fixed words and small numbers`() {
        for (ok in listOf("app resumed", "phase ready", "quality 2160", "http 503", "engine error", "recover 3"))
            assertTrue(ok, ReportFilter.allowedNote(ok))
        for (no in listOf("page Inception", "search inception", "http 1234567", "quality 1080 ready 4", "", "http -1"))
            assertFalse(no, ReportFilter.allowedNote(no))
        val many = Start.parse(List(80) { "$it note http ${it + 100}" })
        val e = SentryEvent()
        ReportFilter.only(e, many)
        assertEquals(50, e.breadcrumbs!!.size)
        assertEquals("http 179", e.breadcrumbs!!.last().message)
    }

    @Test
    fun `a report that's too big loses the other threads first`() {
        fun deep(named: String) = SentryThread().apply {
            name = named
            stacktrace = SentryStackTrace(List(100) { SentryStackFrame().apply { function = "f".repeat(200) } })
        }
        val event = SentryEvent().apply { threads = List(40) { deep("1.io") } + deep("main") }
        val size = { e: SentryEvent -> json(e).length }
        assertTrue(size(event) > ReportFilter.MOST_BYTES)
        ReportFilter.fit(event, size)
        assertEquals(listOf("main"), event.threads!!.map { it.name })
        assertTrue(size(event) <= ReportFilter.MOST_BYTES)
    }

    // --- limits ---

    private var clock = 1_800_000_000_000L
    private fun limits(file: File) = ReportLimits(file) { clock }

    @Test
    fun `the same crash once a day, five a day in all`() {
        val file = File.createTempFile("limits", "").apply { delete() }
        try {
            assertTrue(limits(file).allow("a"))
            assertFalse("also after a restart", limits(file).allow("a"))
            for (key in listOf("b", "c", "d", "e")) assertTrue(limits(file).allow(key))
            assertFalse("the sixth", limits(file).allow("f"))
            clock += 25 * 3_600_000L
            assertTrue(limits(file).allow("a"))
            // The clock was years ahead, and is right now: not locked out.
            clock -= 400L * 24 * 3_600_000L
            assertTrue(limits(file).allow("a"))
            file.writeText("nonsense\n\u0000\n")
            assertTrue(limits(file).allow("a"))
        } finally {
            file.delete()
        }
        assertTrue("a folder that isn't there", limits(File("/nonexistent/x")).allow("a"))
    }

    @Test
    fun `what Android remembers is sent once, however often it's read`() {
        val file = File.createTempFile("limits", "").apply { delete() }
        try {
            assertTrue(limits(file).allow("a", ended = 100))
            clock += 48 * 3_600_000L
            assertFalse(limits(file).allow("a", ended = 100))
            assertTrue("the same crash in another run", limits(file).allow("a", ended = 200))
            // Months of others later it's still known; the file stays small.
            repeat(200) {
                clock += 25 * 3_600_000L
                assertTrue(limits(file).allow("n$it"))
                if (it < 50) assertFalse(limits(file).allow("a", ended = 200))
            }
            assertEquals(60, file.readLines().size)
        } finally {
            file.delete()
        }
    }

    @Test
    fun `what counts as the same crash`() {
        fun crash(line: Int, name: String = "build") = CrashEvents.of(
            "StateError", listOf("#0 _Home.$name (package:cinemakom/a.dart:$line:1)"),
            "dart", false, io.sentry.SentryLevel.ERROR,
        )
        assertEquals(ReportLimits.keyOf(crash(1)), ReportLimits.keyOf(crash(2)))
        assertFalse(ReportLimits.keyOf(crash(1)) == ReportLimits.keyOf(crash(1, "init")))
        val noTrace = SentryEvent().apply { setTag("step", "plugins") }
        assertFalse(
            ReportLimits.keyOf(noTrace) ==
                ReportLimits.keyOf(SentryEvent().apply { setTag("step", "home") }),
        )
    }

    @Test
    fun `reports waiting over a month are forgotten`() {
        val dir = kotlin.io.path.createTempDirectory().toFile()
        try {
            val now = System.currentTimeMillis()
            File(dir, "hash/old.envelope").apply { parentFile!!.mkdirs(); writeText("x") }
                .setLastModified(now - 31L * 24 * 3_600_000)
            File(dir, "hash/new.envelope").writeText("x")
            ReportLimits.forgetOld(dir)
            assertEquals(listOf("new.envelope"), File(dir, "hash").list()!!.toList())
            ReportLimits.forgetOld(File(dir, "never made"))
        } finally {
            dir.deleteRecursively()
        }
    }
}
