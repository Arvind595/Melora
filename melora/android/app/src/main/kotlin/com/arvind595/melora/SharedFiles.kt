package com.arvind595.melora

import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.provider.OpenableColumns
import java.io.File
import java.io.FileNotFoundException

/**
 * Lets other apps read the few files Melora gives them: a shared picture and a
 * downloaded update. Both lie in folders of their own in the cache, and an app
 * can only open a file for which it was handed the permission.
 */
class SharedFiles : ContentProvider() {
    override fun onCreate() = true

    private fun fileFor(uri: Uri): File {
        val cache = context!!.cacheDir
        val (folder, name) = uri.pathSegments.takeIf { it.size == 2 } ?: throw FileNotFoundException()
        // A plain name, so that nothing outside the two folders can be reached.
        if (folder !in FOLDERS || name.contains('/') || name == "..") throw FileNotFoundException()
        return File(File(cache, folder), name).takeIf { it.isFile } ?: throw FileNotFoundException()
    }

    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
        if (mode != "r") throw FileNotFoundException("Read only")
        return ParcelFileDescriptor.open(fileFor(uri), ParcelFileDescriptor.MODE_READ_ONLY)
    }

    override fun getType(uri: Uri) =
        if (uri.lastPathSegment?.endsWith(".apk") == true) "application/vnd.android.package-archive" else "image/png"

    override fun query(
        uri: Uri, columns: Array<out String>?, selection: String?, arguments: Array<out String>?, order: String?,
    ): Cursor {
        val file = fileFor(uri)
        return MatrixCursor(arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE)).apply {
            addRow(arrayOf(file.name, file.length()))
        }
    }

    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun update(uri: Uri, v: ContentValues?, s: String?, a: Array<out String>?) = 0
    override fun delete(uri: Uri, s: String?, a: Array<out String>?) = 0

    companion object {
        private val FOLDERS = setOf("shared", "updates")

        fun uriFor(context: Context, file: File): Uri =
            Uri.Builder().scheme("content").authority("${context.packageName}.files")
                .appendPath(file.parentFile!!.name).appendPath(file.name).build()
    }
}
