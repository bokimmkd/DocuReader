package com.blw.documentreader

import android.content.Intent
import android.net.Uri
import android.webkit.WebView
import androidx.core.content.FileProvider
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.*
import com.blw.documentreader.formats.ImageDocument
import com.blw.documentreader.printing.DirectPdf
import com.blw.documentreader.printing.PdfSnapshot
import com.blw.documentreader.printing.TextHtml
import com.blw.documentreader.data.TextContent
import com.blw.documentreader.ui.OfficeWebView
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.text.PDFTextStripper
import kotlinx.coroutines.*
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File
import kotlin.coroutines.resume

@RunWith(AndroidJUnit4::class)
class DirectPdfExportTest {
    private val inst get() = InstrumentationRegistry.getInstrumentation()
    private val context get() = inst.targetContext
    private val output get() = File(context.getExternalFilesDir(null), "direct-pdf-qa").also { it.mkdirs() }
    private fun fixture(name: String): Uri {
        val f = File(context.filesDir, "library/$name"); f.parentFile!!.mkdirs()
        inst.context.assets.open(name).use { i -> f.outputStream().use { i.copyTo(it) } }
        return FileProvider.getUriForFile(context, "${context.packageName}.files", f)
    }
    private suspend fun js(web: WebView, script: String): String = withContext(Dispatchers.Main) {
        suspendCancellableCoroutine { c -> web.evaluateJavascript(script) { if (c.isActive) c.resume(it ?: "null") } }
    }
    private fun info(f: File): Pair<Int, String> = PDDocument.load(f).use { pdf ->
        pdf.numberOfPages to PDFTextStripper().getText(pdf)
    }
    private fun assertPrintableMargins(file: File) {
        android.os.ParcelFileDescriptor.open(file, android.os.ParcelFileDescriptor.MODE_READ_ONLY).use { fd ->
            android.graphics.pdf.PdfRenderer(fd).use { renderer ->
                for (n in 0 until renderer.pageCount) renderer.openPage(n).use { page ->
                    val bmp = android.graphics.Bitmap.createBitmap(page.width, page.height, android.graphics.Bitmap.Config.ARGB_8888)
                    try {
                        bmp.eraseColor(android.graphics.Color.WHITE)
                        page.render(bmp, null, null, android.graphics.pdf.PdfRenderer.Page.RENDER_MODE_FOR_PRINT)
                        var marks = 0
                        var visibleInk = 0
                        for (y in 0 until bmp.height) for (x in 0 until bmp.width) {
                            val color = bmp.getPixel(x,y)
                            val ink = android.graphics.Color.red(color)<235 || android.graphics.Color.green(color)<235 || android.graphics.Color.blue(color)<235
                            if (ink) visibleInk++
                            if (x < 20 || y < 20 || x >= bmp.width-20 || y >= bmp.height-20) {
                                if (ink) marks++
                            }
                        }
                        assertEquals("Content entered outer print margin, ${file.name} page ${n+1}", 0, marks)
                        assertTrue("PDF contains text but paints an empty page: ${file.name} page ${n+1}", visibleInk > 100)
                    } finally { bmp.recycle() }
                }
            }
        }
    }
    @Test fun veryWideExcelInvoiceFitsPortraitAndLandscapeWithoutDroppingRightColumns() = runBlocking {
        val columns = (1..14).joinToString("") { "<th>HEADER$it</th>" }
        val rows = (1..40).joinToString("") { row ->
            "<tr>" + (1..14).joinToString("") { col ->
                "<td>ROW${row}_COLUMN${col}_END</td>"
            } + "</tr>"
        }
        val snapshot = PdfSnapshot.local(
            "<style>table.sheet{border-collapse:collapse;table-layout:fixed}" +
                ".sheet th,.sheet td{min-width:118px;padding:6px;border:1px solid #777;" +
                "white-space:nowrap;font-size:13px}</style>" +
                "<table class='sheet'><thead><tr>$columns</tr></thead><tbody>$rows</tbody></table>"
        )
        ActivityScenario.launch(PrintTestActivity::class.java).use { scenario ->
            lateinit var host: android.content.Context
            scenario.onActivity { host = it }
            for (landscape in listOf(false, true)) {
                val file = withTimeout(120000) { DirectPdf.create(host, snapshot, landscape) }
                try {
                    file.copyTo(File(output, "wide-invoice-${if (landscape) "landscape" else "portrait"}.pdf"), overwrite = true)
                    assertPrintableMargins(file)
                    PDDocument.load(file).use { pdf ->
                        assertTrue("Wide worksheet produced an empty PDF", pdf.numberOfPages > 0)
                        val text = PDFTextStripper().getText(pdf).filterNot { it.isWhitespace() }
                        assertTrue("First column lost", text.contains("ROW1_COLUMN1_END"))
                        assertTrue("Last column lost", text.contains("ROW40_COLUMN14_END"))
                        for (row in 1..40) for (col in 1..14)
                            assertTrue("Missing cell $row/$col", text.contains("ROW${row}_COLUMN${col}_END"))
                        for (col in 1..14) assertTrue("Missing header $col", text.contains("HEADER$col"))
                        assertEquals("Orientation mismatch", landscape,
                            pdf.getPage(0).mediaBox.width > pdf.getPage(0).mediaBox.height)
                    }
                } finally { file.delete() }
            }
        }
    }

    @Test fun officeDocumentsPaintInsideTheActualReaderScreen() = runBlocking {
        for ((name, mime) in listOf("word.docx" to "application/vnd.openxmlformats-officedocument.wordprocessingml.document", "excel.xlsx" to "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet")) {
            val intent = Intent(context, MainActivity::class.java).setAction(Intent.ACTION_VIEW)
                .setDataAndType(fixture(name), mime).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            ActivityScenario.launch<MainActivity>(intent).use { scenario ->
                var found: WebView? = null
                fun find(view: android.view.View): WebView? {
                    if (view is WebView && view.url.orEmpty().contains("/assets/office/reader.html")) return view
                    if (view is android.view.ViewGroup) for (i in 0 until view.childCount) find(view.getChildAt(i))?.let { return it }
                    return null
                }
                withTimeout(20000) { while (found == null) { scenario.onActivity { found = find(it.window.decorView) }; delay(100) } }
                val web = requireNotNull(found)
                withTimeout(90000) { while (js(web, "window.officeReady===true") != "true") delay(150) }
                delay(1500)
                val geometry = js(web, "JSON.stringify({innerWidth,innerHeight,scrollX,scrollY,body:document.body.getBoundingClientRect().toJSON(),viewport:document.getElementById('viewport').getBoundingClientRect().toJSON(),content:document.getElementById('content').getBoundingClientRect().toJSON()})")
                File(output, "$name-screen-geometry.json").writeText(geometry)
                val rect = android.graphics.Rect()
                scenario.onActivity { val xy = IntArray(2); web.getLocationOnScreen(xy); rect.set(xy[0],xy[1],xy[0]+web.width,xy[1]+web.height) }
                val bitmap = inst.uiAutomation.takeScreenshot()
                try {
                    File(output, "$name-reader-screen.png").outputStream().use { bitmap.compress(android.graphics.Bitmap.CompressFormat.PNG,100,it) }
                    var paper = 0; var ink = 0; var samples = 0
                    for (y in (rect.top+20).coerceAtLeast(0) until (rect.bottom-20).coerceAtMost(bitmap.height) step 3)
                        for (x in (rect.left+20).coerceAtLeast(0) until (rect.right-20).coerceAtMost(bitmap.width) step 3) {
                            val c=bitmap.getPixel(x,y); val r=android.graphics.Color.red(c); val g=android.graphics.Color.green(c); val b=android.graphics.Color.blue(c)
                            samples++; if (r>248 && g>248 && b>248) paper++; if (r<160 && g<160 && b<160) ink++
                        }
                    assertTrue("$name screen is blank: paper=$paper ink=$ink samples=$samples geometry=$geometry", paper>samples/10 && ink>100)
                } finally { bitmap.recycle() }
            }
        }
    }

    @Test fun exportVisibleWorksheetsInWorkbookOrder() = runBlocking {
        ActivityScenario.launch(PrintTestActivity::class.java).use { scenario ->
            lateinit var web: WebView
            scenario.onActivity { a -> web = OfficeWebView.create(a, fixture("tabs.xlsx"), "Excel"); a.setContentView(web) }
            try {
                withTimeout(30000) { while (js(web, "window.officeReady===true") != "true") delay(150) }
                val tabs = DirectPdf.visibleSheets(web)
                assertEquals(listOf("First","Second","Third"), tabs.map { it.name })
                assertTrue(tabs.first().current)
                val zoom = js(web, "window.getOfficeZoom()")
                val layout = com.blw.documentreader.printing.OfficeLayout(paper = "A5")
                for (subset in listOf(listOf(0), listOf(2,0), listOf(0,1,2))) {
                    val expected = subset.sorted().map { tabs[it].name }
                    val result = com.blw.documentreader.printing.OfficeExport.prepare(web.context, web, layout,
                        subset.map { tabs[it].id }.toSet())
                    try {
                        assertEquals(expected, result.labels)
                        PDDocument.load(result.file).use { doc ->
                            assertEquals(expected.size, doc.numberOfPages)
                            expected.forEachIndexed { i, label ->
                                val page = doc.getPage(i).mediaBox
                                assertEquals(420f, minOf(page.width,page.height), 2f)
                                assertEquals(label == "Third", page.width > page.height)
                                val text = PDFTextStripper().apply { startPage = i+1; endPage = i+1 }.getText(doc)
                                assertEquals(label + "Visible", text.filterNot { it.isWhitespace() })
                            }
                        }
                    } finally { result.file.delete() }
                }
                assertEquals(tabs, DirectPdf.visibleSheets(web))
                assertEquals(zoom, js(web, "window.getOfficeZoom()"))
                assertTrue(runCatching { DirectPdf.officeSnapshot(web, 2) }.isFailure)
                Unit
            } finally { scenario.onActivity { web.destroy() } }
        }
    }

    @Test fun visibleCachedResultsAndLastRowReachPdfSnapshot() = runBlocking {
        ActivityScenario.launch(PrintTestActivity::class.java).use { scenario ->
            lateinit var web: WebView
            scenario.onActivity { a -> web = OfficeWebView.create(a, fixture("mixed.xlsx"), "Excel"); a.setContentView(web) }
            try {
                withTimeout(30000) { while (js(web, "window.officeReady===true") != "true") {
                    val status = js(web, "document.getElementById('status')?.textContent")
                    assertFalse(status, status.contains("Cannot display"))
                    delay(150)
                } }
                assertEquals("1", js(web, "document.getElementById('sheet').options.length"))
                val html = DirectPdf.officeSnapshot(web).html
                assertFalse(html.contains("PRIVATE_"))
                val cells = org.jsoup.Jsoup.parse(html).select("td").eachText()
                assertTrue(cells.containsAll(listOf("25%", "0%", "VISIBLE_END")))
            } finally { scenario.onActivity { web.destroy() } }
        }
    }

    @Test fun officeZoomIsIndependentPerWordPageAndWorksheet() = runBlocking {
        for ((name, type) in listOf("word.docx" to "Word", "excel.xlsx" to "Excel")) {
            ActivityScenario.launch(PrintTestActivity::class.java).use { scenario ->
                lateinit var web: WebView
                scenario.onActivity { a -> web = OfficeWebView.create(a, fixture(name), type); a.setContentView(web) }
                try {
                    withTimeout(90000) { while (js(web, "window.officeReady===true") != "true") delay(150) }
                    val device = UiDevice.getInstance(inst)
                    val view = device.wait(Until.findObject(By.clazz(WebView::class.java.name)), 10000)!!
                    val beforePinch = js(web, "window.getOfficeZoom()").toFloat()
                    val neighborBeforePinch = if (type == "Word") js(web, "document.querySelectorAll('section.docx')[1].style.zoom") else null
                    view.pinchOpen(.65f)
                    device.waitForIdle(); delay(400)
                    assertTrue("$type pinch did not zoom content", js(web, "window.getOfficeZoom()").toFloat() > beforePinch * 1.1f)
                    if (type == "Word") {
                        assertEquals("Pinch changed neighboring Word page", neighborBeforePinch, js(web, "document.querySelectorAll('section.docx')[1].style.zoom"))
                        assertTrue(js(web, "document.querySelectorAll('section.docx').length").toInt() >= 2)
                        val otherZoom = js(web, "document.querySelectorAll('section.docx')[1].style.zoom")
                        js(web, "window.setOfficeZoom(2)")
                        assertEquals("2", js(web, "window.getOfficeZoom()"))
                        assertEquals("Neighbor Word page changed zoom", otherZoom, js(web, "document.querySelectorAll('section.docx')[1].style.zoom"))
                        val rect = view.visibleBounds
                        // A Word page pans inside its own horizontal scroller. Measure the
                        // rendered edges, not the shared viewport (which belongs to Excel).
                        val page = "document.querySelector('section.docx')"
                        // A zoomed DOMRect can use page-local units on older WebViews.
                        // Check the unscaled scroll range and hit-test the visible page.
                        val pane = "$page.parentElement"
                        val atRight = "$pane.scrollWidth - $pane.clientWidth - $pane.scrollLeft"
                        val hit = "document.elementFromPoint(innerWidth - 4, innerHeight / 2)?.closest('section.docx') === $page"
                        val neighbor = "document.querySelectorAll('section.docx')[1].getBoundingClientRect().left"
                        val otherLeft = js(web, neighbor).toFloat()
                        js(web, "window.scrollTo(0,0);$page.parentElement.scrollLeft=0")
                        assertEquals("Word left edge unreachable", 0f, js(web, "$pane.scrollLeft").toFloat(), 2f)
                        val left = rect.left + rect.width() / 5
                        val right = rect.left + rect.width() * 4 / 5
                        device.swipe(right, rect.centerY(), left, rect.centerY(), 30)
                        device.waitForIdle(); delay(300)
                        assertTrue("Zoomed Word did not pan horizontally", js(web, "$pane.scrollLeft").toFloat() > 20f)
                        assertEquals("Pan moved the neighboring page", otherLeft, js(web, neighbor).toFloat(), 2f)
                        // Move near each boundary and use a real one-finger swipe to reach it.
                        js(web, "$page.parentElement.scrollLeft=$page.parentElement.scrollWidth-$page.parentElement.clientWidth-50")
                        device.swipe(right, rect.centerY(), left, rect.centerY(), 30)
                        device.waitForIdle(); delay(300)
                        assertEquals("Word right edge unreachable", 0f, js(web, atRight).toFloat(), 2f)
                        assertEquals("Word page missing at right edge", "true", js(web, hit))
                        js(web, "$page.parentElement.scrollLeft=50")
                        device.swipe(left, rect.centerY(), right, rect.centerY(), 30)
                        device.waitForIdle(); delay(300)
                        assertEquals("Cannot return to left edge", 0f, js(web, "$pane.scrollLeft").toFloat(), 2f)
                        assertEquals("Word page missing at left edge", "true", js(web, hit.replace("innerWidth - 4", "4")))
                        assertEquals("Pan moved the neighboring page", otherLeft, js(web, neighbor).toFloat(), 2f)
                        device.swipe(rect.centerX(), rect.top + rect.height() * 4 / 5, rect.centerX(), rect.top + rect.height() / 3, 30)
                        device.waitForIdle(); delay(300)
                        assertTrue("Zoomed Word did not scroll vertically", js(web, "window.scrollY").toFloat() > 20f)
                        js(web, "window.fitOfficePage()")
                        assertTrue(js(web, "window.getOfficeZoom()").toFloat() <= 1f)
                    } else {
                        js(web, "window.setOfficeZoom(2);document.getElementById('viewport').scrollLeft=0")
                        val rect = view.visibleBounds
                        device.swipe(rect.left + rect.width() * 4 / 5, rect.centerY(), rect.left + rect.width() / 5, rect.centerY(), 30)
                        device.waitForIdle(); delay(300)
                        assertTrue("Zoomed Excel did not pan with one finger", js(web, "document.getElementById('viewport').scrollLeft").toFloat() > 20f)
                        js(web, "document.getElementById('sheet').selectedIndex=1;document.getElementById('sheet').onchange()")
                        assertTrue("Next worksheet inherited zoom", js(web, "window.getOfficeZoom()").toFloat() <= 1f)
                        js(web, "window.setOfficeZoom(1.5)")
                        js(web, "document.getElementById('sheet').selectedIndex=0;document.getElementById('sheet').onchange()")
                        assertEquals("2", js(web, "window.getOfficeZoom()"))
                        js(web, "document.getElementById('sheet').selectedIndex=1;document.getElementById('sheet').onchange()")
                        assertEquals("1.5", js(web, "window.getOfficeZoom()"))
                    }
                } finally { withContext(Dispatchers.Main) { web.destroy() } }
            }
        }
    }

    @Test fun directWordExcelAndTextKeepContentCyrillicAndPaginationIndependentOfZoom() = runBlocking {
        for ((name, type, first, last) in listOf(
            listOf("word.docx", "Word", "WORD_START", "WORD_END"),
            listOf("excel.xlsx", "Excel", "EXCEL_START", "EXCEL_END"),
            listOf("text.txt", "TXT", "TXT_START", "TXT_END"),
            listOf("sample.csv", "CSV", "CSV_START", "CSV_END"))) {
            val uri = fixture(name)
            ActivityScenario.launch(PrintTestActivity::class.java).use { scenario ->
                lateinit var web: WebView
                scenario.onActivity { a -> web = OfficeWebView.create(a, uri, if (type in listOf("TXT", "CSV")) "Word" else type); a.setContentView(web) }
                try {
                    if (type !in listOf("TXT", "CSV")) withTimeout(90000) { while (js(web, "window.officeReady===true") != "true") delay(150) }
                    val results = mutableListOf<Pair<Int, String>>()
                    for (zoom in listOf(0.5, 2.0)) {
                        val source = if (type in listOf("TXT", "CSV")) {
                            val text = inst.context.assets.open(name).use { TextContent.read(it) }
                            PdfSnapshot.local(if(type == "TXT") TextHtml.document(text) else com.blw.documentreader.formats.LocalFormats.wrap(com.blw.documentreader.formats.LocalFormats.csv(text)))
                        } else {
                            js(web, "window.setOfficeZoom($zoom)")
                            assertEquals("null", js(web, "window.prepareOfficePrint(${type=="Excel"})"))
                            DirectPdf.officeSnapshot(web)
                        }
                        val f = DirectPdf.create(web.context, source, type in listOf("Excel", "CSV"))
                        val copy = File(output, "${type.lowercase()}-$zoom.pdf"); f.copyTo(copy, overwrite = true); f.delete()
                        assertPrintableMargins(copy)
                        val value = info(copy)
                        val compact = value.second.filterNot { it.isWhitespace() }
                        assertTrue("Missing first marker $name", compact.contains(first.filterNot { it.isWhitespace() }))
                        assertTrue("Missing last marker $name", compact.contains(last.filterNot { it.isWhitespace() }))
                        assertTrue("Missing Cyrillic $name", compact.contains("Кирилица"))
                        if (type in listOf("Word", "TXT")) for (symbol in "∈∉∪∩⊂≤≥ℕπΩ∞")
                            assertTrue("Missing math symbol $symbol in $name", value.second.contains(symbol))
                        assertTrue("Not paginated $name", value.first >= 2)
                        if (type == "Word") for (n in 0 until 35) assertTrue("Missing Word paragraph $n", compact.contains("Wordcontent${n}withUnicode:"))
                        if (type == "TXT") for (n in 0 until 150) assertTrue("Missing TXT line $n", compact.contains("Line${n}Македонски"))
                        if (type == "CSV") for (n in 0 until 80) assertTrue("Missing CSV row $n", compact.contains("Line${n}${n}Текст"))
                        if (type == "Excel") {
                            assertFalse(value.second.contains("OTHER_SHEET_NOT_SELECTED"))
                            for (n in 2 until 150) assertTrue("Missing Excel row $n", Regex("Item\\s+${n}\\s+${n}\\s").containsMatchIn(value.second))
                        }
                        PDDocument.load(copy).use { pdf ->
                            for (n in 1..pdf.numberOfPages) {
                                val stripper = PDFTextStripper().apply { startPage = n; endPage = n }
                                assertTrue("Blank page $n in $name", stripper.getText(pdf).isNotBlank())
                            }
                            assertEquals(type in listOf("Excel", "CSV"), pdf.getPage(0).mediaBox.width > pdf.getPage(0).mediaBox.height)
                        }
                        results.add(value)
                    }
                    assertEquals("Reader zoom changed page count $name", results[0].first, results[1].first)
                    assertEquals("Reader zoom changed PDF text $name", results[0].second, results[1].second)
                } finally { scenario.onActivity { web.destroy() } }
            }
        }
        for (name in listOf("picture.png", "picture.jpg")) {
            val page = ImageDocument.read(context, fixture(name))
            val f = DirectPdf.create(context, PdfSnapshot.local(page.html, true), false)
            f.copyTo(File(output, name + ".pdf"), overwrite = true); f.delete()
        }
    }
    @Test fun mergedInvoicePreservesColumnsAndFitsOnePageAtAnyReaderZoom() = runBlocking {
        val uri = fixture("layout-invoice.xlsx")
        ActivityScenario.launch(PrintTestActivity::class.java).use { scenario ->
            lateinit var web: WebView
            scenario.onActivity { a -> web = OfficeWebView.create(a, uri, "Excel"); a.setContentView(web) }
            try {
                withTimeout(90000) {
                    while (js(web, "window.officeReady===true") != "true") {
                        val status = js(web, "document.getElementById('status').textContent")
                        assertFalse("Excel failed to open: $status", status.contains("Cannot display document"))
                        delay(150)
                    }
                }
                for (zoom in listOf(0.25, 2.0)) {
                    js(web, "window.setOfficeZoom($zoom)")
                    val source = DirectPdf.officeSnapshot(web)
                    val table = org.jsoup.Jsoup.parse(source.html).selectFirst("table.sheet")!!
                    val widths = table.select("colgroup col").map { it.attr("style").substringAfter("width:").substringBefore("px").trim().toDouble() }
                    assertEquals(12, widths.size)
                    assertTrue("Model column lost its original width", widths[2] > widths[5] * 2)
                    assertTrue("Image lost after a merged cell", table.select("td[data-sheet-column=3] img").isNotEmpty())
                    for (landscape in listOf(false, true)) {
                        val file = DirectPdf.create(web.context, source, landscape, fitSheetToPage = true)
                        try {
                            file.copyTo(File(output, "layout-invoice-$zoom-${if (landscape) "landscape" else "portrait"}.pdf"), true)
                            assertPrintableMargins(file)
                            val rendered = info(file)
                            assertEquals("Fit sheet to one page split the invoice", 1, rendered.first)
                            val compact = rendered.second.filterNot { it.isWhitespace() }
                            for (marker in listOf("INVOICE_LAYOUT_START", "RIGHTMOST_CBM", "TOTAL_RIGHT", "INVOICE_LAYOUT_END"))
                                assertTrue("Invoice content missing: $marker", compact.contains(marker))
                            for (row in 7..38) {
                                assertTrue("Model was reflowed or lost", rendered.second.contains("Model-$row-Premium"))
                                assertTrue("Rightmost cell missing", compact.contains("END_$row"))
                            }
                            PDDocument.load(file).use { pdf ->
                                assertEquals(landscape, pdf.getPage(0).mediaBox.width > pdf.getPage(0).mediaBox.height)
                                assertTrue("Worksheet image missing from PDF", pdf.getPage(0).resources.xObjectNames.any { pdf.getPage(0).resources.getXObject(it) is com.tom_roush.pdfbox.pdmodel.graphics.image.PDImageXObject })
                            }
                        } finally { file.delete() }
                    }
                }
            } finally { scenario.onActivity { web.destroy() } }
        }
    }
    @Test fun wideExcelUsesFitToPageInPortraitAndLandscape() = runBlocking {
        val uri = fixture("wide-excel.xlsx")
        ActivityScenario.launch(PrintTestActivity::class.java).use { scenario ->
            lateinit var web: WebView
            scenario.onActivity { a ->
                web = OfficeWebView.create(a, uri, "Excel")
                a.setContentView(web)
            }
            try {
                withTimeout(90000) {
                    while (js(web, "window.officeReady===true") != "true") delay(150)
                }
                assertEquals("null", js(web, "window.prepareOfficePrint(true)"))
                val source = DirectPdf.officeSnapshot(web)
                for (landscape in listOf(false, true)) {
                    val file = DirectPdf.create(web.context, source, landscape)
                    try {
                        val copy = File(output, "wide-excel-${if (landscape) "landscape" else "portrait"}.pdf")
                        file.copyTo(copy, overwrite = true)
                        assertPrintableMargins(copy)
                        val rendered = info(copy)
                        val compact = rendered.second.filterNot { it.isWhitespace() }
                        assertTrue("First worksheet column missing", compact.contains("WIDE_START"))
                        assertTrue("Rightmost worksheet column missing", compact.contains("COL_12_LAST"))
                        assertTrue("Last worksheet row missing", compact.contains("WIDE_END"))
                        assertTrue("Bottom-right cell missing", compact.contains("R36C12"))
                        assertTrue("No exported pages", rendered.first > 0)
                        PDDocument.load(copy).use { pdf ->
                            val isLandscape = pdf.getPage(0).mediaBox.width > pdf.getPage(0).mediaBox.height
                            assertEquals("Selected orientation ignored", landscape, isLandscape)
                        }
                    } finally { file.delete() }
                }
            } finally { scenario.onActivity { web.destroy() } }
        }
    }

    @Test fun worksheetPreservesBothEmojiAndFinalRow() = runBlocking {
        val rows = (1..101).joinToString("") { row ->
            val value = if (row == 92) "🙂👍" else "Тест"
            "<tr><td>$row</td><td>$value</td><td>END_$row</td></tr>"
        }
        val snapshot = PdfSnapshot.local(
            "<style>td{font-size:10px}</style><table class='sheet' data-preserve-columns='true'>" +
                "<colgroup><col style='width:70px'><col style='width:240px'><col style='width:240px'></colgroup>" +
                "<tbody>$rows</tbody></table>"
        )
        ActivityScenario.launch(PrintTestActivity::class.java).use { scenario ->
            lateinit var host: android.content.Context
            scenario.onActivity { host = it }
            val layout = com.blw.documentreader.printing.OfficeLayout(paper = "A4", scale = "Original")
            val file = DirectPdf.create(host, snapshot, false, layout = layout)
            try {
                val text = info(file).second.filterNot { it.isWhitespace() }
                assertTrue(text.contains("92🙂👍END_92"))
                assertTrue(text.contains("101ТестEND_101"))
                assertPrintableMargins(file)
            } finally { file.delete() }
        }
    }

    @Test fun denseWorksheetKeepsSymbolsAndLastColumn() = runBlocking {
        val uri = fixture("dense-grid.xlsx")
        ActivityScenario.launch(PrintTestActivity::class.java).use { scenario ->
            lateinit var web: WebView
            scenario.onActivity { a ->
                web = OfficeWebView.create(a, uri, "Excel")
                a.setContentView(web)
            }
            try {
                withTimeout(90000) {
                    while (js(web, "window.officeReady===true") != "true") delay(150)
                }
                val source = DirectPdf.officeSnapshot(web)
                assertEquals(99, source.html.count { it == '✓' })
                for (fit in listOf(false, true)) {
                    val file = DirectPdf.create(web.context, source, landscape = true, fitSheetToPage = fit)
                    try {
                        assertPrintableMargins(file)
                        val (pages, text) = info(file)
                        val compact = text.filterNot { it.isWhitespace() }
                        if (fit) assertEquals(1, pages)
                        assertEquals(99, compact.count { it == '✓' })
                        assertEquals(198, compact.count { it == 'ü' })
                        assertTrue(compact.contains("GROUP_26"))
                        assertTrue(compact.contains("END_ZZ"))
                    } finally { file.delete() }
                }
            } finally { scenario.onActivity { web.destroy() } }
        }
    }

    private fun click(d: UiDevice, selector: BySelector, timeout: Long = 15000) {
        val end = System.currentTimeMillis() + timeout
        do {
            val n = d.wait(Until.findObject(selector), 800)
            if (n != null) try { n.click(); d.waitForIdle(); return } catch (_: StaleObjectException) { }
        } while (System.currentTimeMillis() < end)
        fail("Missing UI: $selector")
    }
    @Test fun productionPdfButtonUsesFileSavePickerThenOffersActionsAndCancelDoesNotClaimSaved() {
        val d = UiDevice.getInstance(inst)
        val intent = Intent(context, DirectExportTestActivity::class.java).setData(fixture("word.docx"))
        ActivityScenario.launch<DirectExportTestActivity>(intent).use { s ->
            val readyBy = System.currentTimeMillis() + 90000
            var loaded = false
            while (!loaded && System.currentTimeMillis() < readyBy) {
                s.onActivity { loaded = it.ready }; if (!loaded) Thread.sleep(100)
            }
            assertTrue("Office reader was not ready", loaded)
            d.waitForIdle(); Thread.sleep(800)
            click(d, By.desc("Convert to PDF").enabled(true), 90000)
            val visible = d.wait(Until.hasObject(By.text("Save PDF")), 15000)
            if (!visible) {
                d.takeScreenshot(File(output, "missing-save-dialog.png"))
                d.dumpWindowHierarchy(File(output, "missing-save-dialog.xml"))
            }
            assertTrue("Convert button did not open Save dialog", visible)
            d.wait(Until.findObject(By.clazz("android.widget.EditText")), 15000)!!.text = "WReader-direct-export.pdf"
            click(d, By.text("Save PDF"))
            click(d, By.text("Choose another folder"), 120000)
            val field = d.wait(Until.findObject(By.clazz("android.widget.EditText")), 120000)
            assertNotNull("Expected file-save picker, not a printer dialog", field)
            assertTrue("Wrong destination UI: ${d.currentPackageName}", d.currentPackageName.orEmpty().endsWith("documentsui"))
            assertFalse(d.hasObject(By.pkg("com.android.printspooler")))
            field!!.text = "WReader-direct-export.pdf"
            click(d, By.text(java.util.regex.Pattern.compile("SAVE", java.util.regex.Pattern.CASE_INSENSITIVE)))
            assertTrue(d.wait(Until.hasObject(By.text("PDF saved")), 30000))
            assertTrue(d.hasObject(By.text("Open"))); assertTrue(d.hasObject(By.text("Share"))); assertTrue(d.hasObject(By.text("Print")))
            d.waitForIdle(); Thread.sleep(800); d.takeScreenshot(File(output, "saved-pdf-actions.png"))
            s.onActivity { a ->
                assertNotNull(a.saved); assertFalse(a.busy)
                a.vm.clearRecent()
                assertTrue(com.blw.documentreader.data.DocumentStore(context).load().any { it.uri == a.saved.toString() && it.addedAt > 0L })
                val bytes = context.contentResolver.openInputStream(a.saved!!)!!.use { it.readBytes() }
                File(output, "ui-saved-word.pdf").writeBytes(bytes)
                assertTrue(info(File(output, "ui-saved-word.pdf")).second.contains("WORD_END"))
            }
            click(d, By.text("Share"))
            s.onActivity { assertEquals(it.saved, it.shared?.first); assertEquals("WReader-direct-export.pdf", it.shared?.second) }
            click(d, By.desc("Convert to PDF").enabled(true))
            d.wait(Until.findObject(By.clazz("android.widget.EditText")), 15000)!!.text = "WReader-open-export.pdf"
            click(d, By.text("Save PDF"))
            click(d, By.text("Choose another folder"), 120000)
            val nextField = d.wait(Until.findObject(By.clazz("android.widget.EditText")), 120000)
            assertNotNull(nextField); nextField!!.text = "WReader-open-export.pdf"
            click(d, By.text(java.util.regex.Pattern.compile("SAVE", java.util.regex.Pattern.CASE_INSENSITIVE)))
            assertTrue(d.wait(Until.hasObject(By.text("PDF saved")), 30000))
            click(d, By.text("Open"))
            s.onActivity { assertEquals(it.saved, it.opened) }
            click(d, By.desc("Convert to PDF").enabled(true))
            d.wait(Until.findObject(By.clazz("android.widget.EditText")), 15000)!!.text = "WReader-print-export.pdf"
            click(d, By.text("Save PDF"))
            click(d, By.text("Choose another folder"), 120000)
            val printField = d.wait(Until.findObject(By.clazz("android.widget.EditText")), 120000)
            assertNotNull(printField); printField!!.text = "WReader-print-export.pdf"
            click(d, By.text(java.util.regex.Pattern.compile("SAVE", java.util.regex.Pattern.CASE_INSENSITIVE)))
            assertTrue(d.wait(Until.hasObject(By.text("PDF saved")), 30000))
            click(d, By.text("Print"))
            assertTrue("Print must open only after explicit action", d.wait(Until.hasObject(By.pkg("com.android.printspooler")), 30000))
            d.pressBack()
            assertTrue(d.wait(Until.hasObject(By.desc("Convert to PDF").enabled(true)), 15000))
            click(d, By.desc("Convert to PDF").enabled(true))
            d.wait(Until.findObject(By.clazz("android.widget.EditText")), 15000)!!.text = "WReader-default-export.pdf"
            click(d, By.text("Save PDF"))
            assertTrue(d.wait(Until.hasObject(By.textContains("Downloads/WReader")), 120000))
            assertTrue(d.wait(Until.hasObject(By.text("Cancel")), 5000))
            d.waitForIdle()
            d.takeScreenshot(File(output, "device-destination.png"))
            click(d, By.text("Save to device"))
            assertTrue(d.wait(Until.hasObject(By.text("PDF saved")), 30000))
            s.onActivity { a ->
                val uri = requireNotNull(a.saved)
                assertEquals("media", uri.authority)
                assertTrue(com.blw.documentreader.data.DocumentStore(context).load().any { it.uri == uri.toString() && it.savedOnDevice })
                val copy = File(output,"ui-device-word.pdf")
                copy.writeBytes(context.contentResolver.openInputStream(uri)!!.use { it.readBytes() })
                assertTrue(info(copy).second.contains("WORD_END"))
            }
            click(d, By.text("Done"))
            click(d, By.desc("Convert to PDF").enabled(true)); click(d, By.text("Save PDF"))
            click(d, By.text("Choose another folder"), 120000)
            assertNotNull(d.wait(Until.findObject(By.clazz("android.widget.EditText")), 120000))
            d.pressBack()
            assertTrue(d.wait(Until.hasObject(By.text("PDF save canceled.")), 15000))
            assertFalse(d.hasObject(By.text("PDF saved")))
            s.onActivity { assertFalse(it.busy) }
        }
    }
}
