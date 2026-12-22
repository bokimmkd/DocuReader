package com.blw.documentreader

import android.view.View
import android.view.ViewGroup
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.google.android.gms.ads.AdView
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class BannerNavigationTest {
    private fun banner(parent: View): AdView? {
        if (parent is AdView) return parent
        if (parent is ViewGroup) for (i in 0 until parent.childCount) {
            banner(parent.getChildAt(i))?.let { return it }
        }
        return null
    }

    @Test fun retainedBottomViewAndDelayedInlineRequest() {
        ActivityScenario.launch(BannerTestActivity::class.java).use { scenario ->
            fun waitForView(): AdView {
                repeat(100) {
                    var result: AdView? = null
                    scenario.onActivity { result = banner(it.window.decorView) }
                    result?.let { return it }
                    Thread.sleep(100)
                }
                error("Demo banner was not attached")
            }
            scenario.onActivity {
                it.mode = "Home"
                it.active = false
                it.sample = true
            }
            Thread.sleep(600)
            scenario.onActivity {
                assertNull(banner(it.window.decorView))
                it.active = true
            }
            val original = waitForView()
            repeat(3) {
                scenario.onActivity { it.active = false }
                Thread.sleep(300)
                scenario.onActivity { it.active = true }
                Thread.sleep(400)
                assertSame(original, waitForView())
            }
            scenario.onActivity { it.mode = "Library"; it.active = false }
            Thread.sleep(650)
            scenario.onActivity {
                assertNull(banner(it.window.decorView))
                it.active = true
            }
            assertNotSame(original, waitForView())
        }
    }
}
