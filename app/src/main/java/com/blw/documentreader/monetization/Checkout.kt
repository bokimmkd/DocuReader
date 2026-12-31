package com.blw.documentreader.monetization

/** Only display terms survive the query. Play's ProductDetails and token are single-use here. */
internal data class LifetimePrice(val label: String, val micros: Long, val currency: String,
                                  val option: String?, val offer: String?)

internal enum class CheckoutStep {
    BUY_TAP, RETRY_TAP, CONNECTION_FAILED, PRICE_READY, PRICE_FAILED, PRICE_CHANGED,
    PRICE_RETRY, OFFER_MISSING, CHECKOUT_STARTED, LAUNCH_FAILED, CANCELLED,
    PURCHASE_FAILED, ALREADY_OWNED, PENDING, PURCHASED, EMPTY_RESULT, ACK_RESULT,
    RESTORE_TAP, RESTORE_FAILED, ACCESS_ENABLED, CALLBACK_MISSING
}

/** Main-thread state machine. A price lookup never creates permission for a later purchase. */
internal class Checkout {
    enum class Action { SHOW, REVIEW_CHANGE, OPEN, IGNORE }
    class Request(val expected: LifetimePrice?, val manual: Boolean) {
        var abandoned = false
    }
    var price: LifetimePrice? = null
        private set
    private var request: Request? = null
    var inPlay = false
        private set

    fun begin(manual: Boolean, blocked: Boolean): Request? {
        if (request != null || inPlay || blocked) return null
        return Request(if (manual) price else null, manual).also { request = it }
    }

    fun abandon() { request?.abandoned = true }

    fun finish(current: Request, fresh: LifetimePrice?, canOpen: Boolean): Action {
        if (request !== current) return Action.IGNORE
        request = null
        price = fresh
        if (current.abandoned || !canOpen || current.expected == null || fresh == null)
            return Action.SHOW
        if (current.expected != fresh) return Action.REVIEW_CHANGE
        inPlay = true
        return Action.OPEN
    }

    fun returned() { inPlay = false }
}

/** A single, bounded retry for transient Play problems, never for payment itself. */
internal fun retryablePriceError(code: Int) = code == -1 || code == 2 || code == 6 || code == 12
