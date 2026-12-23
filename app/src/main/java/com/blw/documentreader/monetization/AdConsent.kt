package com.blw.documentreader.monetization

import androidx.lifecycle.compose.currentStateAsState
import com.blw.documentreader.Usage
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import androidx.lifecycle.lifecycleScope
import androidx.activity.ComponentActivity
import com.blw.documentreader.BuildConfig
import androidx.compose.foundation.layout.*
import androidx.compose.material3.HorizontalDivider
import androidx.compose.ui.Alignment
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.material3.Text
import androidx.compose.material3.MaterialTheme
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.Lifecycle
import com.google.android.gms.ads.AdListener
import com.google.android.gms.ads.AdRequest
import com.google.android.gms.ads.AdSize
import com.google.android.gms.ads.AdView
import com.google.android.gms.ads.LoadAdError
import com.google.android.gms.ads.MobileAds
import com.google.android.ump.ConsentRequestParameters
import com.google.android.ump.UserMessagingPlatform

/** Ads aren't initialized or requested before UMP confirms they may be requested. */
class AdConsent(private val activity: ComponentActivity, private val onAllowed: () -> Unit) {
    private val info = UserMessagingPlatform.getConsentInformation(activity)
    var settled by mutableStateOf(false); private set
    var privacyOpen by mutableStateOf(false); private set
    private var adsRequested = false
    private var started = false
    fun start() {
        if (started || activity.isFinishing || activity.isDestroyed) return
        started = true
        info.requestConsentInfoUpdate(activity, ConsentRequestParameters.Builder().build(), {
            UserMessagingPlatform.loadAndShowConsentFormIfRequired(activity) { settled = true; maybeEnable() }
            maybeEnable()
        }, { settled = true; maybeEnable() })
    }
    private fun maybeEnable() {
        if (info.canRequestAds() && !adsRequested) {
            adsRequested = true
            val app = activity.applicationContext
            activity.lifecycleScope.launch(Dispatchers.IO) {
                try {
                    MobileAds.initialize(app) {
                        activity.runOnUiThread {
                            if (!activity.isFinishing && !activity.isDestroyed && info.canRequestAds()) onAllowed()
                        }
                    }
                } catch (_: RuntimeException) {
                    android.util.Log.w("WReaderAds", "SDK initialization unavailable")
                }
            }
        }
    }
    fun showPrivacyOptions() {
        privacyOpen = true
        UserMessagingPlatform.showPrivacyOptionsForm(activity) { privacyOpen = false }
    }
}

@Composable
fun BottomBanner(hasNavigation: Boolean, active: Boolean = true) = ReaderBanner(false, hasNavigation, active)

@Composable
fun InlineBanner(active: Boolean = true, firstPlacement: Boolean = false) = ReaderBanner(true, false, active, firstPlacement)

@Composable
private fun AdDivider(height: androidx.compose.ui.unit.Dp) {
    // There is no clickable modifier on this neutral space.
    Box(Modifier.fillMaxWidth().height(height), contentAlignment = Alignment.Center) {
        HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant)
    }
}

@Composable
private fun ReaderBanner(inline: Boolean, hasNavigation: Boolean, active: Boolean, firstPlacement: Boolean = false) {
    val context = LocalContext.current
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val orientation = LocalConfiguration.current.orientation
    val density = LocalDensity.current
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        val width = maxWidth.value.toInt()
        if (width > 0) key(context, width, orientation, inline, density.density) {
            val size = remember {
                if (inline) AdSize.getInlineAdaptiveBannerAdSize(width, 160)
                else AdSize.getCurrentOrientationAnchoredAdaptiveBannerAdSize(context, width)
            }
            // Inline creative height is variable. Reserve the requested cap plus the label.
            val slotHeight = if (inline) 160.dp else with(density) { size.getHeightInPixels(context).toDp() }
            if (slotHeight > 0.dp) {
                // Keep the anchored view through tab changes, but don't allocate one on a
                // cold Library launch. A prefetched LazyColumn item is not yet visible.
                val resumed by lifecycle.currentStateAsState()
                val visible = active && resumed == Lifecycle.State.RESUMED
                var started by remember { mutableStateOf(false) }
                LaunchedEffect(visible, firstPlacement) {
                    if (visible && !started) {
                        delay(BannerVisibility.delayMillis(inline, firstPlacement))
                        started = true
                    }
                }
                var loaded by remember { mutableStateOf(false) }
                val view = if (started) remember {
                    AdView(context).apply {
                        adUnitId = if (inline) BuildConfig.ADMOB_INLINE_ID else BuildConfig.ADMOB_BANNER_ID
                        setAdSize(size)
                    }
                } else null
                if (view != null) {
                    DisposableEffect(view) {
                        val trace = BannerTrace { event, code -> Usage.banner(context, inline, event, code) }
                        view.adListener = object : AdListener() {
                            override fun onAdLoaded() {
                                if (trace.loaded()) loaded = true
                            }
                            override fun onAdImpression() { trace.impression() }
                            override fun onAdFailedToLoad(error: LoadAdError) {
                                // Both units use Google optimized automatic refresh. Keeping
                                // the view measurable allows the SDK to retry when visible.
                                trace.failed(error.code)
                            }
                        }
                        trace.request()
                        view.loadAd(AdRequest.Builder().build())
                        onDispose {
                            trace.destroy()
                            view.adListener = object : AdListener() {}
                            view.destroy()
                        }
                    }
                    DisposableEffect(view, visible) {
                        if (visible) view.resume() else view.pause()
                        onDispose { if (visible) view.pause() }
                    }
                }
                // Only deliberately hidden placements collapse. Never collapse on no-fill.
                BannerFrame(inline, hasNavigation, loaded, !inline && !active, slotHeight) {
                    if (view != null) AndroidView(factory = { view }, modifier = Modifier.fillMaxWidth())
                }
            }
        }
    }
}

@Composable
internal fun BannerFrame(inline: Boolean, hasNavigation: Boolean, loaded: Boolean, failed: Boolean,
                         slotHeight: androidx.compose.ui.unit.Dp, ad: @Composable () -> Unit) {
    // The entire frame belongs to the ad placement. Ad-free screens never compose it.
    Column(Modifier.fillMaxWidth()) {
        if (!failed) {
            AdDivider(16.dp)
            if (inline) Box(Modifier.fillMaxWidth().height(20.dp), contentAlignment = Alignment.Center) {
                if (loaded) Text("Advertisement", color = MaterialTheme.colorScheme.onSurfaceVariant,
                    fontSize = 10.sp, maxLines = 1)
            }
        }
        Box(Modifier.fillMaxWidth().height(if (failed) 0.dp else slotHeight).clipToBounds(),
            contentAlignment = Alignment.Center) {
            ad()
        }
        if (!failed) {
            // The navigation card supplies its usual 5dp inset. Preserve that inset without ads.
            if (hasNavigation) AdDivider(11.dp)
            else if (inline) AdDivider(16.dp)
        }
    }
}
