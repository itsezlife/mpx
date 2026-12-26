package dev.mpx.core

/**
 * What the app's sound is taken for now, by the names `AndroidSoundSetup` in
 * Dart has: a usage of `media` or `voiceCommunication`, a content of `speech`,
 * `music` or `movie`.
 */
data class MpxSoundAttributes(val usage: String = "media", val content: String = "speech")

/** Everything native that makes the app's sound, by an id Dart can name. */
object MpxSoundOutputs {
    private class Output(val pause: () -> Unit, val attributes: ((MpxSoundAttributes) -> Unit)?)

    private val lock = Any()
    private val outputs = HashMap<Long, Output>()
    private var last = 0L
    private var standing = MpxSoundAttributes()

    /**
     * Makes an output known and gives its id.
     *
     * [pause] silences it at once. It is called on the thread an event comes
     * on, so it neither waits nor needs the main thread. [attributes] is told
     * what the sound is taken for, now and at each change, on this thread or
     * the arbiter's: an output that is heard where a conversation is plays
     * with the usage it names.
     */
    fun add(pause: () -> Unit, attributes: ((MpxSoundAttributes) -> Unit)? = null): Long {
        val (id, now) = synchronized(lock) {
            last += 1
            outputs[last] = Output(pause, attributes)
            last to standing
        }
        attributes?.invoke(now)
        return id
    }

    /** Forgets an output. */
    fun remove(id: Long) {
        synchronized(lock) { outputs.remove(id) }
    }

    /** Pauses those of [ids] that are there and gives them back. */
    internal fun pause(ids: List<Long>): List<Long> {
        if (ids.isEmpty()) return emptyList()
        val there = synchronized(lock) { ids.mapNotNull { id -> outputs[id]?.let { id to it.pause } } }
        for ((_, pause) in there) pause()
        return there.map { it.first }
    }

    internal fun tell(attributes: MpxSoundAttributes) {
        val all = synchronized(lock) {
            if (attributes == standing) return
            standing = attributes
            outputs.values.mapNotNull { it.attributes }
        }
        for (output in all) output(attributes)
    }
}
