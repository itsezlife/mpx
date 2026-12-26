package dev.mpx.player

/**
 * When the playback service starts and when it goes.
 *
 * It is needed while the app is to stay awake, and for [staysForMs] after a pause
 * that leaves the entry there: out of its user's sight an app may not start one
 * again by itself.
 *
 * [start] asks for the service and is false when the system refuses; [started]
 * tells that it came. [leave] ends one that did.
 */
internal class ServiceLife(
    private val start: () -> Boolean,
    private val leave: () -> Unit,
    private val later: (Long, Runnable) -> Unit,
    private val cancel: (Runnable) -> Unit,
) {
    private enum class Phase { DOWN, STARTING, UP }

    var staysForMs = 0L

    private var phase = Phase.DOWN
    private var isAwake = false
    private var isStaying = false
    private val stayed = Runnable {
        isStaying = false
        settle()
    }

    fun tell(isAwake: Boolean, isShown: Boolean) {
        val wasAwake = this.isAwake
        this.isAwake = isAwake
        if (isAwake || !isShown) {
            if (isStaying) cancel(stayed)
            isStaying = false
        } else if (wasAwake && staysForMs > 0) {
            isStaying = true
            later(staysForMs, stayed)
        }
        settle()
    }

    fun started() {
        phase = Phase.UP
        settle()
    }

    fun gone() {
        phase = Phase.DOWN
    }

    private fun settle() {
        val isNeeded = isAwake || isStaying
        if (isNeeded && phase == Phase.DOWN) {
            phase = if (start()) Phase.STARTING else Phase.DOWN
        } else if (!isNeeded && phase == Phase.UP) {
            // Not while it starts: an app that ends a service before it came to
            // the foreground is ended by the system.
            phase = Phase.DOWN
            leave()
        }
    }
}
