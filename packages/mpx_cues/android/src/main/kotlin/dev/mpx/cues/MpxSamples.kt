package dev.mpx.cues

/** One thread's work, in the order asked. */
internal interface MpxCueQueue {
    fun post(work: () -> Unit)

    fun after(milliseconds: Long, work: () -> Unit)
}

/** What a file says of itself: how long it sounds, 0 when it does not say, and its size decoded. */
internal class MpxSampleFacts(val milliseconds: Long, val decodedBytes: Long)

/** How a file is opened, by the names `SampleOutput.pooled` in Dart has. */
internal data class MpxSampleSetup(
    val pooledAs: Int,
    val preparedAs: Int,
    val streams: Int,
    val largestPooled: Long,
)

/** Short sounds, held decoded and all played as one usage. */
internal interface MpxSamplePool {
    /** Told on the queue: the sound's number, or null. */
    fun load(file: ByteArray, loaded: (Int?) -> Unit)

    fun unload(sound: Int)

    /** The stream it plays on, or null when it did not start. */
    fun play(sound: Int, volume: Float): Int?

    fun silence(stream: Int)

    fun stop(stream: Int)

    fun release()
}

/** One player of one file, which it plays from the start each time. */
internal interface MpxSamplePlayer {
    /** Told on the queue: whether it came to its end, or broke. */
    var onOver: ((Boolean) -> Unit)?

    /** Whether it started. */
    fun play(volume: Float): Boolean

    fun silence()

    /** Stands still at the start, ready for the next play. */
    fun rest()

    fun release()
}

/** What the platform makes. Null for a file it cannot read. */
internal interface MpxSampleSystem {
    fun read(file: ByteArray): MpxSampleFacts?

    fun pool(usage: Int, streams: Int): MpxSamplePool

    fun player(file: ByteArray, usage: Int): MpxSamplePlayer?
}

/**
 * The open samples and what sounds of them.
 *
 * Everything is done on one queue, so a call returns at once. A short sample
 * played as its pool's usage is one of the pool's streams; the rest plays on
 * players, a voice each. The pool does not tell when a stream is over: its
 * voice ends when the file's time is up.
 */
internal class MpxSamples(private val system: MpxSampleSystem, private val queue: MpxCueQueue) {
    private class Sample(
        val file: ByteArray,
        val setup: MpxSampleSetup,
        val milliseconds: Long,
        /** Its number in the pool, or null when it is not there. */
        val sound: Int?,
    ) {
        /** Players that wait for the next play, one for each usage. */
        val waiting = HashMap<Int, MpxSamplePlayer>()
        var isClosed = false
    }

    private abstract inner class Voice(val sample: Sample, private val ended: (Boolean) -> Unit) {
        abstract fun silence()

        /** Gives back what it played on. */
        abstract fun over(isCut: Boolean)

        fun answer() = ended(true)
    }

    private inner class Stream(
        val pool: MpxSamplePool,
        val stream: Int,
        sample: Sample,
        ended: (Boolean) -> Unit,
    ) : Voice(sample, ended) {
        override fun silence() = pool.silence(stream)

        override fun over(isCut: Boolean) {
            // At its end the last of it may still be on its way out.
            if (isCut) pool.stop(stream)
            unloadIfDone(sample)
        }
    }

    private inner class Playing(
        val player: MpxSamplePlayer,
        val usage: Int,
        sample: Sample,
        ended: (Boolean) -> Unit,
    ) : Voice(sample, ended) {
        var isBroken = false

        override fun silence() = player.silence()

        override fun over(isCut: Boolean) {
            player.onOver = null
            if (isBroken || sample.isClosed || isDetached || usage in sample.waiting) {
                player.release()
            } else {
                player.rest()
                sample.waiting[usage] = player
            }
        }
    }

    // On the queue.
    private val pools = HashMap<Pair<Int, Int>, MpxSamplePool>()
    private val samples = HashMap<Int, Sample>()

    /** By the voice's number, the oldest first. */
    private val voices = LinkedHashMap<Int, Voice>()
    private var last = 0
    private var isDetached = false

    /** Opens a file and gives its number, null when it cannot be read. */
    fun open(file: ByteArray, setup: MpxSampleSetup, opened: (Int?) -> Unit) = queue.post {
        val facts = if (isDetached) null else system.read(file)
        when {
            facts == null -> opened(null)
            facts.milliseconds > 0 && facts.decodedBytes <= setup.largestPooled ->
                poolOf(setup).load(file) { sound -> opened(add(file, setup, facts, sound)) }
            else -> opened(add(file, setup, facts, sound = null))
        }
    }

    private fun poolOf(setup: MpxSampleSetup) =
        pools.getOrPut(setup.pooledAs to setup.streams) { system.pool(setup.pooledAs, setup.streams) }

    private fun add(file: ByteArray, setup: MpxSampleSetup, facts: MpxSampleFacts, sound: Int?): Int? {
        if (isDetached) return null
        val sample = Sample(file, setup, facts.milliseconds, sound)
        if (sound == null) {
            sample.waiting[setup.preparedAs] = system.player(file, setup.preparedAs) ?: return null
        }
        last += 1
        samples[last] = sample
        return last
    }

    /** Forgets a sample. What sounds of it goes on. */
    fun close(sample: Int) = queue.post { samples.remove(sample)?.let(::close) }

    private fun close(sample: Sample) {
        sample.isClosed = true
        sample.waiting.values.forEach(MpxSamplePlayer::release)
        sample.waiting.clear()
        unloadIfDone(sample)
    }

    private fun unloadIfDone(sample: Sample) {
        if (!sample.isClosed || sample.sound == null) return
        if (voices.values.any { it is Stream && it.sample === sample }) return
        poolOf(sample.setup).unload(sample.sound)
    }

    /**
     * Plays an open sample as [voice]. [ended] is called once: when it is
     * over, or at once with false when it did not start.
     */
    fun play(sample: Int, voice: Int, volume: Float, usage: Int, ended: (Boolean) -> Unit) = queue.post {
        val open = samples[sample]
        val isStarted = when {
            open == null -> false
            open.sound != null && usage == open.setup.pooledAs -> stream(open, open.sound, voice, volume, ended)
            else -> player(open, voice, volume, usage, ended)
        }
        if (!isStarted) ended(false)
    }

    private fun stream(sample: Sample, sound: Int, id: Int, volume: Float, ended: (Boolean) -> Unit): Boolean {
        val pool = poolOf(sample.setup)
        // The pool would take the oldest by itself, and tell nobody.
        val sounding = voices.filterValues { it is Stream && it.pool === pool }
        if (sounding.size >= sample.setup.streams) end(sounding.keys.first(), isCut = true)
        val voice = Stream(pool, pool.play(sound, volume) ?: return false, sample, ended)
        voices[id] = voice
        queue.after(sample.milliseconds) { if (voices[id] === voice) end(id, isCut = false) }
        return true
    }

    private fun player(sample: Sample, id: Int, volume: Float, usage: Int, ended: (Boolean) -> Unit): Boolean {
        val player = sample.waiting.remove(usage) ?: system.player(sample.file, usage) ?: return false
        val voice = Playing(player, usage, sample, ended)
        player.onOver = { isWhole ->
            if (voices[id] === voice) {
                voice.isBroken = !isWhole
                end(id, isCut = false)
            }
        }
        if (!player.play(volume)) {
            player.onOver = null
            player.release()
            return false
        }
        voices[id] = voice
        return true
    }

    /** Ends a voice without a click. */
    fun stop(voice: Int) = queue.post {
        val stopped = voices[voice] ?: return@post
        stopped.silence()
        queue.after(FADE) { if (voices[voice] === stopped) end(voice, isCut = true) }
    }

    /** The engine is gone. */
    fun detach() = queue.post {
        isDetached = true
        for (id in voices.keys.toList()) end(id, isCut = true)
        samples.values.forEach(::close)
        samples.clear()
        pools.values.forEach(MpxSamplePool::release)
        pools.clear()
    }

    private fun end(id: Int, isCut: Boolean) {
        val voice = voices.remove(id) ?: return
        voice.over(isCut)
        voice.answer()
    }

    private companion object {
        /** How long the system takes to turn a voice down, in milliseconds. */
        const val FADE = 20L
    }
}
