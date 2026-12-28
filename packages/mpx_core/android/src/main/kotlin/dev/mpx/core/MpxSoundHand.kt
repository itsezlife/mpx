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

/**
 * The platform's own calls. The hand makes each of them on its thread. Any may
 * throw: the platform has a limit for receivers and listeners, and its service
 * may be gone.
 */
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

    /** The platform threw at [step]; for whoever looks for the cause. */
    data class Failed(val step: String, val error: Throwable) : MpxSoundSignal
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

    /** Where the platform was told to talk through; null while that failed. */
    private var through: Pair<List<String>, String?>? = nowhere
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
            attempt("open") { system.open(this) }
            attempt("devices") { readHeadset() }
        }
    }

    /** Whether [work] went through. What it threw is told, never thrown on. */
    private fun attempt(step: String, work: () -> Unit): Boolean = try {
        work()
        true
    } catch (error: RuntimeException) {
        // A platform that will not have it says so in many ways.
        failed(step, error)
        false
    }

    /** The platform threw at [step] where nobody waits for an answer. */
    fun failed(step: String, error: RuntimeException) = send(MpxSoundSignal.Failed(step, error))

    // Decisions

    /**
     * Sets the sound up, or gives it back for a null [setup]. [done] is
     * called on the queue.
     */
    fun apply(setup: MpxSoundSetup?, near: Boolean, done: (Boolean) -> Unit) = queue.execute {
        var given = !closed
        if (given) {
            val went = attempt("apply") { given = if (setup == null) rest() else hold(setup) }
            given = given && went
        }
        // Watched for a sound that was given, which it is all the same where the
        // sensor will not work.
        if (given || !near) attempt("near") { watchNear(near) }
        done(given)
    }

    /** Whether the platform gave it. */
    private fun hold(setup: MpxSoundSetup): Boolean {
        if (setup.focus == "none") abandon() else if (!request(setup)) return false
        wanted = setup
        MpxSoundOutputs.tell(setup.attributes)
        route(setup.devices to setup.deviceId)
        hearNoisy(true)
        return true
    }

    private fun request(setup: MpxSoundSetup): Boolean {
        // Where it is heard is no part of what is asked.
        val asks = setup.copy(devices = emptyList(), deviceId = null)
        val before = synchronized(lock) {
            if (held == asks) return true
            held = null
            losses
        }
        asked = true
        if (!system.requestFocus(asks)) return false
        synchronized(lock) {
            set = asks
            // Lost again while it was being given.
            if (losses != before) return true
            held = asks
            // The focus is the app's, so a loss from before is over; no end
            // of it is told by the system.
            lasting -= focusEvents
        }
        return true
    }

    private fun rest(): Boolean {
        wanted = null
        abandon()
        route(nowhere)
        hearNoisy(false)
        MpxSoundOutputs.tell(MpxSoundAttributes())
        return true
    }

    private fun abandon() {
        if (!asked) return
        synchronized(lock) {
            held = null
            set = null
            lasting -= focusEvents
        }
        system.abandonFocus()
        asked = false
    }

    // What is remembered of the platform is what it took: a call that threw
    // leaves nothing that the next one would take for done.

    private fun route(to: Pair<List<String>, String?>) {
        if (to == through) return
        through = null
        system.talkThrough(to.first, to.second)
        through = to
    }

    private fun hearNoisy(hears: Boolean) {
        if (hears == this.hears) return
        this.hears = false
        system.hearNoisy(hears)
        this.hears = hears
    }

    private fun watchNear(watches: Boolean) {
        if (watches == this.watches) return
        this.watches = false
        if (!watches) near(false)
        system.watchNear(watches)
        this.watches = watches
    }

    private fun readHeadset() {
        if (closed) return
        val connected = system.hasHeadset()
        if (connected == headset) return
        headset = connected
        send(MpxSoundSignal.Headset(connected))
        // A device that comes late is taken, one that is gone is let go.
        val to = wanted?.let { it.devices to it.deviceId } ?: return
        if (to == nowhere) return
        through = null
        route(to)
    }

    /** Gives the sound back and is silent from now on. Idempotent. */
    fun close() {
        synchronized(lock) {
            if (isClosed) return
            isClosed = true
        }
        queue.execute {
            attempt("close") { rest() }
            attempt("close") { watchNear(false) }
            attempt("close") { system.close() }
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

    /** The phone rings or is in a call, or no longer is. */
    fun phoneCall(on: Boolean) =
        if (on) begin("interruption", lasts = true) else end("interruption")

    fun becameNoisy() = begin("outputGone", lasts = false)

    fun devicesChanged() = queue.execute { attempt("devices") { readHeadset() } }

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
