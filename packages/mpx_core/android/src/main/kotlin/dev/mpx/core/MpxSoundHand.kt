package dev.mpx.core

import java.util.concurrent.Executor

/**
 * How the app's sound is to be set. The names are those of
 * `AndroidSoundSetup` in Dart.
 */
internal data class MpxSoundSetup(
    val focus: String = "none",
    val usage: String = "media",
    val content: String = "speech",
    /** The devices to talk through, the first that is connected. */
    val devices: List<String> = emptyList(),
    val deviceId: String? = null,
) {
    val attributes get() = MpxSoundAttributes(usage, content)
}

/** The platform's own calls. The hand makes each of them on its thread. */
internal interface MpxSoundSystem {
    /** Tells [hand] of what happens from now on. */
    fun open(hand: MpxSoundHand)

    /**
     * Asks for the focus; what was asked before is replaced. False when it is
     * not given.
     */
    fun requestFocus(setup: MpxSoundSetup): Boolean

    fun abandonFocus()

    /**
     * Chooses the device [deviceId] or the first of [devices] that is
     * connected, else leaves it to the system.
     */
    fun talkThrough(devices: List<String>, deviceId: String?)

    /** Whether [MpxSoundHand.becameNoisy] is to be told. */
    fun hearNoisy(hears: Boolean)

    /** Whether [MpxSoundHand.near] is to be told. */
    fun watchNear(watches: Boolean)

    fun hasHeadset(): Boolean

    fun close()
}

internal enum class MpxFocusChange { GAINED, LOST, LOST_BRIEFLY, DUCK }

/** What the hand reports. */
internal sealed interface MpxSoundSignal {
    /** [paused] are the outputs an armed event paused already. */
    data class Began(val event: String, val paused: List<Long>) : MpxSoundSignal

    data class Ended(val event: String) : MpxSoundSignal

    data class Near(val near: Boolean) : MpxSoundSignal

    data class Headset(val connected: Boolean) : MpxSoundSignal
}

/**
 * The arbiter's hand on Android's sound: it sets what it is told and tells
 * what the system did.
 *
 * Threads. Every call of the [system] is made on [queue], which is one
 * thread. Events are taken on whatever thread they come on, never on that
 * one, which may be busy: what is armed pauses there and then, and [send] is
 * called there too.
 */
internal class MpxSoundHand(
    private val system: MpxSoundSystem,
    private val queue: Executor,
    private val send: (MpxSoundSignal) -> Unit,
) {
    // On the queue.
    private var wanted: MpxSoundSetup? = null
    private var through: Pair<List<String>, String?> = nowhere
    private var headset = false
    private var hears = false
    private var watches = false

    /** Whether the focus may be the app's. */
    private var asked = false

    // Under the lock.
    private val lock = Any()
    private val lasting = LinkedHashSet<String>()

    /** What the focus was given for, null while another app has it. */
    private var held: MpxSoundSetup? = null

    /** What a short loss took. */
    private var set: MpxSoundSetup? = null
    private var losses = 0
    private var armed: Map<String, List<Long>> = emptyMap()
    private var isNear = false
    private var isClosed = false

    init {
        queue.execute {
            system.open(this)
            readHeadset()
        }
    }

    // Decisions

    /**
     * Sets the sound up, or gives it back for a null [setup]. [done] is
     * called on the queue.
     */
    fun apply(setup: MpxSoundSetup?, near: Boolean, done: (Boolean) -> Unit) = queue.execute {
        val given = !closed && try {
            if (setup == null) rest() else hold(setup)
            true
        } catch (_: NotGiven) {
            false
        } catch (_: RuntimeException) {
            // A platform that will not have it says so in many ways.
            false
        }
        if (given) watchNear(near)
        done(given)
    }

    private class NotGiven : Exception()

    private fun hold(setup: MpxSoundSetup) {
        if (setup.focus == "none") abandon() else request(setup)
        wanted = setup
        MpxSoundOutputs.tell(setup.attributes)
        route(setup.devices to setup.deviceId)
        hearNoisy(true)
    }

    private fun request(setup: MpxSoundSetup) {
        // Where it is heard is no part of what is asked.
        val asks = setup.copy(devices = emptyList(), deviceId = null)
        val before = synchronized(lock) {
            if (held == asks) return
            held = null
            losses
        }
        asked = true
        if (!system.requestFocus(asks)) throw NotGiven()
        synchronized(lock) {
            set = asks
            // Lost again while it was being given.
            if (losses != before) return
            held = asks
            // The focus is the app's, so a loss from before is over; no end
            // of it is told by the system.
            lasting -= focusEvents
        }
    }

    private fun rest() {
        wanted = null
        abandon()
        route(nowhere)
        hearNoisy(false)
        MpxSoundOutputs.tell(MpxSoundAttributes())
    }

    private fun abandon() {
        if (!asked) return
        asked = false
        synchronized(lock) {
            held = null
            set = null
            lasting -= focusEvents
        }
        system.abandonFocus()
    }

    private fun route(to: Pair<List<String>, String?>) {
        if (to == through) return
        through = to
        system.talkThrough(to.first, to.second)
    }

    private fun hearNoisy(hears: Boolean) {
        if (hears == this.hears) return
        this.hears = hears
        system.hearNoisy(hears)
    }

    private fun watchNear(watches: Boolean) {
        if (watches == this.watches) return
        this.watches = watches
        system.watchNear(watches)
        if (!watches) near(false)
    }

    private fun readHeadset() {
        if (closed) return
        val connected = system.hasHeadset()
        if (connected == headset) return
        headset = connected
        send(MpxSoundSignal.Headset(connected))
        // A device that comes late is taken, one that is gone is let go.
        if (wanted != null && through != nowhere) system.talkThrough(through.first, through.second)
    }

    /** Gives the sound back and is silent from now on. Idempotent. */
    fun close() {
        synchronized(lock) {
            if (isClosed) return
            isClosed = true
        }
        queue.execute {
            try {
                rest()
                watchNear(false)
            } catch (_: RuntimeException) {
                // Nobody is left to hear of it.
            } finally {
                system.close()
            }
        }
    }

    // Events

    /** From now on the outputs named for an event pause as it begins. */
    fun arm(pauses: Map<String, List<Long>>) = synchronized(lock) { armed = pauses }

    fun focusChanged(change: MpxFocusChange) {
        when (change) {
            MpxFocusChange.LOST_BRIEFLY -> {
                lose()
                begin("lostBriefly", lasts = true)
            }
            MpxFocusChange.DUCK -> begin("duckRequest", lasts = true)
            MpxFocusChange.LOST -> {
                lose()
                synchronized(lock) { set = null }
                begin("lostForGood", lasts = false)
                focusEvents.forEach(::end)
            }
            MpxFocusChange.GAINED -> {
                synchronized(lock) { held = set }
                focusEvents.forEach(::end)
            }
        }
    }

    private fun lose() = synchronized(lock) {
        held = null
        losses += 1
    }

    fun becameNoisy() = begin("outputGone", lasts = false)

    fun devicesChanged() = queue.execute { readHeadset() }

    fun near(near: Boolean) {
        synchronized(lock) {
            if (isClosed || near == isNear) return
            isNear = near
        }
        send(MpxSoundSignal.Near(near))
    }

    private val closed get() = synchronized(lock) { isClosed }

    private fun begin(event: String, lasts: Boolean) {
        val outputs = synchronized(lock) {
            if (isClosed || (lasts && !lasting.add(event))) return
            armed[event].orEmpty()
        }
        send(MpxSoundSignal.Began(event, MpxSoundOutputs.pause(outputs)))
    }

    private fun end(event: String) {
        synchronized(lock) { if (isClosed || !lasting.remove(event)) return }
        send(MpxSoundSignal.Ended(event))
    }

    private companion object {
        val nowhere: Pair<List<String>, String?> = emptyList<String>() to null
        val focusEvents = setOf("lostBriefly", "duckRequest")
    }
}

/**
 * What the sensor at the earpiece means. Some are stuck at one value, so
 * nothing is said until it told two.
 */
internal class MpxProximity(private val maximum: Float) {
    private var first: Float? = null
    private var works = false

    /** Whether the phone is at the ear, or null while that is not known. */
    fun read(value: Float): Boolean? {
        if (first == null) first = value
        works = works || value != first
        return if (works) value < NEAR && value != maximum else null
    }

    private companion object {
        /** In centimetres. */
        const val NEAR = 5f
    }
}
