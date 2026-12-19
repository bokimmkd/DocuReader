package com.blw.documentreader.pdf

import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.PDPage
import com.tom_roush.pdfbox.text.PDFTextStripper
import com.tom_roush.pdfbox.text.TextPosition
import java.io.Writer
import java.text.Normalizer
import kotlin.math.*

/** Coordinates are relative to the displayed crop, in the same orientation as PdfRenderer. */
internal data class SearchBox(val left: Float, val top: Float, val right: Float, val bottom: Float) {
    val cx get() = (left + right) / 2f
    val cy get() = (top + bottom) / 2f
    fun join(b: SearchBox) = SearchBox(min(left,b.left), min(top,b.top), max(right,b.right), max(bottom,b.bottom))
}
internal data class PdfHit(val page: Int, val boxes: List<SearchBox>)
internal class PdfSearchResult(val hits: List<PdfHit>, val truncated: Boolean = false) {
    val byPage = hits.groupBy { it.page }
}

private fun normalized(s: String) = Normalizer.normalize(s, Normalizer.Form.NFKC)
private val spaces = Regex("\\s+")

/** Keep just one page of text and glyph references. No annotations are written to the file. */
internal class PdfTextFinder(query: String, private val checkpoint: () -> Unit) : PDFTextStripper() {
    private val needle = normalized(query).trim().replace(spaces, " ")
    private val text = StringBuilder()
    private val glyphs = ArrayList<TextPosition?>()
    private val hits = ArrayList<PdfHit>()
    private class LimitReached : RuntimeException()

    fun findIn(doc: PDDocument): PdfSearchResult {
        if (needle.isEmpty()) return PdfSearchResult(emptyList())
        val discard = object : Writer() {
            override fun write(buf: CharArray, off: Int, len: Int) {}
            override fun flush() {}
            override fun close() {}
        }
        try {
            writeText(doc, discard)
        } catch (_: LimitReached) {
            return PdfSearchResult(hits, true)
        }
        return PdfSearchResult(hits)
    }

    override fun startPage(page: PDPage) {
        checkpoint()
        // Without direction-adjusted glyph positions, PDFBox inserts line breaks
        // between consecutive letters when the PDF page has a /Rotate entry.
        sortByPosition = page.rotation != 0
        text.clear()
        glyphs.clear()
    }

    private fun space() {
        if (text.isNotEmpty() && text.last() != ' ') {
            text.append(' ')
            glyphs.add(null)
        }
    }
    override fun writeWordSeparator() = space()
    override fun writeLineSeparator() = space()
    override fun writeParagraphSeparator() = space()

    override fun writeString(value: String, positions: MutableList<TextPosition>) {
        checkpoint()
        for (g in positions) {
            val raw = g.unicode ?: continue
            for (ch in normalized(raw)) {
                if (ch.isWhitespace()) space() else {
                    text.append(ch)
                    glyphs.add(g)
                }
            }
        }
    }

    override fun endPage(page: PDPage) {
        checkpoint()
        val content = text.toString()
        var from = 0
        while (from < text.length) {
            val start = content.indexOf(needle, from, ignoreCase = true)
            if (start < 0) break
            from = start + needle.length
            val lines = ArrayList<SearchBox>()
            var previous: TextPosition? = null
            for (i in start until from) {
                val g = glyphs[i] ?: continue
                if (previous === g) continue
                previous = g
                val box = glyphBox(g, page) ?: continue
                val last = lines.lastOrNull()
                if (last != null && adjacent(last, box)) lines[lines.lastIndex] = last.join(box)
                else lines.add(box)
            }
            if (lines.isNotEmpty()) {
                if (hits.size >= 10000) throw LimitReached()
                hits.add(PdfHit(currentPageNo - 1, lines))
            }
        }
    }

    private fun adjacent(a: SearchBox, b: SearchBox): Boolean {
        val w = b.right - b.left
        val h = b.bottom - b.top
        val dx = max(b.left - a.right, a.left - b.right)
        val dy = max(b.top - a.bottom, a.top - b.bottom)
        return (abs(a.cy - b.cy) < h * .48f && dx < w * 2.5f) ||
            (abs(a.cx - b.cx) < w * .48f && dy < h * .6f && a.right - a.left < 1.6f * w)
    }

    // PDFBox's text matrix and end point are already relative to the crop origin.
    private fun glyphBox(g: TextPosition, page: PDPage): SearchBox? {
        val crop = page.cropBox
        val w = crop.width
        val h = crop.height
        val x = g.textMatrix.translateX
        val y = g.textMatrix.translateY
        val dx = g.endX - x
        val dy = g.endY - y
        val len = hypot(dx, dy)
        if (len < .001f || w <= 0f || h <= 0f) return null
        val height = max(g.heightDir * 1.45f, .5f)
        val upX = -dy / len * height
        val upY = dx / len * height
        val x0 = ((x + min(0f, dx) + min(-.26f * upX, upX)) / w).coerceIn(0f, 1f)
        val x1 = ((x + max(0f, dx) + max(-.26f * upX, upX)) / w).coerceIn(0f, 1f)
        val y0 = ((y + min(0f, dy) + min(-.26f * upY, upY)) / h).coerceIn(0f, 1f)
        val y1 = ((y + max(0f, dy) + max(-.26f * upY, upY)) / h).coerceIn(0f, 1f)
        if (!(x1 > x0 && y1 > y0)) return null
        return when (page.rotation) {
            90 -> SearchBox(y0, x0, y1, x1)
            180 -> SearchBox(1f-x1, y0, 1f-x0, y1)
            270 -> SearchBox(1f-y1, 1f-x1, 1f-y0, 1f-x0)
            else -> SearchBox(x0, 1f-y1, x1, 1f-y0)
        }
    }
}
