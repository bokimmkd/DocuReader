package com.blw.documentreader

import android.content.Intent
import android.os.SystemClock
import androidx.activity.compose.setContent
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.mutableStateOf
import androidx.lifecycle.ViewModelProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.UiDevice
import androidx.test.uiautomator.Until
import com.blw.documentreader.ui.SettingsScreen
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File
import java.util.concurrent.atomic.AtomicInteger

/** Real Settings composable, fake offer and callbacks. Never opens Google Play. */
@RunWith(AndroidJUnit4::class)
class LifetimeOfferUiTest {
    @Test fun rowAndCtaShareOneActionAndBlockedStatesRemainReadable() {
        val inst = InstrumentationRegistry.getInstrumentation()
        val context = inst.targetContext
        val device = UiDevice.getInstance(inst)
        val activity = inst.startActivitySync(Intent(context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)) as MainActivity
        val state = mutableStateOf("buy")
        val clicks = AtomicInteger()
        val restores = AtomicInteger()
        val dir = File(context.getExternalFilesDir(null), "lifetime-qa").apply { mkdirs() }
        fun show(label: String) {
            assertTrue("Not found: $label", device.wait(Until.hasObject(By.textContains(label)), 10000))
            device.waitForIdle(1500)
        }
        fun render(s: String, label: String) {
            inst.runOnMainSync { state.value = s }
            show(label)
            device.takeScreenshot(File(dir, "$s.png"))
        }
        fun tap(fraction: Float, expected: Int) {
            val title = device.findObject(By.textContains("Ad-free Lifetime"))
            val rect = requireNotNull(title).visibleBounds
            device.click((device.displayWidth * fraction).toInt(), rect.centerY())
            SystemClock.sleep(350)
            inst.waitForIdleSync()
            assertEquals("Clicks for " + state.value, expected, clicks.get())
        }
        try {
            inst.runOnMainSync {
                val vm = ViewModelProvider(activity)[MainViewModel::class.java]
                activity.setContent {
                    MaterialTheme {
                        val mode = state.value
                        SettingsScreen(vm = vm, removeAds = { clicks.incrementAndGet() },
                            restore = { restores.incrementAndGet() },
                            price = if (mode == "retry") "Store price unavailable" else "USD 2.99",
                            adFree = mode == "active", privacy = {}, privacyOptions = {}, feedback = {},
                            checkUpdates = {}, rateApp = {}, billingAvailable = true,
                            purchaseBusy = mode == "busy", purchasePending = mode == "pending")
                    }
                }
            }
            render("buy", "One payment")
            tap(0.30f, 1)
            tap(0.85f, 2)
            render("busy", "Checking with Google Play")
            tap(0.85f, 2)
            render("pending", "No need to buy again")
            tap(0.30f, 2)
            device.findObject(By.textContains("Restore Purchase")).click()
            SystemClock.sleep(400)
            assertEquals(1, restores.get())
            render("active", "Lifetime active")
            tap(0.85f, 2)
            render("retry", "Tap Retry")
            tap(0.30f, 3)
        } finally {
            inst.runOnMainSync { activity.finish() }
        }
    }
}
