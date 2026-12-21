package com.blw.documentreader
import com.blw.documentreader.data.*
import org.junit.Assert.*
import org.junit.Test

class ExportRulesTest {
    @Test fun safeNames() {
        DocumentFormats.byExtension.forEach { (ext,type) ->
            val name = "Понуда 1." + ext
            assertEquals(name, DeviceFiles.safeName(name,type))
            assertFalse(DeviceFiles.safeName("../" + name,type).contains('/'))
        }
        assertEquals("Понуда (2).PDF",DeviceFiles.nextName("Понуда.PDF",2))
    }
    @Test fun placement() {
        assertEquals(4, LibraryActions.firstAd(500f))
        assertEquals(3, LibraryActions.firstAd(370f))
        assertEquals(listOf(3,13,23), (1..25).filter { LibraryActions.adAfter(it,3) })
        assertEquals(listOf(4,14,24), (1..25).filter { LibraryActions.adAfter(it,4) })
    }
}
