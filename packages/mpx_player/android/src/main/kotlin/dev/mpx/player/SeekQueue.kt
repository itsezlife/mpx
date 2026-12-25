package dev.mpx.player

/**
 * When a paused player's next seek starts. A finger says where to go faster
 * than the player shows frames, and a seek drops the frame of the one before,
 * so in a quick row of them nothing would show until the finger stops.
 *
 * Therefore one seek is under way at a time, and of the places asked for
 * meanwhile only the last is kept. The next one starts when:
 *
 * 1. the frame of the one under way shows, however slow it was; or
 * 2. it stands without bytes ([MISSING_MS]): it may never end, and the next
 *    place may have its bytes; or
 * 3. it takes longer than any seek does ([LIMIT_MS]), whatever the reason.
 *
 * All on one thread; no timer and no player, so it can be tested.
 */
internal class SeekQueue {
    private var startedMs: Long? = null

    /** The place asked for last, when it still waits for its turn. */
    var nextUs: Long? = null
        private set

    /** Asks for [positionUs]. True when it starts now, false when it waits. */
    fun asks(positionUs: Long): Boolean {
        if (startedMs == null) return true
        nextUs = positionUs
        return false
    }

    /** One is under way since [nowMs]. */
    fun started(nowMs: Long) {
        startedMs = nowMs
        nextUs = null
    }

    /**
     * Whether the one under way is not waited for any longer though its frame
     * does not show. The loader waits for bytes since [waitMs] milliseconds;
     * [hasMedia] when there is some to decode at the place already, so that it
     * is the decoder that takes its time and the loader is at what comes later.
     */
    fun isGivenUp(nowMs: Long, waitMs: Long, hasMedia: Boolean): Boolean {
        val started = startedMs ?: return true
        val isMissing = !hasMedia && waitMs >= MISSING_MS
        return isMissing || nowMs - started >= LIMIT_MS
    }

    /** The one under way is over. The place to go to now, or null for none. */
    fun ended(): Long? {
        val next = nextUs
        stop()
        return next
    }

    /** Nothing is under way, and nothing waits. */
    fun stop() {
        startedMs = null
        nextUs = null
    }

    companion object {
        /** How often a seek under way is looked at. */
        const val CHECK_MS = 100L

        /** Bytes on the device come much sooner than this. */
        const val MISSING_MS = 100L

        /** Longer than the slowest decoder takes to a frame. */
        const val LIMIT_MS = 3000L
    }
}
