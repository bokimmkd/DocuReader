package com.blw.documentreader.ui

import org.junit.Assert.assertEquals
import org.junit.Test

class PdfPageTransformTest {
    @Test fun offCenterPinchKeepsTheSameDocumentPointUnderMovingFingers() {
        val before = PdfPageTransform(2f, 0.1f, -0.2f)
        val after = before.move(1.4f, -0.32f, 0.23f, 0.04f, -0.03f)
        assertEquals((-0.32f - before.offsetX) / before.scale, (-0.28f - after.offsetX) / after.scale, 0.00001f)
        assertEquals((0.23f - before.offsetY) / before.scale, (0.20f - after.offsetY) / after.scale, 0.00001f)
    }

    @Test fun successivePinchesAccumulateAndPanStopsAtThePageEdge() {
        val start = PdfPageTransform()
        val zoomed = start.move(2f, 0f, 0f, 0f, 0f).move(1.5f, 0f, 0f, 0f, 0f)
        assertEquals(3f, zoomed.scale, 0f)
        val edge = zoomed.move(1f, 0f, 0f, -8f, 8f)
        assertEquals(PdfPageTransform(3f, -1f, 1f), edge)
        assertEquals(edge, edge.move(1f, 0f, 0f, -1f, 1f))
        val reset = edge.move(0.1f, 0.2f, 0.3f, 0.1f, 0.1f)
        assertEquals(1f, reset.scale, 0f)
        assertEquals(0f, reset.offsetX, 0f)
        assertEquals(0f, reset.offsetY, 0f)
        assertEquals(16f, start.move(100f, 0f, 0f, 0f, 0f).scale, 0f)
    }
}
