package dev.mpx.core

/** What is to be read of the phone at the ear. Every part is off by default. */
internal data class MpxEarSense(
    val near: Boolean = false,
    /** Microseconds between two readings of the motion; null for none. */
    val motionEvery: Int? = null,
    val turnsScreenOff: Boolean = false,
)

/** The platform's own calls. */
internal interface MpxEarSystem {
    fun readDistance(reads: Boolean)

    fun readMotion(every: Int?)

    /** Whether the screen goes dark while something is near. */
    fun darken(darkens: Boolean)
}

/** Brings the sensors from one wish to the next, with a call for each change. */
internal class MpxEar(private val system: MpxEarSystem) {
    private var sensed = MpxEarSense()
    private var isClosed = false

    fun sense(wanted: MpxEarSense) {
        if (isClosed) return
        val before = sensed
        sensed = wanted
        // The screen first: what it follows is still read when it is lit.
        if (!wanted.turnsScreenOff && before.turnsScreenOff) system.darken(false)
        if (wanted.near != before.near) system.readDistance(wanted.near)
        if (wanted.motionEvery != before.motionEvery) system.readMotion(wanted.motionEvery)
        // Last, as the system may refuse it: the sensors are read all the same.
        if (wanted.turnsScreenOff && !before.turnsScreenOff) system.darken(true)
    }

    /** Gives all of it back. Idempotent. */
    fun close() {
        sense(MpxEarSense())
        isClosed = true
    }
}
