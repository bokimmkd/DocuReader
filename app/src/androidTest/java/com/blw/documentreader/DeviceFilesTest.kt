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

    @Test fun duplicatesAndFailure() {
        runBlocking {
            val name = "QA-" + System.nanoTime() + ".txt"
            val saved = mutableListOf<Uri>()
            try {
                repeat(3) { i ->
                    val uri = DeviceFiles.create(context, name, "TXT") {
                        requireNotNull(resolver.openOutputStream(it)).use { out -> out.write(65 + i) }
                    }
                    saved.add(uri)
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
