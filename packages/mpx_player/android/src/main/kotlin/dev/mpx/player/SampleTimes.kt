package dev.mpx.player

/**
 * The frame that shows at a time, found from a track's samples. The platform's
 * retriever gives the frame nearest to a time, which in the second half of a
 * frame is the next one; asked for a frame's own time it gives that frame.
 */
internal object SampleTimes {
    /**
     * The time of the last sample shown at or before [positionUs], or of the
     * first one there is when none is. [sampleTimeUs] is the current sample's
     * time, [advance] moves to the next or says there is none, in decode
     * order, from the key frame at or before [positionUs]. A sample before
     * zero never shows: it is read to decode those after it.
     *
     * Samples come in decode order: a frame that shows earlier may follow a
     * few that show later, so the search goes on [REORDERED] samples past the
     * time, across a key frame too (the frames before it may lean on it).
     */
    fun shownAt(positionUs: Long, sampleTimeUs: () -> Long, advance: () -> Boolean): Long? {
        var shown: Long? = null
        var first: Long? = null
        var later = 0
        while (later < REORDERED) {
            val time = sampleTimeUs()
            if (time < 0) {
                if (!advance()) break
                continue
            }
            if (time <= positionUs) {
                if (shown == null || time > shown) shown = time
            } else {
                later++
                if (first == null || time < first) first = time
            }
            if (!advance()) break
        }
        return shown ?: first
    }

    // The most frames a codec reorders (H.264 and HEVC hold up to 16).
    private const val REORDERED = 16
}
