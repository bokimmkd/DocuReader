package com.blw.documentreader

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.unit.dp
import com.blw.documentreader.monetization.*
import com.blw.documentreader.ui.*
import com.google.android.gms.ads.AdSize

/** QA-only geometry probes and Google demo inventory. Never use a publisher ad unit. */
class BannerTestActivity : ComponentActivity() {
    var mode by mutableStateOf("PDF")
    var filled by mutableStateOf(false)
    var sample by mutableStateOf(false)
    var top = 0f
    var bottom = 0f
    var prev = 0f
    var next = 0f
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        requestedOrientation = if (intent.getBooleanExtra("horizontal",false))
            android.content.pm.ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE
        else android.content.pm.ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
        check(BuildConfig.ADMOB_BANNER_ID.startsWith("ca-app-pub-3940256099942544/"))
        check(BuildConfig.ADMOB_INLINE_ID.startsWith("ca-app-pub-3940256099942544/"))
        setContent {
            MaterialTheme {
                Surface(Modifier.fillMaxSize()) {
                    BoxWithConstraints(Modifier.fillMaxSize().systemBarsPadding()) {
                        val height = AdSize.getCurrentOrientationAnchoredAdaptiveBannerAdSize(
                            this@BannerTestActivity, maxWidth.value.toInt()).height.dp
                        val inline = mode == "Library"
                        val nav = mode == "Home"
                        Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally) {
                            Spacer(Modifier.weight(1f))
                            Box(Modifier.onGloballyPositioned { prev = it.boundsInWindow().bottom }) {
                                when (mode) {
                                    "PDF" -> FloatingPageNavigation(1, 3, {}, {}, Modifier.padding(bottom = 10.dp))
                                    "EPUB" -> BookPageControls(true, true, {}, {}, {})
                                    else -> Text("Document actions", Modifier.height(28.dp))
                                }
                            }
                            if (sample) {
                                if (inline) InlineBanner() else BottomBanner(nav)
                            } else if (mode != "Ad-Free") {
                                BannerFrame(inline, nav, filled, false, if (inline) 160.dp else height) {
                                    Box(Modifier.fillMaxSize().onGloballyPositioned {
                                        top = it.boundsInWindow().top
                                        bottom = it.boundsInWindow().bottom
                                    }.background(MaterialTheme.colorScheme.surfaceVariant), contentAlignment = Alignment.Center) {
                                        Text(if (filled) "Test banner" else "Loading")
                                    }
                                }
                            }
                            if (nav) Spacer(Modifier.height(5.dp))
                            if (nav || inline || mode == "Ad-Free") Text("Navigation",
                                Modifier.height(28.dp).onGloballyPositioned { next = it.boundsInWindow().top })
                        }
                    }
                }
            }
        }
    }
}
