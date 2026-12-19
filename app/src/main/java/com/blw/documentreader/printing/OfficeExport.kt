package com.blw.documentreader.printing

import android.content.Context
import android.webkit.WebView
import com.tom_roush.pdfbox.multipdf.PDFMergerUtility
import com.tom_roush.pdfbox.pdmodel.PDDocument
import kotlinx.coroutines.*
import org.json.JSONObject
import java.io.File
import java.util.UUID

data class OfficeLayout(val paper: String = "A4", val orientation: String = "Auto",
                        val margin: String = "Normal", val scale: String = "Width") {
    fun json() = JSONObject().put("paper", paper).put("orientation", orientation)
        .put("margin", margin).put("scale", scale)
}
data class SheetChoice(val id: Int, val name: String, val current: Boolean)
data class OfficeResult(val file: File, val labels: List<String>)

object OfficeExport {
    /** null selection means Word. Recheck visibility and use workbook order. */
    suspend fun prepare(context: Context, web: WebView, layout: OfficeLayout, selection: Set<Int>?,
                        progress: (String) -> Unit = {}): OfficeResult {
        val tabs: List<SheetChoice?> = if (selection == null) listOf(null) else {
            val visible = DirectPdf.visibleSheets(web).filter { it.id in selection }
            require(visible.isNotEmpty() && visible.size == selection.size) { "Select visible worksheets." }
            visible
        }
        val files = mutableListOf<File>()
        val labels = mutableListOf<String>()
        var completed: File? = null
        try {
            for ((i, tab) in tabs.withIndex()) {
                currentCoroutineContext().ensureActive()
                if (tab != null) progress("Worksheet ${i+1} of ${tabs.size}")
                val part = DirectPdf.create(context, DirectPdf.officeSnapshot(web, tab?.id),
                    layout.orientation == "Landscape", tab != null && layout.scale == "Page", layout)
                files.add(part)
                require(files.sumOf { it.length() } <= 64L * 1024 * 1024) { "PDF too large. Select fewer worksheets." }
                val pages = withContext(Dispatchers.IO) { PDDocument.load(part).use { it.numberOfPages } }
                repeat(pages) { labels.add(tab?.name.orEmpty()) }
            }
            val file = if (files.size == 1) files.first() else {
                progress("Combining worksheets…")
                val parts = files.toList()
                val destination = File(parts.first().parentFile, "${UUID.randomUUID()}.pdf")
                files.add(destination)
                withContext(Dispatchers.IO) {
                    PDDocument().use { merged ->
                        val merger = PDFMergerUtility()
                        for (part in parts) {
                            ensureActive()
                            PDDocument.load(part).use { merger.appendDocument(merged, it) }
                        }
                        merged.save(destination)
                    }
                    require(destination.length() in 8L..64L * 1024 * 1024) { "PDF too large. Select fewer worksheets." }
                    PDDocument.load(destination).use { require(it.numberOfPages == labels.size) { "Incomplete PDF." } }
                }
                destination
            }
            completed = file
            return OfficeResult(file, labels)
        } finally {
            files.filter { it != completed }.forEach { it.delete() }
        }
    }
}
