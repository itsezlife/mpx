package dev.mpx.capture

/** Where a microphone's sound comes from: one channel at [Microphone.RATE]. */
internal interface MicrophoneSource {
    /** Throws a [CaptureException] when it does not start; [stop] is called then too. */
    fun start()

    /** Waits for sound and says how much there is; 0 or less when there will be no more. */
    fun read(into: ShortArray): Int

    /** Returns once the device is free. */
    fun stop()
}

/** What an open microphone tells. */
internal sealed interface MicrophoneEvent {
    class Sound(val samples: FloatArray) : MicrophoneEvent
    data object Lost : MicrophoneEvent
}

/**
 * One opening of a microphone, on a thread of its own: a device that does not
 * answer holds up neither the app nor the next opening. [make] is called on
 * that thread, and so are [tell] and the answers to [open] and [close].
 */
internal class Microphone(
    private val make: () -> MicrophoneSource,
    private val tell: (MicrophoneEvent) -> Unit,
) {
    private enum class State { Idle, Open, Over }

    private val lock = Any()

    // Under the lock.
    private var state = State.Idle
    private var isClosing = false
    private val closers = mutableListOf<() -> Unit>()

    @Volatile private var isLost = false

    /** Answers once, when the first sound is there or cannot come. */
    fun open(done: (CaptureException?) -> Unit) {
        val opens = synchronized(lock) {
            (state == State.Idle && !isClosing).also { if (it) state = State.Open }
        }
        if (!opens) return done(CaptureException.failed("the microphone is closed"))
        Thread({ run(done) }, "mpx microphone").start()
    }

    /** Answers when the device is free, after the last sound was told. */
    fun close(done: () -> Unit) {
        val waits = synchronized(lock) {
            isClosing = true
            (state == State.Open).also { if (it) closers += done }
        }
        if (!waits) done()
    }

    /** The device went away, though the system may go on with another one. */
    fun lose() {
        isLost = true
    }

    private val closing get() = synchronized(lock) { isClosing }

    private fun run(done: (CaptureException?) -> Unit) {
        var isOpen = false
        var failure = CaptureException.failed("the microphone went away as it opened")
        val source = make()
        try {
            source.start()
            val block = ShortArray(BLOCK)
            while (!closing) {
                val count = source.read(block)
                if (count <= 0) isLost = true
                if (isLost || (!isOpen && closing)) break
                if (!isOpen) {
                    isOpen = true
                    done(null)
                }
                tell(MicrophoneEvent.Sound(FloatArray(count) { block[it] / 32768f }))
            }
        } catch (error: CaptureException) {
            failure = error
            isLost = true
        }
        source.stop()
        if (!isOpen) done(failure) else if (isLost) tell(MicrophoneEvent.Lost)
        val waiting = synchronized(lock) {
            state = State.Over
            closers.toList()
        }
        waiting.forEach { it() }
    }

    companion object {
        const val RATE = 48_000

        /** 20 ms, as the encoder takes them. */
        const val BLOCK = 960
    }
}

/** No microphone: silence in the time of one, for a test in which the user is not to be asked. */
internal class SilentMicrophone : MicrophoneSource {
    private var next = 0L

    override fun start() {
        next = System.nanoTime()
    }

    override fun read(into: ShortArray): Int {
        next += into.size * 1_000_000_000L / Microphone.RATE
        val wait = next - System.nanoTime()
        // By the clock, not by the sleeps: late is not less.
        if (wait > 0) Thread.sleep(wait / 1_000_000, (wait % 1_000_000).toInt())
        into.fill(0)
        return into.size
    }

    override fun stop() {}
}
