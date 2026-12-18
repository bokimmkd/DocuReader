package com.blw.documentreader

import android.content.Intent
import android.content.pm.ActivityInfo
import android.content.res.Configuration
import android.net.Uri
import android.os.SystemClock
import androidx.core.content.FileProvider
import androidx.lifecycle.ViewModelProvider
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.UiDevice
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

@RunWith(AndroidJUnit4::class)
class RotationDocumentTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context = instrumentation.targetContext
    private val device = UiDevice.getInstance(instrumentation)
    private val mime = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"

    private fun fixture(name: String): Uri {
        val file = File(context.cacheDir, "shared-documents/$name.docx")
        file.parentFile!!.mkdirs()
        instrumentation.context.assets.open("word.docx").use { input ->
            file.outputStream().use { input.copyTo(it) }
        }
        return FileProvider.getUriForFile(context, context.packageName + ".files", file)
    }

    private fun open(uri: Uri, send: Boolean) = Intent(context, MainActivity::class.java).apply {
        if (send) {
            action = Intent.ACTION_SEND
            type = mime
            putExtra(Intent.EXTRA_STREAM, uri)
        } else {
            action = Intent.ACTION_VIEW
            setDataAndType(uri, mime)
        }
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }

    private fun waitFor(message: String, predicate: () -> Boolean) {
        val deadline = SystemClock.elapsedRealtime() + 15000
        while (SystemClock.elapsedRealtime() < deadline) {
            if (predicate()) return
            SystemClock.sleep(150)
        }
        throw AssertionError(message)
    }

    private fun verify(send: Boolean) {
        val first = fixture("first")
        val second = fixture("second")
        ActivityScenario.launch<MainActivity>(open(first, send).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)).use { scenario ->
            fun checkDocument(uri: Uri, name: String) {
                waitFor("Missing title $name after delivery or rotation") {
                    device.hasObject(By.text("$name.docx"))
                }
                instrumentation.waitForIdleSync()
                scenario.onActivity {
                    val model = ViewModelProvider(it)[MainViewModel::class.java]
                    assertEquals(uri, model.officeUri)
                    assertEquals(uri.toString(), model.current?.uri)
                    assertEquals(uri.toString(), model.recent.first().uri)
                }
            }
            checkDocument(first, "first")
            scenario.onActivity {
                val model = ViewModelProvider(it)[MainViewModel::class.java]
                model.closeDocument()
                model.openDocument(second)
            }
            checkDocument(second, "second")
            for ((requested, expected) in listOf(
                ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE to Configuration.ORIENTATION_LANDSCAPE,
                ActivityInfo.SCREEN_ORIENTATION_PORTRAIT to Configuration.ORIENTATION_PORTRAIT
            )) {
                scenario.onActivity { it.requestedOrientation = requested }
                waitFor("Device did not rotate") { context.resources.configuration.orientation == expected }
                // Allow first draw and deferred intent processing to finish.
                SystemClock.sleep(1200)
                checkDocument(second, "second")
                println("ROTATION PASS: send=$send orientation=$expected second.docx")
            }
            scenario.recreate()
            SystemClock.sleep(1200)
            checkDocument(second, "second")
            scenario.onActivity { ViewModelProvider(it)[MainViewModel::class.java].closeDocument() }
            scenario.recreate()
            SystemClock.sleep(1200)
            scenario.onActivity {
                assertTrue(ViewModelProvider(it)[MainViewModel::class.java].current == null)
                // ActivityScenario tracks lifecycle by the launch intent's filter.
                // Reopen via the same action to keep teardown attached after setIntent.
                it.startActivity(open(first, send).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP))
            }
            checkDocument(first, "first")
            println("ROTATION PASS: send=$send closed file stayed closed, new intent accepted")
        }
    }

    // User path: open an attachment, leave the reader, then rotate on the
    // main screen. A title can also appear in Recent, so assert navigation,
    // active URI and the displayed tab, not absence of the file name.
    private fun backAndRotate(send: Boolean) {
        val attachment = fixture("rotation-back")
        val launch = open(attachment, send).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        ActivityScenario.launch<MainActivity>(launch).use { scenario ->
            waitFor("Attachment was not opened") {
                device.hasObject(By.text("rotation-back.docx"))
            }
            if (send) {
                waitFor("Reader Back button missing") { device.hasObject(By.desc("Back")) }
                device.findObject(By.desc("Back")).click()
            } else {
                device.pressBack()
            }
            waitFor("Back did not return to Home") { device.hasObject(By.text("Open document")) }
            val marker = if (send) "Saved" else "Open document"
            if (send) {
                device.findObject(By.text("Library")).click()
                waitFor("Library missing") { device.hasObject(By.text(marker)) }
            }
            for ((requested, expected) in listOf(
                ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE to Configuration.ORIENTATION_LANDSCAPE,
                ActivityInfo.SCREEN_ORIENTATION_PORTRAIT to Configuration.ORIENTATION_PORTRAIT
            )) {
                scenario.onActivity { it.requestedOrientation = requested }
                waitFor("Device did not rotate") { context.resources.configuration.orientation == expected }
                SystemClock.sleep(1500)
                instrumentation.waitForIdleSync()
                scenario.onActivity {
                    val model = ViewModelProvider(it)[MainViewModel::class.java]
                    assertTrue("Closed attachment reopened after rotation",
                        model.current == null && model.officeUri == null && !model.busy)
                }
                assertTrue("Lost the active tab after Back", device.hasObject(By.text(marker)))
                assertTrue("Navigation missing", device.hasObject(By.text("Library")))
                println("BACK PASS: send=$send orientation=$expected tab marker=$marker")
            }
        }
    }

    @Test fun systemBackThenRotateHome() = backAndRotate(false)
    @Test fun toolbarBackThenRotateLibrary() = backAndRotate(true)

    @Test fun viewThenAnotherDocument() = verify(false)
    @Test fun sendThenAnotherDocument() = verify(true)
}
