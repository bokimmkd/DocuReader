package com.blw.documentreader.monetization

import android.app.Activity
import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.android.billingclient.api.*
import com.android.billingclient.api.BillingClient.BillingResponseCode as Code
import com.blw.documentreader.Usage
import kotlinx.coroutines.*
import kotlin.coroutines.resume

private const val PRODUCT = "remove_ads"
private const val UNAVAILABLE = "Store price unavailable"
private const val LOADING = "Loading store price…"

class RemoveAdsBilling(private val activity: Activity, private val status: (String) -> Unit) : PurchasesUpdatedListener {
    private val prefs = activity.getSharedPreferences("entitlement", Context.MODE_PRIVATE)
    var adFree by mutableStateOf(prefs.getBoolean("play_confirmed_offline", false)); private set
    var localizedPrice by mutableStateOf(UNAVAILABLE); private set
    var purchaseBusy by mutableStateOf(false); private set
    var purchasePending by mutableStateOf(prefs.getBoolean("play_pending", false)); private set
    private val checkout = Checkout()
    private val client = BillingClient.newBuilder(activity)
        .setListener(this)
        .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
        .enableAutoServiceReconnection()
        .build()

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var closed = false
    private var connecting = false
    private var manualRestorePending = false
    private var manualPricePending = false
    private var reportedAutomaticFailure = false
    private var callbackCheck: Job? = null

    private fun track(step: CheckoutStep, code: Int? = null, detail: Int? = null) {
        Usage.billing(activity, step, code, detail)
    }

    private val recovery = PurchaseRecovery(object : AdFreeGateway {
        override suspend fun query(): OwnedQuery {
            val result = withTimeoutOrNull(15_000L) {
                suspendCancellableCoroutine<OwnedQuery> { cont ->
                    client.queryPurchasesAsync(QueryPurchasesParams.newBuilder()
                        .setProductType(BillingClient.ProductType.INAPP).build()) { response, purchases ->
                        if (cont.isActive) cont.resume(OwnedQuery(response.responseCode,
                            purchases.filter { PRODUCT in it.products }.map(::snapshot)))
                    }
                }
            } ?: OwnedQuery(Code.SERVICE_UNAVAILABLE, emptyList())
            if (result.code != Code.OK) track(CheckoutStep.RESTORE_FAILED, result.code)
            return result
        }
        override suspend fun acknowledge(token: String): Int = withTimeoutOrNull(15_000L) {
            suspendCancellableCoroutine<Int> { cont ->
                client.acknowledgePurchase(AcknowledgePurchaseParams.newBuilder()
                    .setPurchaseToken(token).build()) { result ->
                    if (cont.isActive) cont.resume(result.responseCode)
                }
            }
        } ?: Code.SERVICE_UNAVAILABLE
    }, entitlement = { enabled ->
        if (enabled && !adFree) track(CheckoutStep.ACCESS_ENABLED)
        adFree = enabled
        prefs.edit().putBoolean("play_confirmed_offline", enabled).apply()
    }, message = status, pending = { waiting ->
        purchasePending = waiting
        prefs.edit().putBoolean("play_pending", waiting).apply()
    }, ackResult = { track(CheckoutStep.ACK_RESULT, it) })

    private fun snapshot(p: Purchase) = OwnedAdFree(p.purchaseToken, p.isAcknowledged,
        p.purchaseState != Purchase.PurchaseState.PURCHASED)

    fun start() {
        if (closed || connecting || client.isReady) return
        connecting = true
        client.startConnection(object : BillingClientStateListener {
            override fun onBillingSetupFinished(result: BillingResult) {
                scope.launch {
                    connecting = false
                    val restoreRequested = manualRestorePending
                    val retryRequested = manualPricePending
                    manualRestorePending = false
                    manualPricePending = false
                    if (result.responseCode == Code.OK) {
                        // A reconnect can refresh the label, never resume a prior Buy tap.
                        if (!adFree && !purchasePending) loadPrice(manual = false, notify = retryRequested)
                        restore(silent = !restoreRequested, logTap = false)
                    } else {
                        localizedPrice = UNAVAILABLE
                        track(CheckoutStep.CONNECTION_FAILED, result.responseCode)
                        if (restoreRequested || retryRequested) status(storeError(result.responseCode))
                    }
                }
            }
            override fun onBillingServiceDisconnected() {
                scope.launch { connecting = false }
            }
        })
    }

    private data class Offer(val product: ProductDetails, val token: String, val price: LifetimePrice)
    private data class Lookup(val code: Int, val offer: Offer? = null, val detail: Int? = null)

    private suspend fun queryOffer(): Lookup {
        val params = QueryProductDetailsParams.newBuilder().setProductList(
            listOf(QueryProductDetailsParams.Product.newBuilder().setProductId(PRODUCT)
                .setProductType(BillingClient.ProductType.INAPP).build())
        ).build()
        return withTimeoutOrNull(10_000L) {
            suspendCancellableCoroutine<Lookup> { cont ->
                client.queryProductDetailsAsync(params) { result, data ->
                    if (!cont.isActive) return@queryProductDetailsAsync
                    val product = data.productDetailsList.firstOrNull { it.productId == PRODUCT }
                    val detail = data.unfetchedProductList.firstOrNull { it.productId == PRODUCT }?.statusCode
                    val offers = product?.oneTimePurchaseOfferDetailsList.orEmpty()
                        .ifEmpty { listOfNotNull(product?.oneTimePurchaseOfferDetails) }
                    val option = offers.firstOrNull {
                        it.rentalDetails == null && it.preorderDetails == null &&
                            (it.purchaseOptionId == "lifetime" || it.purchaseOptionId.isNullOrBlank()) &&
                            !it.offerToken.isNullOrBlank() && it.formattedPrice.isNotBlank()
                    }
                    val offer = if (result.responseCode == Code.OK && product != null && option != null)
                        Offer(product, option.offerToken!!, LifetimePrice(option.formattedPrice,
                            option.priceAmountMicros, option.priceCurrencyCode, option.purchaseOptionId, option.offerId))
                    else null
                    cont.resume(Lookup(result.responseCode, offer, detail))
                }
            }
        } ?: Lookup(Code.SERVICE_UNAVAILABLE)
    }

    private fun loadPrice(manual: Boolean, notify: Boolean = manual) {
        val request = checkout.begin(manual, closed || adFree || purchasePending) ?: return
        if (request.expected == null) localizedPrice = LOADING else purchaseBusy = true
        scope.launch {
            var result = queryOffer()
            if (retryablePriceError(result.code) && !request.abandoned) {
                if (notify) track(CheckoutStep.PRICE_RETRY, result.code)
                delay(650)
                if (!request.abandoned && !adFree && !purchasePending) result = queryOffer()
            }
            val offer = result.offer
            val action = checkout.finish(request, offer?.price, !activity.isFinishing && !activity.isDestroyed &&
                activity.hasWindowFocus() && !adFree && !purchasePending)
            if (action == Checkout.Action.IGNORE) return@launch
            localizedPrice = offer?.price?.label ?: UNAVAILABLE
            purchaseBusy = checkout.inPlay
            if (offer == null) {
                if ((notify || !reportedAutomaticFailure) && !request.abandoned) {
                    if (!notify) reportedAutomaticFailure = true
                    track(if (result.code == Code.OK) CheckoutStep.OFFER_MISSING else CheckoutStep.PRICE_FAILED,
                        result.code, result.detail)
                    if (notify) status(storeError(result.code))
                }
                return@launch
            }
            if (notify && !request.abandoned) track(CheckoutStep.PRICE_READY)
            when (action) {
                Checkout.Action.OPEN -> openCheckout(offer)
                Checkout.Action.REVIEW_CHANGE -> {
                    track(CheckoutStep.PRICE_CHANGED)
                    status("The offer changed. Review the current price and tap Buy to continue.")
                }
                else -> Unit
            }
        }
    }

    fun buy(displayedPrice: String) {
        if (closed || adFree || purchasePending || purchaseBusy || localizedPrice == LOADING ||
            displayedPrice != localizedPrice || !activity.hasWindowFocus()) return
        val buying = checkout.price != null && displayedPrice != UNAVAILABLE
        track(if (buying) CheckoutStep.BUY_TAP else CheckoutStep.RETRY_TAP)
        if (!client.isReady) {
            manualPricePending = true
            localizedPrice = UNAVAILABLE
            status("Connecting to Google Play. Check the price and tap Buy when ready.")
            start()
            return
        }
        loadPrice(manual = buying, notify = true)
    }

    private fun openCheckout(offer: Offer) {
        val entry = BillingFlowParams.ProductDetailsParams.newBuilder()
            .setProductDetails(offer.product).setOfferToken(offer.token).build()
        val response = client.launchBillingFlow(activity, BillingFlowParams.newBuilder()
            .setProductDetailsParamsList(listOf(entry)).build())
        if (response.responseCode == Code.OK) {
            track(CheckoutStep.CHECKOUT_STARTED)
            // Cover a missing callback even if Play never took foreground.
            checkReturn(60_000L)
        } else {
            finishCheckout()
            track(CheckoutStep.LAUNCH_FAILED, response.responseCode)
            if (response.responseCode == Code.ITEM_ALREADY_OWNED) recoverOwned()
            else status(storeError(response.responseCode))
        }
    }

    private fun storeError(code: Int) = when (code) {
        Code.NETWORK_ERROR, Code.SERVICE_DISCONNECTED, Code.SERVICE_UNAVAILABLE ->
            "Can't reach Google Play. Check your connection and try again."
        Code.BILLING_UNAVAILABLE, Code.FEATURE_NOT_SUPPORTED ->
            "Purchases are unavailable. Check that you're signed in and Google Play is up to date."
        Code.ITEM_UNAVAILABLE, Code.OK -> "Ad-free Lifetime is unavailable on Google Play for this account right now."
        else -> "Google Play couldn't open this offer. Please try again later (code $code)."
    }

    fun leaveOffer() { checkout.abandon() }

    fun onResume() {
        if (checkout.inPlay) checkReturn(2_000L)
        restore(silent = true)
    }

    private fun checkReturn(waitMs: Long) {
        callbackCheck?.cancel()
        callbackCheck = scope.launch {
            delay(waitMs)
            while (checkout.inPlay && !activity.hasWindowFocus()) delay(2_000L)
            if (checkout.inPlay) {
                track(CheckoutStep.CALLBACK_MISSING)
                checkout.returned()
                purchaseBusy = false
                restore(silent = true)
            }
        }
    }

    private fun finishCheckout() {
        callbackCheck?.cancel()
        checkout.returned()
        purchaseBusy = false
    }

    private fun recoverOwned() {
        track(CheckoutStep.ALREADY_OWNED)
        restore(logTap = false)
    }

    fun restore(silent: Boolean = false, logTap: Boolean = true) {
        if (closed) return
        if (!silent && logTap) track(CheckoutStep.RESTORE_TAP)
        if (!client.isReady) {
            manualRestorePending = manualRestorePending || !silent
            start()
            return
        }
        scope.launch {
            recovery.restore(manual = !silent)
            if (!adFree && !purchasePending && localizedPrice == UNAVAILABLE && client.isReady)
                loadPrice(manual = false)
        }
    }

    override fun onPurchasesUpdated(result: BillingResult, purchases: MutableList<Purchase>?) {
        scope.launch {
            checkout.abandon()
            finishCheckout()
            when (result.responseCode) {
                Code.OK -> {
                    val owned = purchases.orEmpty().filter { PRODUCT in it.products }
                    if (owned.isEmpty()) {
                        track(CheckoutStep.EMPTY_RESULT)
                        restore(logTap = false)
                    } else {
                        val pending = owned.none { it.purchaseState == Purchase.PurchaseState.PURCHASED }
                        track(if (pending) CheckoutStep.PENDING else CheckoutStep.PURCHASED)
                        // A resume query can still own the recovery mutex. Keep Buy locked
                        // until the callback has been processed or pending state takes over.
                        purchaseBusy = true
                        try { recovery.observe(owned.map(::snapshot)) }
                        finally { purchaseBusy = false }
                    }
                }
                Code.ITEM_ALREADY_OWNED -> recoverOwned()
                Code.USER_CANCELED -> {
                    track(CheckoutStep.CANCELLED, result.responseCode, result.onPurchasesUpdatedSubResponseCode)
                    status("Purchase canceled.")
                }
                else -> {
                    track(CheckoutStep.PURCHASE_FAILED, result.responseCode, result.onPurchasesUpdatedSubResponseCode)
                    status("Google Play didn't confirm the purchase. If you paid, use Restore Purchase before trying again.")
                }
            }
        }
    }

    fun close() {
        closed = true
        scope.cancel()
        client.endConnection()
    }
}
