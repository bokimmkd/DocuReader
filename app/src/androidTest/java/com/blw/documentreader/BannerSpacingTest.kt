package com.blw.documentreader

import android.content.res.Configuration
import android.os.SystemClock
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.UiDevice
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

@RunWith(AndroidJUnit4::class)
class BannerSpacingTest {
    @Test fun controlsStayClearBeforeAndAfterLoadInBothOrientations() {
        val inst = InstrumentationRegistry.getInstrumentation()
        val device = UiDevice.getInstance(inst)
        val output = File(inst.targetContext.getExternalFilesDir(null), "workflow-qa").also { it.mkdirs() }
        fun settle() { inst.waitForIdleSync(); Thread.sleep(350); inst.waitForIdleSync() }
        try {
            for (portrait in listOf(true, false)) {
                val direction = if (portrait) "portrait" else "landscape"
                ActivityScenario.launch(BannerTestActivity::class.java).use { scenario ->
                    // Pixel Launcher can force portrait between scenarios. Rotate the test
                    // activity itself, then observe the actual display and resource orientation.
                    val orientation = if (portrait) android.content.pm.ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
                        else android.content.pm.ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE
                    scenario.onActivity { it.requestedOrientation = orientation }
                    if (portrait) device.setOrientationNatural() else device.setOrientationLeft()
                    device.waitForIdle()
                    for (name in listOf("Home","PDF","EPUB","Library","Ad-Free")) {
                        // Rotation may recreate the activity after launch. Its default mode
                        // is PDF, which has no navigation probe. Wait for the right window
                        // and a completed layout before measuring the unchanged 16dp gaps.
                        val wanted = if (portrait) Configuration.ORIENTATION_PORTRAIT else Configuration.ORIENTATION_LANDSCAPE
                        val deadline = SystemClock.uptimeMillis() + 15000
                        var ready = false
                        var configured: BannerTestActivity? = null
                        while (!ready && SystemClock.uptimeMillis() < deadline) {
                            scenario.onActivity { a ->
                                if (a.resources.configuration.orientation == wanted && a.window.decorView.isShown) {
                                    if (configured !== a) {
                                        a.mode = name
                                        a.filled = false
                                        configured = a
                                    } else {
                                        ready = a.mode == name && a.prev > 0f &&
                                            (name == "PDF" || name == "EPUB" || a.next > 0f)
                                    }
                                }
                            }
                            if (!ready) settle()
                        }
                        if (!ready) {
                            device.takeScreenshot(File(output,"orientation-failure.png"))
                            scenario.onActivity { a ->
                                fail("$name $direction not ready: ${a.mode}, ${a.resources.configuration}, prev=${a.prev}, next=${a.next}")
                            }
                        }
                        assertEquals("$name $direction display", portrait, device.displayHeight > device.displayWidth)
                        var y = 0f
                        scenario.onActivity { a ->
                            assertSame(configured, a)
                            assertEquals(name, a.mode)
                            y = a.prev
                            val min = 16 * a.resources.displayMetrics.density - 1.5f
                            if (name == "Ad-Free") assertEquals(a.prev, a.next, 1f) else {
                                assertTrue("$name $direction upper gap", a.top - a.prev >= min)
                                assertTrue(a.bottom > a.top)
                                if (name == "Home" || name == "Library")
                                    assertTrue("$name $direction lower gap: ${a.next - a.bottom}px, min ${min}px", a.next - a.bottom >= min)
                            }
                            a.filled = true
                        }
                        settle()
                        scenario.onActivity { assertEquals("$name $direction jump", y, it.prev, 1f) }
                        device.takeScreenshot(File(output, "spacing-$name-$direction.png"))
                    }
                    // Request only Google's demo ads. Network fill is not required for layout assertions.
                    for (name in listOf("Home","Library")) {
                        scenario.onActivity { it.mode = name; it.sample = true }
                        Thread.sleep(3500)
                        device.takeScreenshot(File(output, "demo-$name-$direction.png"))
                    }
                }
            }
        } finally { device.setOrientationNatural(); device.unfreezeRotation() }
    }
}
