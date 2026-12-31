package com.blw.documentreader

import android.content.Context
import android.os.Bundle
import com.blw.documentreader.monetization.BannerEvent
import com.blw.documentreader.monetization.CheckoutStep
import com.blw.documentreader.data.DocumentFormats
import com.google.firebase.analytics.FirebaseAnalytics
import com.google.firebase.analytics.FirebaseAnalytics.ConsentStatus
import com.google.firebase.analytics.FirebaseAnalytics.ConsentType

/** Closed event vocabulary. No document names, URLs, sheet names, signatures or user ids. */
object Usage {
    private fun preferences(c: Context) = c.getSharedPreferences("usage_preferences", Context.MODE_PRIVATE)
    fun enabled(c: Context) = preferences(c).getBoolean("opt_in", false)

    fun setEnabled(c: Context, enabled: Boolean): Boolean = runCatching {
        val sdk = FirebaseAnalytics.getInstance(c.applicationContext)
        if (!enabled) sdk.setAnalyticsCollectionEnabled(false)
        sdk.setConsent(mapOf(
            ConsentType.ANALYTICS_STORAGE to if (enabled) ConsentStatus.GRANTED else ConsentStatus.DENIED,
            ConsentType.AD_STORAGE to ConsentStatus.DENIED,
            ConsentType.AD_USER_DATA to ConsentStatus.DENIED,
            ConsentType.AD_PERSONALIZATION to ConsentStatus.DENIED
        ))
        if (enabled) sdk.setAnalyticsCollectionEnabled(true) else sdk.resetAnalyticsData()
        preferences(c).edit().putBoolean("opt_in", enabled).apply()
        true
    }.getOrDefault(false)

    private fun log(c: Context, event: String, params: Bundle? = null) {
        if (!enabled(c)) return
        runCatching { FirebaseAnalytics.getInstance(c.applicationContext).logEvent(event, params) }
    }
    fun opened(c: Context, type: String) {
        if (type in DocumentFormats.byExtension.values)
            log(c, "document_open", Bundle().apply { putString("document_type", type) })
    }
    internal fun banner(c: Context, inline: Boolean, event: BannerEvent, code: Int?) {
        val placement = if (inline) "library" else "bottom"
        if (BuildConfig.DEBUG) android.util.Log.d("WReaderAds", "$placement ${event.name} ${code ?: ""}")
        log(c, "reader_banner", Bundle().apply {
            putString("placement", placement)
            putString("stage", event.name)
            if (code != null) putLong("error_code", code.toLong())
        })
    }
    // Separate events make the stages visible without custom dimensions. Never use
    // the reserved purchase event or log price, tokens, order IDs or debug messages.
    internal fun billing(c: Context, step: CheckoutStep, code: Int? = null, detail: Int? = null) {
        if (!enabled(c)) return
        log(c, "wr_billing_" + step.name.lowercase(), Bundle().apply {
            if (code != null) putLong("play_code", code.toLong())
            if (detail != null) putLong("detail_code", detail.toLong())
        })
    }
    fun exported(c: Context) = log(c, "pdf_export")
    fun signed(c: Context) = log(c, "pdf_signed")
    fun printRequested(c: Context) = log(c, "print_requested")
}
