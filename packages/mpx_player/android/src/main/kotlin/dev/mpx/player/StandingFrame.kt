package dev.mpx.player

/**
 * The frame a player's picture stands still on, from the times of the frames
 * it shows. All on one thread; no timer and no player, so it can be tested.
 */
internal class StandingFrame {
    private var shownUs: Long? = null
    private var stands = false

    /** The frame's time, or null while frames follow one another. */
    val atUs: Long?
        get() = if (stands) shownUs else null

    /**
     * The picture has the frame of [timeUs], in a player that [moves] or not.
     * Returns whether [atUs] is another now.
     */
    fun shown(timeUs: Long, moves: Boolean): Boolean {
        val before = atUs
        shownUs = timeUs
        // Of a picture that moved until now this may not be the last frame:
        // only [settle] tells that.
        if (moves) stands = false
        return atUs != before
    }

    /** No frame came for a while. Returns whether [atUs] is another now. */
    fun settle(moves: Boolean): Boolean {
        if (moves || stands || shownUs == null) return false
        stands = true
        return true
    }
}

/**
 * The media times of the frames on their way through an effect chain, which
 * knows them by times of its own.
 */
internal class FrameTimes(private val capacity: Int = 64) {
    private val times = LinkedHashMap<Long, Long>()

    /** The chain takes in the frame of [mediaUs] as [chainUs]. */
    fun enter(chainUs: Long, mediaUs: Long) {
        // The newest last: after a seek the chain's times come again.
        times.remove(chainUs)
        times[chainUs] = mediaUs
        if (times.size > capacity) times.remove(times.keys.first())
    }

    /** The media time of the frame the chain shows as [chainUs], if known. */
    fun mediaUsOf(chainUs: Long): Long? = times[chainUs]
}
