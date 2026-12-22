package com.blw.documentreader.data

import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.documentfile.provider.DocumentFile
import java.io.File
import java.io.InputStream
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext

/** Only publishes complete files. Never opens a pre-existing destination for an automatic save. */
object DeviceFiles {
    const val folder = "WReader"
    const val label = "Downloads/WReader"
    val relativePath get() = Environment.DIRECTORY_DOWNLOADS + "/" + folder + "/"

    fun safeName(name: String, type: String): String {
        require(type in DocumentFormats.mimeByType)
        val normalized = DocumentNames.renamed(name, type)
        val extension = name.substringAfterLast('.', "")
        return if (extension.equals(DocumentFormats.extension(type), true))
            normalized.substringBeforeLast('.') + "." + extension else normalized
    }

    fun nextName(name: String, index: Int): String =
        if (index == 0) name else name.substringBeforeLast('.') + " (" + index + ")." + name.substringAfterLast('.')

    enum class Conflict { CLEAR, EXISTS, UNKNOWN }

    // Inspect only the target directory. Android may hide downloads created by other apps.
    // Still use insert (never truncate), including for concurrent saves after this check.
    suspend fun conflict(context: Context, name: String, type: String,
                         legacy: DocumentFile? = null): Conflict = withContext(Dispatchers.IO) {
        val wanted = safeName(name, type)
        try {
            val found = if (Build.VERSION.SDK_INT < 29) {
                requireNotNull(legacy).listFiles().any { wanted.equals(it.name, true) }
            } else {
                val display = MediaStore.MediaColumns.DISPLAY_NAME
                val path = MediaStore.MediaColumns.RELATIVE_PATH
                requireNotNull(context.contentResolver.query(MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                    arrayOf(display), "$path = ?", arrayOf(relativePath), null)).use { cursor ->
                    var match = false
                    while (cursor.moveToNext()) {
                        if (wanted.equals(cursor.getString(0), true)) {
                            match = true
                            break
                        }
                    }
                    match
                }
            }
            if (found) Conflict.EXISTS else Conflict.CLEAR
        } catch (e: kotlinx.coroutines.CancellationException) { throw e }
        catch (_: Exception) { Conflict.UNKNOWN }
    }

    // Android 8/9: grant access to one folder via the system picker, never the entire device.
    fun legacyFolder(context: Context, tree: Uri): DocumentFile {
        val parent = requireNotNull(DocumentFile.fromTreeUri(context, tree))
        val target = if (parent.name == folder) parent else parent.findFile(folder) ?: parent.createDirectory(folder)
        return requireNotNull(target).also { require(it.isDirectory && it.canWrite()) }
    }

    private fun insert(context: Context, name: String, mime: String, legacy: DocumentFile?): Uri {
        if (Build.VERSION.SDK_INT < 29) {
            val dir = requireNotNull(legacy)
            val names = dir.listFiles().mapNotNull { it.name?.lowercase() }.toHashSet()
            var n = 0
            while (nextName(name, n).lowercase() in names) n++
            return requireNotNull(dir.createFile(mime, nextName(name, n))).uri
        }
        // MediaProvider allocates a unique filename at insert, even for concurrent saves.
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, mime)
            put(MediaStore.MediaColumns.RELATIVE_PATH, relativePath)
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        return requireNotNull(context.contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values))
    }

    suspend fun create(context: Context, name: String, type: String, legacy: DocumentFile? = null,
                       write: suspend (Uri) -> Unit): Uri = withContext(Dispatchers.IO) {
        val out = insert(context, safeName(name, type), DocumentFormats.mimeByType.getValue(type), legacy)
        try {
            write(out)
            currentCoroutineContext().ensureActive()
            if (Build.VERSION.SDK_INT >= 29) {
                val ready = ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }
                check(context.contentResolver.update(out, ready, null, null) == 1)
            }
            out
        } catch (failure: Throwable) {
            runCatching {
                if (Build.VERSION.SDK_INT >= 29) context.contentResolver.delete(out, null, null)
                else android.provider.DocumentsContract.deleteDocument(context.contentResolver, out)
            }
            throw failure
        }
    }

    private suspend fun transfer(context: Context, input: InputStream, output: Uri) {
        val job = currentCoroutineContext()
        val stream = context.contentResolver.openOutputStream(output, "wt") ?: error("Folder unavailable")
        stream.use { target ->
            val buffer = ByteArray(64 * 1024)
            while (true) {
                job.ensureActive()
                val count = input.read(buffer)
                if (count == -1) break
                target.write(buffer, 0, count)
            }
        }
    }

    suspend fun copy(context: Context, entry: DocumentEntry, legacy: DocumentFile? = null): Uri =
        withContext(Dispatchers.IO) {
            val source = Uri.parse(entry.uri)
            val input = context.contentResolver.openInputStream(source) ?: error("File unavailable")
            input.use {
                create(context, entry.name, entry.type, legacy) { output ->
                    check(output != source)
                    transfer(context, it, output)
                }
            }
        }

    suspend fun savePdf(context: Context, file: File, name: String, custom: Uri?): Uri =
        withContext(Dispatchers.IO) {
            require(file.isFile && file.length() > 0)
            file.inputStream().use { input ->
                if (custom == null) create(context, name, "PDF") { transfer(context, input, it) }
                else { transfer(context, input, custom); custom }
            }
        }
}
