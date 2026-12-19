package com.blw.documentreader

import android.content.Intent
import android.graphics.Color
import android.graphics.Paint
import android.graphics.pdf.PdfDocument
import androidx.core.content.FileProvider
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.*
import com.blw.documentreader.pdf.PdfSession
import com.tom_roush.pdfbox.pdmodel.PDDocument
import kotlinx.coroutines.runBlocking
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

@RunWith(AndroidJUnit4::class)
class PdfFindTest {
    private val inst get() = InstrumentationRegistry.getInstrumentation()
    private val context get() = inst.targetContext
    private fun uri(file: File) = FileProvider.getUriForFile(context, "${context.packageName}.files", file)
    private fun sample(): File {
        val file = File(context.filesDir, "library/find-ten.pdf").also { it.parentFile!!.mkdirs() }
        val paint = Paint().apply { color = Color.BLACK; textSize = 22f }
        val doc = PdfDocument()
        try {
            repeat(2) { n ->
                val page = doc.startPage(PdfDocument.PageInfo.Builder(600, 840, n + 1).create())
                repeat(5) { i ->
                    page.canvas.drawText("Reader test ${i+1} пример", 80f, 100f + i * 165f, paint)
                }
                doc.finishPage(page)
            }
            file.outputStream().use { doc.writeTo(it) }
        } finally { doc.close() }
        return file
    }

    @Test fun findsWordsAndPhrasesAcrossPages() = runBlocking {
        val file = sample()
        PdfSession.open(context, uri(file)).use { session ->
            val matches = session.findText("rEaDeR").hits
            assertEquals(List(5) { 0 } + List(5) { 1 }, matches.map { it.page })
            matches.forEachIndexed { i, hit ->
                val rect = hit.boxes.first()
                assertEquals(80f / 600f, rect.left, .012f)
                assertEquals((100f + (i % 5) * 165f) / 840f, rect.cy, .03f)
                assertTrue(rect.right > rect.left && rect.bottom > rect.top)
            }
            assertEquals(10, session.findText("ПРИМЕР").hits.size)
            assertEquals(2, session.findText("reader  test 3").hits.size)
            assertTrue(session.findText("missing").hits.isEmpty())
            assertTrue(session.findText(" ").hits.isEmpty())
            assertEquals(listOf(0, 1), session.search("test"))
        }
    }

    @Test fun matchesAfterBlankPageKeepTheirPageIndex() = runBlocking {
        val file = File(sample().parentFile, "find-many.pdf")
        PDDocument.load(sample()).use { doc ->
            val first = doc.getPage(0)
            doc.pages.insertBefore(com.tom_roush.pdfbox.pdmodel.PDPage(), first)
            doc.save(file)
        }
        PdfSession.open(context, uri(file)).use { session ->
            val hits = session.findText("e").hits
            assertEquals(30, hits.size)
            assertEquals(1, hits.first().page)
            assertEquals(2, hits.last().page)
        }
    }

    @Test fun rotatedPagesAlignWithInk() = runBlocking {
        val original = sample()
        val rotated = File(original.parentFile, "find-rotated.pdf")
        for (angle in listOf(0, 90, 180, 270)) {
            PDDocument.load(original).use { doc ->
                doc.getPage(0).rotation = angle
                doc.save(rotated)
            }
            PdfSession.open(context, uri(rotated)).use { session ->
                val bmp = session.render(0, 840)
                try {
                    val hits = session.findText("reader").byPage[0].orEmpty()
                    assertEquals("Rotation $angle", 5, hits.size)
                    for (hit in hits) {
                        val rect = hit.boxes.first()
                        var ink = 0
                        for (y in (rect.top*bmp.height).toInt() until (rect.bottom*bmp.height).toInt())
                            for (x in (rect.left*bmp.width).toInt() until (rect.right*bmp.width).toInt())
                                if (Color.red(bmp.getPixel(x, y)) < 140) ink++
                        assertTrue("No ink inside result at $angle", ink > 10)
                    }
                } finally { bmp.recycle() }
            }
        }
    }

    @Test fun findsNavigatesZoomsAndClears() {
        val file = sample()
        val before = file.readBytes()
        val device = UiDevice.getInstance(inst)
        val intent = Intent(context, MainActivity::class.java).setAction(Intent.ACTION_VIEW)
            .setDataAndType(uri(file), "application/pdf").addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        fun get(selector: BySelector) = requireNotNull(device.wait(Until.findObject(selector), 16000)) { selector.toString() }
        fun colors(expectMarks: Boolean) {
            device.waitForIdle()
            Thread.sleep(450)
            val rect = get(By.desc("Page 1")).visibleBounds
            val bmp = inst.uiAutomation.takeScreenshot()
            try {
                var orange = 0
                var yellow = 0
                for (y in rect.top until rect.bottom step 2) for (x in rect.left until rect.right step 2) {
                    val c = bmp.getPixel(x,y)
                    if (Color.red(c)>240 && Color.green(c) in 170..216 && Color.blue(c)<160) orange++
                    if (Color.red(c)>240 && Color.green(c)>224 && Color.blue(c) in 110..206) yellow++
                }
                assertEquals("orange pixels=$orange", expectMarks, orange > 20)
                assertEquals("yellow pixels=$yellow", expectMarks, yellow > 20)
            } finally { bmp.recycle() }
        }
        ActivityScenario.launch<MainActivity>(intent).use {
            get(By.desc("Page 1"))
            get(By.text("Find")).click()
            get(By.clazz("android.widget.EditText")).text = "reader"
            device.waitForIdle()
            device.findObjects(By.text("Find")).last().click()
            get(By.text("1 / 10"))
            colors(true)
            get(By.desc("Next match")).click()
            get(By.text("2 / 10"))
            colors(true)
            get(By.desc("Page 1")).pinchOpen(.5f)
            device.waitForIdle()
            get(By.desc("Next match")).click()
            get(By.text("3 / 10"))
            colors(true)
            repeat(3) { get(By.desc("Next match")).click(); device.waitForIdle() }
            get(By.text("6 / 10"))
            get(By.desc("Page 2"))
            get(By.desc("Previous match")).click()
            get(By.text("5 / 10"))
            get(By.desc("Clear highlights")).click()
            get(By.desc("Previous page"))
            colors(false)
        }
        assertArrayEquals(before, file.readBytes())
    }
}
