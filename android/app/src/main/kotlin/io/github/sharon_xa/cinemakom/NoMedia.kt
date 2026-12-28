package io.github.sharon_xa.cinemakom

import android.content.Context
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.DocumentsContract
import java.io.File
import java.io.FileInputStream
import java.io.IOException

/**
 * The `.nomedia` file that keeps the download folder (`Movies/Cinemakom`)
 * out of the gallery, video apps and media pickers (docs/DOWNLOADS.md
 * §5.6a). Android 7–10 let the app write it itself. From Android 11, scoped
 * storage refuses an app's non-media file in `Movies/` ("Operation not
 * permitted", 2026-12-08, Android 15), so it goes through the documents
 * provider, with the user's grant for that one folder.
 */
class NoMedia(private val context: Context) {
    /**
     * `direct` where the app writes the folder itself, `granted` where the
     * user has let it, `needed` where Android's folder screen must ask first.
     */
    fun access(dir: File): String = when {
        Build.VERSION.SDK_INT < Build.VERSION_CODES.R -> "direct"
        grantedTree(dir) != null -> "granted"
        else -> "needed"
    }

    /**
     * Adds ([hidden]) or removes `.nomedia` in [dir] and has MediaScanner
     * look at the folder again. Answers [SAME], [CHANGED] or [NEEDS_ACCESS];
     * throws when the documents provider refuses.
     */
    fun set(dir: File, hidden: Boolean): String {
        val tree = grantedTree(dir)
        val exists = File(dir, NAME).exists() ||
            (tree != null && markerExists(tree, dir))
        if (exists == hidden) {
            // Without the grant, Android 11+ may not show the app a
            // `.nomedia` it didn't write (a reinstall: Auto Backup brings
            // the setting back, not the grant), so "not there" can't be
            // trusted: ask first.
            if (!hidden && tree == null &&
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.R
            ) {
                return NEEDS_ACCESS
            }
            return SAME
        }
        if (!changeDirectly(dir, hidden)) {
            if (tree == null) return NEEDS_ACCESS
            changeThroughDocuments(tree, dir, hidden)
        }
        rescan(dir)
        return CHANGED
    }

    /**
     * How the app may open [file]: [DIRECT] by its path, a document's link
     * through the user's grant for the download folder, or [DENIED]. After
     * a reinstall Android keeps the old downloads but no longer counts them
     * as the app's (docs/DOWNLOADS.md §5.6b).
     */
    fun fileAccess(file: File): String {
        try {
            FileInputStream(file).close()
            return DIRECT
        } catch (e: IOException) {
            if (!file.exists()) return DIRECT
        } catch (e: SecurityException) {
            // Asked through the grant below.
        }
        return document(file)?.toString() ?: DENIED
    }

    /** Deletes [file] through the grant. False when it's still there. */
    fun delete(file: File): Boolean {
        if (!file.exists() || file.delete()) return true
        val document = document(file) ?: return false
        return DocumentsContract.deleteDocument(context.contentResolver, document)
    }

    /** [file] in the download folder the user allowed, or null. */
    private fun document(file: File): Uri? {
        val id = documentId(file) ?: return null
        val tree = context.contentResolver.persistedUriPermissions.firstOrNull {
            val folder = if (it.isReadPermission && it.uri.authority == AUTHORITY) {
                runCatching { DocumentsContract.getTreeDocumentId(it.uri) }.getOrNull()
            } else {
                null
            }
            folder != null && id.startsWith("$folder/")
        }?.uri ?: return null
        return DocumentsContract.buildDocumentUriUsingTree(tree, id)
    }

    /** The folder as a document, for Android's folder screen to open at. */
    fun documentUri(dir: File): Uri? =
        documentId(dir)?.let { DocumentsContract.buildDocumentUri(AUTHORITY, it) }

    /** Whether the user picked [dir] itself on the folder screen. */
    fun isTreeOf(tree: Uri, dir: File): Boolean =
        tree.authority == AUTHORITY &&
            DocumentsContract.getTreeDocumentId(tree) == documentId(dir)

    private fun changeDirectly(dir: File, hidden: Boolean): Boolean = try {
        val marker = File(dir, NAME)
        if (hidden) {
            (dir.isDirectory || dir.mkdirs()) &&
                (marker.createNewFile() || marker.exists())
        } else {
            marker.delete()
        }
    } catch (e: IOException) {
        false
    } catch (e: SecurityException) {
        false
    }

    private fun changeThroughDocuments(tree: Uri, dir: File, hidden: Boolean) {
        val id = documentId(dir) ?: throw IOException("not on the main storage")
        val resolver = context.contentResolver
        if (hidden) {
            if (!dir.isDirectory) dir.mkdirs()
            val parent = DocumentsContract.buildDocumentUriUsingTree(tree, id)
            DocumentsContract.createDocument(
                resolver,
                parent,
                "application/octet-stream",
                NAME,
            ) ?: throw IOException("create refused")
        } else {
            val marker = DocumentsContract.buildDocumentUriUsingTree(tree, "$id/$NAME")
            if (!DocumentsContract.deleteDocument(resolver, marker)) {
                throw IOException("delete refused")
            }
        }
    }

    private fun markerExists(tree: Uri, dir: File): Boolean {
        val id = documentId(dir) ?: return false
        val marker = DocumentsContract.buildDocumentUriUsingTree(tree, "$id/$NAME")
        return try {
            context.contentResolver.query(
                marker,
                arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID),
                null,
                null,
                null,
            )?.use { it.moveToFirst() } ?: false
        } catch (e: Exception) {
            false
        }
    }

    /** The user's lasting grant for [dir], if they gave one. */
    private fun grantedTree(dir: File): Uri? {
        val id = documentId(dir) ?: return null
        return context.contentResolver.persistedUriPermissions.firstOrNull {
            it.isWritePermission &&
                it.uri.authority == AUTHORITY &&
                runCatching { DocumentsContract.getTreeDocumentId(it.uri) }
                    .getOrNull() == id
        }?.uri
    }

    /** `primary:Movies/Cinemakom` for a folder on the main storage. */
    private fun documentId(dir: File): String? {
        @Suppress("DEPRECATION")
        val root = Environment.getExternalStorageDirectory().absoluteFile
        val relative = dir.absoluteFile.relativeToOrNull(root)?.path ?: return null
        if (relative.isEmpty() || relative.startsWith("..")) return null
        return "primary:$relative"
    }

    /**
     * MediaScanner looks at the folder and every file the app can see in
     * it, so the gallery drops them (or lists them again) now, not at the
     * next full scan.
     */
    private fun rescan(dir: File) {
        val paths = dir.walkTopDown()
            .filter { it.name != NAME }
            .map { it.absolutePath }
            .toList()
        MediaScannerConnection.scanFile(context, paths.toTypedArray(), null, null)
    }

    companion object {
        const val DIRECT = "direct"
        const val DENIED = "denied"
        const val SAME = "same"
        const val CHANGED = "changed"
        const val NEEDS_ACCESS = "needs-access"
        const val CANCELLED = "cancelled"
        const val WRONG_FOLDER = "wrong-folder"
        private const val AUTHORITY = "com.android.externalstorage.documents"
        private const val NAME = ".nomedia"
    }
}
