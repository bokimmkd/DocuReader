package com.blw.documentreader

import androidx.core.content.FileProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.blw.documentreader.data.DocumentEntry
import com.blw.documentreader.data.DocumentStore
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

@RunWith(AndroidJUnit4::class)
class AttachmentRetentionTest {
    private val context get() = InstrumentationRegistry.getInstrumentation().targetContext
    @Test fun temporaryProviderBytesSurviveOriginalDeletionAndCategoryPersists() {
        val library = File(context.filesDir, "library").also { it.mkdirs() }
        val original = File(library, "viber-attachment-original.pdf")
        val expected = "%PDF-1.4 temporary provider test bytes".toByteArray()
        original.writeBytes(expected)
        try {
            val source = FileProvider.getUriForFile(context, "${context.packageName}.files", original)
            val store = DocumentStore(context)
            val aliases = store.sourceKeys(source)
            val kept = store.keepOffline(source, "Преглед на записник.pdf", maxBytes = 1024)
            val entry = DocumentEntry(kept.toString(), "Преглед на записник.pdf", "PDF",
                category = "Work", tags = "viber", savedLocally = true, sourceUris = aliases)
            store.save(listOf(entry))
            original.delete() // Simulates messaging provider's expired backing file.
            val reopened = context.contentResolver.openInputStream(kept)!!.use { it.readBytes() }
            assertArrayEquals("Offline copy changed", expected, reopened)
            val persisted = store.load().single { it.uri == kept.toString() }
            assertEquals("Преглед на записник.pdf", persisted.name)
            assertEquals("Work", persisted.category)
            assertEquals("viber", persisted.tags)
            assertTrue(persisted.sourceUris.contains(source.toString()))
        } finally {
            original.delete()
        }
    }

    @Test fun migrationPreservesLegacyEntriesAndExpiryDoesNotDeleteOriginals() {
        val prefs = context.getSharedPreferences("metadata_only", android.content.Context.MODE_PRIVATE)
        val before = prefs.getString("recent", "[]")
        val previousDays = prefs.all["recent_days"] as? Int
        val original = File(context.filesDir, "library/migration-source.txt").also { it.parentFile!!.mkdirs(); it.writeText("Keep original") }
        val uri = FileProvider.getUriForFile(context, "${context.packageName}.files", original)
        try {
            val legacy = org.json.JSONArray().put(org.json.JSONObject().put("uri", uri.toString()).put("name", "old.txt").put("type", "TXT").put("openedAt", 1))
            prefs.edit().putString("recent", legacy.toString()).commit()
            val store = DocumentStore(context)
            assertTrue(store.load().single().inLibrary)
            store.save(store.load())
            assertTrue(store.load().single().isSaved)
            store.save(listOf(DocumentEntry(uri.toString(), "recent.txt", "TXT", openedAt = 1)))
            assertTrue(store.load().isEmpty())
            val old = DocumentEntry(uri.toString(), "old.txt", "TXT",
                openedAt = System.currentTimeMillis() - java.util.concurrent.TimeUnit.DAYS.toMillis(15))
            store.setRecentDays(30)
            store.save(listOf(old))
            val reopened = DocumentStore(context)
            assertEquals(30, reopened.recentDays())
            assertEquals(old, reopened.load().single())
            reopened.setRecentDays(7)
            reopened.save(reopened.load())
            assertTrue(reopened.load().isEmpty())
            reopened.save(listOf(old.copy(favorite = true)))
            assertTrue(reopened.load().single().favorite)
            assertEquals("Keep original", original.readText())
        } finally {
            val restore = prefs.edit().putString("recent", before)
            if (previousDays == null) restore.remove("recent_days") else restore.putInt("recent_days", previousDays)
            restore.commit()
            original.delete()
        }
    }

    @Test fun oversizedTemporaryAttachmentLeavesNoHalfWrittenFile() {
        val library = File(context.filesDir, "library").also { it.mkdirs() }
        val original = File(library, "viber-large.pdf")
        original.writeBytes(ByteArray(4096) { 7 })
        val before = library.listFiles()?.map { it.name }?.toSet().orEmpty()
        try {
            val uri = FileProvider.getUriForFile(context, "${context.packageName}.files", original)
            try {
                DocumentStore(context).keepOffline(uri, "viber-large.pdf", maxBytes = 1024)
                fail("Oversized temporary attachment must be rejected.")
            } catch (expected: IllegalArgumentException) {
                assertTrue(expected.message.orEmpty().contains("safety limit"))
            }
            assertEquals(before, library.listFiles()?.map { it.name }?.toSet().orEmpty())
        } finally { original.delete() }
    }

    @Test fun onlyUnreferencedTemporaryCopiesCanExpire() {
        val store = DocumentStore(context)
        val original = File(context.filesDir,"library/expiry.txt").apply { parentFile!!.mkdirs(); writeText("Keep") }
        val source = FileProvider.getUriForFile(context, "${context.packageName}.files", original)
        val copy = store.keepOffline(source, original.name)
        val temp = DocumentEntry(copy.toString(),original.name,"TXT",temporaryCopy=true)
        assertFalse(store.discardTemporary(temp.copy(savedLocally=true),emptySet()))
        assertFalse(store.discardTemporary(temp.copy(favorite=true),emptySet()))
        assertFalse(store.discardTemporary(temp,setOf(temp.uri)))
        assertFalse(store.discardTemporary(temp.copy(uri=source.toString()),emptySet()))
        assertTrue(store.discardTemporary(temp,emptySet()))
        assertEquals("Keep",original.readText())
        original.delete()
    }

    @Test fun readingStateSurvivesUriChange() {
        fun hash(uri: String) = java.security.MessageDigest.getInstance("SHA-256")
            .digest(uri.toByteArray()).joinToString("") { "%02x".format(it) }
        val from = "content://test/old"
        val to = "content://test/new"
        val a = hash(from)
        val b = hash(to)
        for (file in listOf("pdf-reading","book-reader")) {
            val prefs = context.getSharedPreferences(file,0)
            prefs.edit().putString("marks-$a","1,3").putString("marks-$b","3,5").putFloat("position-$a",.6f).apply()
            DocumentStore(context).copyReadingState(from,to)
            assertEquals("1,3,5",prefs.getString("marks-$b",null))
            if (file == "book-reader") assertEquals(.6f,prefs.getFloat("position-$b",0f),.001f)
            prefs.edit().remove("marks-$a").remove("marks-$b").remove("position-$a").remove("position-$b").apply()
        }
    }
}
