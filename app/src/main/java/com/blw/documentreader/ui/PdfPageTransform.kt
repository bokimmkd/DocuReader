package com.blw.documentreader.ui

/** Offsets and the gesture focus are fractions of the fitted page, relative to its center. */
internal data class PdfPageTransform(val scale: Float = 1f, val offsetX: Float = 0f, val offsetY: Float = 0f) {
    fun move(pinch: Float, focusX: Float, focusY: Float, panX: Float, panY: Float): PdfPageTransform {
        if (!pinch.isFinite() || pinch <= 0f) return this
        val nextScale = (scale * pinch).coerceIn(1f, 16f)
        val ratio = nextScale / scale
        val limit = (nextScale - 1f) / 2f
        fun offset(old: Float, focus: Float, pan: Float): Float =
            (old * ratio + focus * (1f - ratio) + pan).coerceIn(-limit, limit)
        return PdfPageTransform(nextScale, offset(offsetX, focusX, panX), offset(offsetY, focusY, panY))
    }
}
