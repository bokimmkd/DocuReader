package com.blw.documentreader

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
                val target = android.content.Intent(inst.targetContext, BannerTestActivity::class.java)
                    .putExtra("horizontal", !portrait).addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
                ActivityScenario.launch<BannerTestActivity>(target).use { scenario ->
                    val deadline = android.os.SystemClock.elapsedRealtime() + 12000
                    while ((device.displayHeight > device.displayWidth) != portrait && android.os.SystemClock.elapsedRealtime() < deadline) settle()
                    settle()
                    assertEquals(direction, portrait, device.displayHeight > device.displayWidth)
                    scenario.onActivity {
                        assertEquals(direction, portrait, it.resources.configuration.orientation == android.content.res.Configuration.ORIENTATION_PORTRAIT)
                    }
                    for (name in listOf("Home","PDF","EPUB","Library","Ad-Free")) {
                        scenario.onActivity { it.mode = name; it.filled = false }
                        settle()
                        var y = 0f
                        scenario.onActivity { a ->
                            y = a.prev
                            val min = 16 * a.resources.displayMetrics.density - 1.5f
                            if (name == "Ad-Free") assertEquals(a.prev, a.next, 1f) else {
                                assertTrue("$name $direction upper gap", a.top - a.prev >= min)
                                assertTrue(a.bottom > a.top)
                                if (name == "Home" || name == "Library")
                                    assertTrue("$name $direction lower gap", a.next - a.bottom >= min)
                            }
                            a.filled = true
                        }
                        settle()
                        scenario.onActivity { assertEquals("$name $direction jump", y, it.prev, 1f) }
                        device.takeScreenshot(File(output, "spacing-$name-$direction.png"))
                    }
                    // Request only Google's demo ads. Network fill is not required for layout assertions.
                    for (name in listOf("Home","PDF","EPUB","Library")) {
                        scenario.onActivity { it.mode = name; it.sample = true }
                        Thread.sleep(if (name == "Home" || name == "Library") 12000 else 1600)
                        assertEquals(direction, portrait, device.displayHeight > device.displayWidth)
                        device.takeScreenshot(File(output, "demo-$name-$direction.png"))
                    }
                }
            }
        } finally { device.setOrientationNatural(); device.unfreezeRotation() }
    }
}
