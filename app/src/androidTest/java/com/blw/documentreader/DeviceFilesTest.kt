package com.blw.documentreader

import android.net.Uri
import android.provider.MediaStore
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.filters.SdkSuppress
import androidx.test.platform.app.InstrumentationRegistry
import com.blw.documentreader.data.*
import kotlinx.coroutines.runBlocking
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
@SdkSuppress(minSdkVersion = 29)
class DeviceFilesTest {
    private val context = InstrumentationRegistry.getInstrumentation().targetContext
    private val resolver = context.contentResolver

    @Test fun mixedBatchPreservesPrivateSourceAndReportsFailures() {
        val store = DocumentStore(context)
        val before = store.load()
        val src = java.io.File.createTempFile("test-", ".txt", context.cacheDir).apply { writeText("Содржина") }
        val privateDoc = DocumentEntry(Uri.fromFile(src).toString(), src.name, "TXT", savedLocally = true, tags = "test")
        val missing = DocumentEntry(Uri.fromFile(java.io.File(context.cacheDir, src.name + ".missing")).toString(), "missing.txt", "TXT")
        val inst = InstrumentationRegistry.getInstrumentation()
        var output: Uri? = null
        try {
            store.save(listOf(privateDoc, missing))
            val vm = MainViewModel(context.applicationContext as android.app.Application)
            inst.runOnMainSync { vm.saveToDevice(setOf(privateDoc.uri,missing.uri)) }
            val end = android.os.SystemClock.uptimeMillis() + 20000
            var result: String? = null
            while (result == null && android.os.SystemClock.uptimeMillis() < end) {
                Thread.sleep(100)
                inst.runOnMainSync { result = vm.exportSummary }
            }
            assertTrue(result.orEmpty().contains("Saved 1 of 2"))
            assertTrue(result.orEmpty().contains("missing.txt"))
            val records = store.load()
            assertTrue(records.contains(privateDoc))
            assertTrue(records.contains(missing))
            val written = records.single { it.savedOnDevice }
            output = Uri.parse(written.uri)
            assertEquals("test", written.tags)
            assertEquals("Содржина", src.readText())
            inst.runOnMainSync { vm.clearRecent() }
            assertTrue(store.load().any { it.savedOnDevice })
            assertEquals("Содржина", requireNotNull(resolver.openInputStream(output)).bufferedReader().use { it.readText() })
        } finally {
            output?.let { resolver.delete(it, null, null) }
            store.save(before)
            src.delete()
        }
    }

    @Test fun duplicatesAndFailure() {
        runBlocking {
            val name = "QA-" + System.nanoTime() + ".txt"
            val saved = mutableListOf<Uri>()
            try {
                assertEquals(DeviceFiles.Conflict.CLEAR, DeviceFiles.conflict(context,name,"TXT"))
                repeat(3) { i ->
                    val uri = DeviceFiles.create(context, name, "TXT") {
                        requireNotNull(resolver.openOutputStream(it)).use { out -> out.write(65 + i) }
                    }
                    saved.add(uri)
                    assertEquals(DeviceFiles.Conflict.EXISTS, DeviceFiles.conflict(context,name,"TXT"))
                    assertEquals(DeviceFiles.nextName(name, i), DocumentTypes.displayName(context, uri))
                    requireNotNull(resolver.query(uri, arrayOf(MediaStore.MediaColumns.RELATIVE_PATH, MediaStore.MediaColumns.IS_PENDING),null,null,null)).use {
                        assertTrue(it.moveToFirst())
                        assertEquals(DeviceFiles.relativePath, it.getString(0))
                        assertEquals(0, it.getInt(1))
                    }
                }
                val extra = DeviceFiles.copy(context, DocumentEntry(saved[0].toString(),name,"TXT",savedOnDevice=true))
                saved.add(extra)
                saved.forEachIndexed { i, uri ->
                    assertEquals(if (i==3) 65 else 65+i, requireNotNull(resolver.openInputStream(uri)).use { it.read() })
                }
                var failed: Uri? = null
                val result = runCatching { DeviceFiles.create(context,name,"TXT") { failed = it; error("simulate interrupted write") } }
                assertTrue(result.isFailure)
                val incomplete = requireNotNull(failed)
                assertTrue(runCatching { resolver.openInputStream(incomplete)?.use { true } }.getOrNull() != true)
            } finally { saved.forEach { resolver.delete(it,null,null) } }
        }
    }
}
