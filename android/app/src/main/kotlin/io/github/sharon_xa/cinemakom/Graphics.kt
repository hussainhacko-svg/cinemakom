package io.github.sharon_xa.cinemakom

import android.app.ActivityManager
import android.content.Context

/** The graphics chip's OpenGL ES version, as Android packs it: 0x30002 is 3.2. */
val Context.glEsVersion: Int
    get() = (getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager)
        .deviceConfigurationInfo.reqGlEsVersion

/**
 * A chip that stops at OpenGL ES 2, such as the Mali-450 in cheap TV boxes
 * (the X88 Pro 13: sound and subtitles, no picture, reported 2026-12-29).
 * Flutter hands it each video frame as a hardware buffer, which these old
 * drivers may not be able to draw, and the decoder never notices. There the
 * app draws with Skia and takes video through a SurfaceTexture, the older way
 * (docs/PLAYER.md §13). 0 is a device that doesn't say.
 */
fun isOldGraphics(glEsVersion: Int): Boolean = glEsVersion in 1 until 0x30000

/** `OpenGL ES 3.2`, for the activity log. */
fun glEsName(glEsVersion: Int): String =
    "OpenGL ES ${glEsVersion shr 16}.${glEsVersion and 0xffff}"
