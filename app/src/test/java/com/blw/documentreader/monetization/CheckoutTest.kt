package com.blw.documentreader.monetization

import org.junit.Assert.*
import org.junit.Test

class CheckoutTest {
    private val price = LifetimePrice("USD 2.99", 2990000, "USD", "lifetime", null)
    private val checkout = Checkout()

    private fun initial() {
        val request = checkout.begin(false, false)!!
        assertEquals(Checkout.Action.SHOW, checkout.finish(request, price, true))
        assertEquals(price, checkout.price)
    }

    @Test fun retryOnlyDisplaysPriceThenNewTapRefreshesBeforeOpening() {
        val retry = checkout.begin(true, false)!!
        assertEquals(Checkout.Action.SHOW, checkout.finish(retry, price, true))
        assertFalse(checkout.inPlay)
        val buy = checkout.begin(true, false)!!
        assertEquals(Checkout.Action.OPEN, checkout.finish(buy, price.copy(), true))
        assertTrue(checkout.inPlay)
    }

    @Test fun doubleTapOrRepeatedCallbackNeverOpensSecondSheet() {
        initial()
        val first = checkout.begin(true, false)!!
        assertNull(checkout.begin(true, false))
        assertEquals(Checkout.Action.OPEN, checkout.finish(first, price, true))
        assertEquals(Checkout.Action.IGNORE, checkout.finish(first, price, true))
        assertNull(checkout.begin(true, false))
        checkout.returned()
        assertNotNull(checkout.begin(true, false))
    }

    @Test fun changedPriceOrTermsAlwaysRequireAnotherTap() {
        initial()
        for (fresh in listOf(price.copy(micros = 3990000), price.copy(currency = "EUR"),
            price.copy(option = "other"), price.copy(offer = "new"), price.copy(label = "3.99"))) {
            val tap = checkout.begin(true, false)!!
            assertEquals(Checkout.Action.REVIEW_CHANGE, checkout.finish(tap, fresh, true))
            assertEquals(fresh, checkout.price)
            assertFalse(checkout.inPlay)
        }
    }

    @Test fun lostFocusOrLeavingSettingsInvalidatesAuthorization() {
        initial()
        val tap = checkout.begin(true, false)!!
        checkout.abandon()
        assertEquals(Checkout.Action.SHOW, checkout.finish(tap, price, true))
        val next = checkout.begin(true, false)!!
        assertEquals(Checkout.Action.SHOW, checkout.finish(next, price, false))
        assertFalse(checkout.inPlay)
    }

    @Test fun pendingOwnedOrClosedCannotBeginCheckout() {
        initial()
        assertNull(checkout.begin(true, true))
        assertNull(checkout.begin(false, true))
    }

    @Test fun missingOfferInvalidatesPriorPriceAndRetryCannotOpenPlay() {
        initial()
        val tap = checkout.begin(true, false)!!
        assertEquals(Checkout.Action.SHOW, checkout.finish(tap, null, true))
        assertNull(checkout.price)
        val retry = checkout.begin(true, false)!!
        assertEquals(Checkout.Action.SHOW, checkout.finish(retry, price, true))
        assertFalse(checkout.inPlay)
    }

    @Test fun noAutomaticRetryForCancellationAlreadyOwnedOrPermanentFailure() {
        for (code in listOf(0, 1, 3, 4, 5, 7, 8, -2)) assertFalse(retryablePriceError(code))
        for (code in listOf(-1, 2, 6, 12)) assertTrue(retryablePriceError(code))
    }

    @Test fun eventNamesFitAnalyticsAndNeverUseReservedPurchaseEvent() {
        val names = CheckoutStep.entries.map { "wr_billing_" + it.name.lowercase() }
        assertTrue(names.all { it.matches(Regex("wr_billing_[a-z_]+")) && it.length <= 40 })
        assertEquals(names.size, names.distinct().size)
    }
}
