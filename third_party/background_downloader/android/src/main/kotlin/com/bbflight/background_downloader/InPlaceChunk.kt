package com.bbflight.background_downloader

import android.content.Context
import androidx.preference.PreferenceManager
import kotlinx.serialization.InternalSerializationApi
import java.io.File
import java.io.OutputStream
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.channels.FileChannel
import java.nio.file.StandardOpenOption
import kotlin.math.min

/**
 * Cinemakom (patch O, docs/DOWNLOADS.md §13.24): a download in ranges whose
 * ranges write straight into one file beside the destination, at their own
 * offsets, so finishing is a rename.
 *
 * Before, each range wrote its own partial file in the temp folder
 * (`Android/data/<pkg>/files/.partial`), which was copied into `Movies/`
 * when it finished (another mount: `Files.move` fails with EXDEV), and the
 * join then copied three of the four ranges again into the first: about
 * 1.75 times the file written after the last byte, an hour of a hot, slow
 * phone for a 28 GB film, killed by the system when the app left the screen.
 *
 * The shared file is the first range's file (`.<file name>.0.chunk<.ext>`),
 * so the app's rules for range files (kept while the download can continue,
 * deleted with it) hold as they are. Each range keeps its partial file in
 * the temp folder as a marker: an empty, sparse file whose length is the
 * count of bytes the range has written into the shared file. So everything
 * that reads a partial file's length (a resume's check, the app killed and
 * started again: `continueKilled`, the app's kept resume data) reads the
 * range's progress, unchanged. The marker trails the bytes written, never
 * leads them.
 */
internal class InPlaceTarget(val file: File, val from: Long) {
    companion object {
        /** The shared file a range [task] writes into, or null for any other task */
        @OptIn(InternalSerializationApi::class)
        fun of(task: Task, appContext: Context): InPlaceTarget? {
            if (task.group != TaskRunner.chunkGroup) return null
            val meta = try {
                bdJson.decodeFromString<ChunkTaskMetaData>(task.metaData)
            } catch (_: Exception) {
                return null
            }
            if (meta.inPlaceFile.isEmpty()) return null
            val dir = File(task.filePath(appContext)).parentFile ?: return null
            return InPlaceTarget(File(dir, meta.inPlaceFile), meta.from)
        }

        /**
         * The folders a range's marker can be in: the configured temp folder,
         * else the engine's own choices (see `DownloadTaskRunner.process`)
         */
        fun markerDirs(appContext: Context): List<File> {
            val dirs = mutableListOf<File>()
            val config = PreferenceManager.getDefaultSharedPreferences(appContext)
                .getString(BDPlugin.keyConfigTempFilePath, null)
            if (!config.isNullOrEmpty()) dirs.add(File(config))
            baseDirPath(appContext, BaseDirectory.temporary)?.let { dirs.add(File(it)) }
            baseDirPath(appContext, BaseDirectory.applicationSupport)?.let { dirs.add(File(it)) }
            return dirs
        }

        /** Deletes the markers of the ranges with [taskIds] */
        fun deleteMarkers(appContext: Context, taskIds: Collection<String>) {
            val dirs = markerDirs(appContext)
            for (id in taskIds) {
                for (dir in dirs) {
                    try {
                        File(dir, tempFilenameFor(id)).delete()
                    } catch (_: Exception) {
                        // gone already
                    }
                }
            }
        }
    }
}

/**
 * Writes a range's bytes into [target] from [offset] on, and keeps [marker]'s
 * length at [markerBase] plus the bytes written (see [InPlaceTarget]).
 *
 * Writes go out in blocks of [blockSize] (the engine hands over 8 KiB at a
 * time; through FUSE each write is a trip to the system), and the marker
 * moves every [markEvery] bytes and when the stream is flushed or closed.
 * A [fresh] run starts the marker at 0, as a fresh partial file is empty.
 */
internal class InPlaceOutputStream(
    target: File,
    private val offset: Long,
    marker: File,
    private val markerBase: Long,
    fresh: Boolean,
    blockSize: Int = 1 shl 20,
    private val markEvery: Long = 8L shl 20,
) : OutputStream() {
    private val channel: FileChannel = FileChannel.open(
        target.toPath(), StandardOpenOption.CREATE, StandardOpenOption.WRITE
    )
    private val markerFile = try {
        RandomAccessFile(marker, "rw")
    } catch (e: Exception) {
        channel.close()
        throw e
    }
    private val buffer: ByteBuffer = ByteBuffer.allocate(blockSize)
    private var position = offset
    private var markedAt = 0L
    private var closed = false

    /** Bytes in the target so far (not those still in the buffer) */
    val written: Long get() = position - offset

    init {
        if (fresh || markerFile.length() != markerBase) markerFile.setLength(markerBase)
    }

    override fun write(b: Int) {
        if (!buffer.hasRemaining()) drain()
        buffer.put(b.toByte())
    }

    override fun write(b: ByteArray, off: Int, len: Int) {
        var from = off
        var left = len
        while (left > 0) {
            if (!buffer.hasRemaining()) drain()
            val n = min(left, buffer.remaining())
            buffer.put(b, from, n)
            from += n
            left -= n
        }
    }

    private fun drain() {
        buffer.flip()
        try {
            while (buffer.hasRemaining()) {
                position += channel.write(buffer, position)
            }
        } finally {
            buffer.compact()
        }
        if (written - markedAt >= markEvery) mark()
    }

    private fun mark() {
        markerFile.setLength(markerBase + written)
        markedAt = written
    }

    override fun flush() {
        drain()
        mark()
    }

    override fun close() {
        if (closed) return
        closed = true
        try {
            drain()
        } finally {
            try {
                mark()
            } finally {
                markerFile.close()
                channel.close()
            }
        }
    }
}
