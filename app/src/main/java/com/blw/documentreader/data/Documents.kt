package com.blw.documentreader.data

import android.content.Context
import android.net.Uri
import android.provider.OpenableColumns
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.UUID
import androidx.core.content.FileProvider

/** Metadata only. Document contents are never stored here. */
data class DocumentEntry(
    val uri: String,
    val name: String,
    val type: String,
    val favorite: Boolean = false,
    val lastPage: Int = 0,
    val openedAt: Long = System.currentTimeMillis(),
    val category: String = "Uncategorized",
    val tags: String = "",
    val savedLocally: Boolean = false,
    val addedAt: Long = 0L,
    val sourceUris: List<String> = emptyList(),
    val inLibrary: Boolean = false,
    val temporaryCopy: Boolean = false,
    val savedOnDevice: Boolean = false
) {
    val isSaved get() = inLibrary || savedOnDevice || savedLocally || favorite || addedAt > 0L
    fun isRecent(now: Long = System.currentTimeMillis(), days: Int = DEFAULT_RECENT_DAYS) =
        openedAt > 0L && openedAt >= now - java.util.concurrent.TimeUnit.DAYS.toMillis(days.toLong())

    companion object {
        const val DEFAULT_RECENT_DAYS = 30
        val RECENT_DAYS_RANGE = 1..30
    }
}

object DocumentTypes {
    const val PDF = "PDF"
    const val WORD = "Word"
    const val EXCEL = "Excel"
    const val TXT = "TXT"
    fun detect(context: Context, uri: Uri, name: String): String? {
        return DocumentFormats.detect(name, context.contentResolver.getType(uri).orEmpty())
    }
    fun displayName(context: Context, uri: Uri): String {
        if (uri.scheme == "content") {
            try {
                context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                    if (it.moveToFirst()) return it.getString(0) ?: "Document"
                }
            } catch (_: Exception) { /* revoked or inaccessible: show a useful error at open time */ }
        }
        return uri.lastPathSegment?.substringAfterLast('/') ?: "Document"
    }
}

class DocumentStore(private val context: Context) {
    private val prefs = context.getSharedPreferences("metadata_only", Context.MODE_PRIVATE)
    fun load(): List<DocumentEntry> = try {
        val json = JSONArray(prefs.getString("recent", "[]"))
        (0 until json.length()).map { i ->
            val item = json.getJSONObject(i)
            DocumentEntry(item.getString("uri"), item.getString("name"), item.getString("type"),
                item.optBoolean("favorite", false), item.optInt("lastPage", 0), item.optLong("openedAt", 0),
                item.optString("category", "Uncategorized"), item.optString("tags", ""), item.optBoolean("savedLocally", false),
                item.optLong("addedAt", if (item.optBoolean("savedLocally", false)) item.optLong("openedAt", 0) else 0),
                item.optJSONArray("sourceUris")?.let { a -> (0 until a.length()).map { a.getString(it) } }.orEmpty(), item.optBoolean("inLibrary", true), item.optBoolean("temporaryCopy", false), item.optBoolean("savedOnDevice", false))
        }
    } catch (_: Exception) { emptyList() }
    fun save(items: List<DocumentEntry>, keepUntilRefresh: Boolean = false) {
        val out = JSONArray()
        val days = recentDays()
        val now = System.currentTimeMillis()
        // Keep saved documents and favorites independently of the history window.
        val curated = items.filter { it.isSaved }
        val limit = if (keepUntilRefresh) items.distinctBy { it.uri } else (curated + items.filterNot { it in curated }.filter { it.isRecent(now, days) }).distinctBy { it.uri }
        limit.forEach { item ->
            out.put(JSONObject().put("uri", item.uri).put("name", item.name).put("type", item.type)
                .put("favorite", item.favorite).put("lastPage", item.lastPage).put("openedAt", item.openedAt)
                .put("category", item.category).put("tags", item.tags).put("savedLocally", item.savedLocally).put("addedAt", item.addedAt)
                .put("sourceUris", JSONArray(item.sourceUris)).put("inLibrary", item.inLibrary).put("temporaryCopy", item.temporaryCopy).put("savedOnDevice", item.savedOnDevice))
        }
        prefs.edit().putString("recent", out.toString()).apply()
    }
    /** Copy preferences before publishing the replacement URI. Keep the old
     * keys for the original and merge marks already present at the destination. */
    fun copyReadingState(from: String, to: String) {
        if (from == to) return
        fun key(uri: String) = java.security.MessageDigest.getInstance("SHA-256")
            .digest(uri.toByteArray()).joinToString("") { "%02x".format(it) }
        val old = key(from)
        val next = key(to)
        for (file in listOf("pdf-reading", "book-reader")) {
            val reading = context.getSharedPreferences(file, Context.MODE_PRIVATE)
            val editor = reading.edit()
            val marks = reading.getString("marks-$old", "").orEmpty()
            if (marks.isNotBlank()) {
                val combined = (marks + "," + reading.getString("marks-$next", "").orEmpty())
                    .split(',').filter { it.isNotBlank() }.distinct()
                editor.putString("marks-$next", combined.joinToString(","))
            }
            if (file == "book-reader" && reading.contains("position-$old")) {
                editor.putFloat("position-$next", reading.getFloat("position-$old", 0f))
            }
            editor.apply()
        }
    }

    /** Only remove UUID copies created by keepOffline and explicitly marked temporary.
     * Never ask an external provider to delete a source document. */
    fun discardTemporary(entry: DocumentEntry, protectedUris: Set<String>): Boolean {
        if (!entry.temporaryCopy || entry.isSaved || entry.uri in protectedUris) return false
        val uri = Uri.parse(entry.uri)
        if (uri.scheme != "content" || uri.authority != "${context.packageName}.files") return false
        val name = uri.lastPathSegment ?: return false
        if (!name.matches(Regex("[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}[.][a-z0-9]+"))) return false
        // Android can alias /data/user/0 and /data/data. Resolve the app root
        // first, then require the exact child path and provider URI.
        val library = File(context.filesDir.canonicalFile, "library")
        val file = File(library, name)
        if (!file.isFile || file.canonicalFile != file) return false
        val expected = FileProvider.getUriForFile(context, "${context.packageName}.files", file)
        if (expected.toString() != entry.uri) return false
        return file.delete()
    }

    fun recentDays() = prefs.getInt("recent_days", DocumentEntry.DEFAULT_RECENT_DAYS)
        .takeIf { it in DocumentEntry.RECENT_DAYS_RANGE } ?: DocumentEntry.DEFAULT_RECENT_DAYS
    fun setRecentDays(days: Int) {
        require(days in DocumentEntry.RECENT_DAYS_RANGE)
        prefs.edit().putInt("recent_days", days).apply()
    }
    fun appearance() = prefs.getString("appearance", "System") ?: "System"
    fun setAppearance(value: String) = prefs.edit().putString("appearance", value).apply()
    fun rememberPosition() = prefs.getBoolean("remember", true)
    fun setRememberPosition(on: Boolean) = prefs.edit().putBoolean("remember", on).apply()
    fun clearHistory() = prefs.edit().remove("recent").apply()
    fun categories(): List<String> = try {
        val data = JSONArray(prefs.getString("categories", "[\"Work\",\"Personal\",\"Finance\"]"))
        (0 until data.length()).map { data.getString(it) }
    } catch (_: Exception) { listOf("Work", "Personal", "Finance") }
    fun categories(values: List<String>) = prefs.edit().putString("categories", JSONArray(values).toString()).apply()
    fun sourceKeys(uri: Uri): List<String> = listOfNotNull(uri.normalizeScheme().toString(),
        runCatching { context.contentResolver.canonicalize(uri)?.toString() }.getOrNull()).distinct()
    /** One-time conservative migration for old private copies that did not retain their origin. */
    fun legacyCopy(uri: Uri, entries: List<DocumentEntry>): DocumentEntry? {
        val name = DocumentTypes.displayName(context, uri)
        val candidates = entries.filter { it.savedLocally && it.sourceUris.isEmpty() && it.name == name }
        if (candidates.isEmpty() || candidates.size > 5) return null
        fun fingerprint(source: Uri): Pair<Long, String>? = runCatching {
            context.contentResolver.openInputStream(source)?.use { input ->
                val digest = java.security.MessageDigest.getInstance("SHA-256")
                val buffer = ByteArray(64 * 1024); var count = 0L
                while (true) {
                    val n = input.read(buffer); if (n < 0) break
                    count += n; if (count > 128L * 1024 * 1024) return@use null
                    digest.update(buffer, 0, n)
                }
                count to digest.digest().joinToString("") { "%02x".format(it) }
            }
        }.getOrNull()
        val original = fingerprint(uri) ?: return null
        return candidates.filter { fingerprint(Uri.parse(it.uri)) == original }.singleOrNull()
    }

    /** Explicit user-requested offline copy. Does not touch the original document. */
    fun keepOffline(uri: Uri, originalName: String, maxBytes: Long = Long.MAX_VALUE): Uri {
        val dir = File(context.filesDir, "library").also { it.mkdirs() }
        val extension = originalName.substringAfterLast('.', "").lowercase()
            .takeIf { it in DocumentFormats.byExtension.keys } ?: "pdf"
        val dest = File(dir, "${UUID.randomUUID()}.$extension")
        val temp = File(dir, "${dest.name}.part")
        try {
            context.contentResolver.openInputStream(uri)?.use { input ->
                temp.outputStream().use { output ->
                    val buf = ByteArray(64 * 1024)
                    var total = 0L
                    while (true) {
                        val count = input.read(buf)
                        if (count < 0) break
                        total += count
                        require(total <= maxBytes) { "Attachment exceeds the offline-copy safety limit." }
                        output.write(buf, 0, count)
                    }
                }
            } ?: error("This document is no longer accessible. Locate it again.")
            require(temp.length() > 0L || extension == "txt") { "The document was empty." }
            check(temp.renameTo(dest)) { "Unable to save the local copy." }
            return FileProvider.getUriForFile(context, "${context.packageName}.files", dest)
        } catch (ex: Exception) {
            temp.delete(); dest.delete(); throw ex
        }
    }

    /** Copy to a unique private share folder so receivers see the Library name,
     * including on providers that ignore EXTRA_TITLE. Never rename the source. */
    fun shareCopy(uri: Uri, name: String, type: String): Uri {
        val root = File(context.cacheDir, "shared-documents").also { it.mkdirs() }
        val cutoff = System.currentTimeMillis() - 7L * 24 * 60 * 60 * 1000
        root.listFiles()?.filter { it.isDirectory && it.lastModified() < cutoff }
            ?.forEach { it.deleteRecursively() }
        val dir = File(root, UUID.randomUUID().toString()).also { check(it.mkdirs()) }
        val file = File(dir, DocumentNames.renamed(name, type))
        try {
            context.contentResolver.openInputStream(uri)?.use { input ->
                file.outputStream().use { output -> input.copyTo(output, 64 * 1024) }
            } ?: error("This document is no longer accessible. Locate it again.")
            return FileProvider.getUriForFile(context, "${context.packageName}.files", file)
        } catch (ex: Exception) {
            dir.deleteRecursively()
            throw ex
        }
    }

}
