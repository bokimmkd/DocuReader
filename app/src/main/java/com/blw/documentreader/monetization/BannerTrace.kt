package com.blw.documentreader.monetization

internal object BannerVisibility {
    fun delayMillis(inline: Boolean, firstPlacement: Boolean) = when {
        !inline -> 250L
        firstPlacement -> 0L
        else -> 100L
    }

    // The request gate is independent of AdMob's impression criteria. Short landscape
    // viewports still qualify when the row covers at least half the viewport.
    fun enough(top: Int, height: Int, start: Int, end: Int): Boolean {
        if (height <= 0 || end <= start) return false
        val visible = minOf(top + height, end) - maxOf(top, start)
        return visible * 2 >= minOf(height, end - start)
    }
}

internal enum class BannerEvent { requested, loaded, impression, failed, discarded_pending, discarded_unseen, destroyed }

/** "requested" counts app loadAd calls. The SDK controls subsequent automatic refreshes. */
internal class BannerTrace(private val emit: (BannerEvent, Int?) -> Unit) {
    private var closed = false
    private var unseen = false
    private var pending = false
    fun request() {
        if (closed || pending) return
        pending = true
        emit(BannerEvent.requested, null)
    }
    fun loaded(): Boolean {
        if (closed) return false
        if (unseen) emit(BannerEvent.discarded_unseen, null)
        pending = false
        unseen = true
        emit(BannerEvent.loaded, null)
        return true
    }
    fun failed(code: Int) {
        pending = false
        if (!closed) emit(BannerEvent.failed, code)
    }
    fun impression() {
        if (!closed && unseen) {
            unseen = false
            emit(BannerEvent.impression, null)
        }
    }
    fun destroy() {
        if (closed) return
        closed = true
        if (pending) emit(BannerEvent.discarded_pending, null)
        if (unseen) emit(BannerEvent.discarded_unseen, null)
        emit(BannerEvent.destroyed, null)
    }
}
