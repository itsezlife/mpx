package dev.mpx.player

/**
 * Whether a player that says it plays really moves. It says so as soon as it
 * may, a tenth of a second or more before its output gives sound, and the
 * position it reads meanwhile is no help: it is moved on by the time since the
 * last turn of the playback loop and falls back at the next, over and over.
 *
 * A playhead told to go with the first word would run ahead and then stand
 * until the sound has caught up. So it is told once the position left the start
 * by more than those turns explain, or after [LIMIT_MS], however it reads: a
 * player that never moves is a failure, and Dart's watchdog tells it.
 *
 * All on one thread; no timer and no player, so it can be tested.
 */
internal class PlayheadStart {
    private var fromMs: Long? = null
    private var sinceMs = 0L
    private var hasMoved = false

    /** Whether it says it plays and was not seen to move yet. */
    val isAwaited: Boolean
        get() = fromMs != null && !hasMoved

    /** Where it is: at its start until it moves, then at [positionMs]. */
    fun positionMs(positionMs: Long): Long = if (isAwaited) fromMs ?: positionMs else positionMs

    /** Whether it moves, read at [nowMs] to be at [positionMs]. */
    fun moves(isPlaying: Boolean, positionMs: Long, speed: Float, nowMs: Long): Boolean {
        if (!isPlaying) {
            fromMs = null
            hasMoved = false
            return false
        }
        val from =
            fromMs
                ?: positionMs.also {
                    fromMs = it
                    sinceMs = nowMs
                }
        val isGone = positionMs - from > TURN_MS * maxOf(1f, speed)
        // It went back: a loop's wrap, or a seek of its own.
        if (isGone || positionMs < from - TURN_MS || nowMs - sinceMs >= LIMIT_MS) hasMoved = true
        return hasMoved
    }

    companion object {
        /** How often a start is looked at. */
        const val CHECK_MS = 16L

        /** More than a turn of the playback loop (10 ms) and its lateness. */
        const val TURN_MS = 20L

        /** Longer than any output takes to start. */
        const val LIMIT_MS = 1000L
    }
}
