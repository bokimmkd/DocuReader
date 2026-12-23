package com.blw.documentreader

import com.blw.documentreader.monetization.*
import org.junit.Assert.*
import org.junit.Test

class BannerTraceTest {
    @Test fun visibleFirstPlacementStartsImmediately() {
        assertEquals(0L, BannerVisibility.delayMillis(true, true))
        assertEquals(100L, BannerVisibility.delayMillis(true, false))
        assertEquals(250L, BannerVisibility.delayMillis(false, false))
    }
    @Test fun onlyShortLandscapeGetsCompactRows() {
        assertTrue(com.blw.documentreader.ui.shortLandscape(832, 384))
        assertFalse(com.blw.documentreader.ui.shortLandscape(384, 832))
        assertFalse(com.blw.documentreader.ui.shortLandscape(1280, 800))
        assertFalse(com.blw.documentreader.ui.shortLandscape(960, 500))
    }
    @Test fun visibility() {
        assertFalse(BannerVisibility.enough(400, 212, 0, 400))
        assertFalse(BannerVisibility.enough(-160, 212, 0, 400))
        assertTrue(BannerVisibility.enough(294, 212, 0, 400))
        assertTrue(BannerVisibility.enough(-40, 212, 0, 80))
        assertFalse(BannerVisibility.enough(0, 0, 0, 0))
    }
    @Test fun autoRefreshAndDisposal() {
        val events = mutableListOf<String>()
        val trace = BannerTrace { type, code -> events.add(type.name + (code ?: "")) }
        trace.request()
        trace.failed(3)
        trace.loaded()
        trace.impression()
        trace.loaded()
        trace.destroy()
        trace.destroy()
        assertFalse(trace.loaded())
        trace.impression()
        assertEquals(listOf("requested","failed3","loaded","impression","loaded","discarded_unseen","destroyed"),events)
    }
    @Test fun pendingIsNotAMissedImpression() {
        val events = mutableListOf<String>()
        val trace = BannerTrace { type, _ -> events.add(type.name) }
        trace.request()
        trace.destroy()
        assertEquals(listOf("requested","discarded_pending","destroyed"),events)
    }
}
