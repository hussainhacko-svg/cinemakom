package io.github.sharon_xa.cinemakom

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class GraphicsTest {
    @Test
    fun `only a chip that stops at OpenGL ES 2 is old`() {
        assertTrue(isOldGraphics(0x20000))
        assertFalse(isOldGraphics(0x30000))
        assertFalse(isOldGraphics(0x30002))
        assertFalse("not said", isOldGraphics(0))
    }

    @Test
    fun `the version reads as people write it`() {
        assertEquals("OpenGL ES 2.0", glEsName(0x20000))
        assertEquals("OpenGL ES 3.2", glEsName(0x30002))
    }
}
