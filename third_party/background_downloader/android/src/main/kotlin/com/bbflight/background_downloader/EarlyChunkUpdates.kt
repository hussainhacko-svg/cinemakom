package com.bbflight.background_downloader

/**
 * Cinemakom (patch AD, docs/DOWNLOADS.md §13.41): the status updates of ranges
 * that ran before their download's own run knew them.
 *
 * A resume enqueues the download and its ranges at once, and the system starts
 * them in any order. A range that failed (or finished) first had nobody to
 * tell: the download counted it as about to run forever, and never retried it.
 *
 * Only a range enqueued since its download's last run ended is held: a late
 * failure of an older run would retry a range that runs already, a second copy
 * of it (§13.40).
 */
internal class EarlyChunkUpdates<T> {
    private val ready = HashMap<String, Set<String>>() // parent -> its ranges
    private val enqueued = HashSet<String>() // ranges, since their parent's run ended
    private val held = HashMap<String, LinkedHashMap<String, T>>() // parent -> range -> last

    /** Range [chunkId] is about to be enqueued: what it said before is old */
    @Synchronized
    fun enqueued(parentId: String, chunkId: String) {
        enqueued.add(chunkId)
        held[parentId]?.remove(chunkId)
    }

    /** True if [update] is held for [parentId]'s run; false if it's for now */
    @Synchronized
    fun hold(parentId: String, chunkId: String, update: T): Boolean {
        if (parentId in ready || chunkId !in enqueued) return false
        held.getOrPut(parentId) { LinkedHashMap() }[chunkId] = update
        return true
    }

    /** [parentId]'s run knows its ranges now: the updates it missed */
    @Synchronized
    fun ready(parentId: String, chunkIds: Set<String>): Map<String, T> {
        ready[parentId] = chunkIds
        return held.remove(parentId) ?: emptyMap()
    }

    /** [parentId]'s run has ended, and its ranges with it */
    @Synchronized
    fun ended(parentId: String) {
        ready.remove(parentId)?.let { enqueued.removeAll(it) }
        held.remove(parentId)
    }
}

/** Cinemakom (patch AD): a range's status update, as the Dart side passes it on */
internal class ChunkUpdate(
    val status: TaskStatus,
    val exception: TaskException?,
    val responseBody: String?
)
