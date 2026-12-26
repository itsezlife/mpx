package dev.mpx.cues

import android.content.Context
import android.media.AudioAttributes
import android.media.MediaDataSource
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaPlayer
import android.media.SoundPool
import java.io.File
import java.io.IOException

/**
 * The system's pool and players. It is made for a thread with a looper and
 * used on it alone: what they tell comes there. None asks for audio focus.
 */
internal class MpxSystemSamples(private val context: Context) : MpxSampleSystem {
    override fun read(file: ByteArray): MpxSampleFacts? {
        val extractor = MediaExtractor()
        return try {
            extractor.setDataSource(Bytes(file))
            (0 until extractor.trackCount).map(extractor::getTrackFormat)
                .firstOrNull { it.getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true }
                ?.let(::factsOf)
        } catch (_: IOException) {
            null
        } catch (_: RuntimeException) {
            // What a broken file makes of an extractor is not documented.
            null
        } finally {
            extractor.release()
        }
    }

    private fun factsOf(track: MediaFormat): MpxSampleFacts {
        val length = if (track.containsKey(MediaFormat.KEY_DURATION)) track.getLong(MediaFormat.KEY_DURATION) else 0
        val rate = track.getInteger(MediaFormat.KEY_SAMPLE_RATE).toLong()
        val channels = track.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
        return MpxSampleFacts(
            // Up, so that a voice is not over before its sound.
            milliseconds = (length + 999) / 1000,
            decodedBytes = length * rate / 1_000_000 * channels * 2,
        )
    }

    override fun pool(usage: Int, streams: Int): MpxSamplePool = Pool(context.cacheDir, usage, streams)

    override fun player(file: ByteArray, usage: Int): MpxSamplePlayer? {
        val player = MediaPlayer()
        return try {
            player.setAudioAttributes(attributes(usage))
            player.setDataSource(Bytes(file))
            player.prepare()
            Player(player)
        } catch (_: IOException) {
            player.release()
            null
        } catch (_: IllegalStateException) {
            player.release()
            null
        }
    }

    private companion object {
        fun attributes(usage: Int): AudioAttributes {
            val attributes = AudioAttributes.Builder().setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            try {
                attributes.setUsage(usage)
            } catch (_: IllegalArgumentException) {
                // A number this system does not know leaves it unnamed.
            }
            return attributes.build()
        }
    }

    private class Bytes(private val file: ByteArray) : MediaDataSource() {
        override fun getSize() = file.size.toLong()

        override fun readAt(position: Long, buffer: ByteArray, offset: Int, size: Int): Int {
            if (position >= file.size) return -1
            val read = minOf(size, file.size - position.toInt())
            file.copyInto(buffer, offset, position.toInt(), position.toInt() + read)
            return read
        }

        override fun close() = Unit
    }

    private class Pool(private val folder: File, usage: Int, streams: Int) : MpxSamplePool {
        private val pool = SoundPool.Builder().setMaxStreams(streams).setAudioAttributes(attributes(usage)).build()
        private val loading = HashMap<Int, (Int?) -> Unit>()

        init {
            pool.setOnLoadCompleteListener { _, sound, status ->
                loading.remove(sound)?.invoke(if (status == 0) sound else null)
            }
        }

        override fun load(file: ByteArray, loaded: (Int?) -> Unit) {
            // The pool reads files alone. It has this one open once told of it,
            // so the name can go at once.
            val sound = try {
                val copy = File.createTempFile("mpx_cues", null, folder)
                try {
                    copy.writeBytes(file)
                    pool.load(copy.path, 1)
                } finally {
                    copy.delete()
                }
            } catch (_: IOException) {
                0
            }
            if (sound == 0) loaded(null) else loading[sound] = loaded
        }

        override fun unload(sound: Int) {
            pool.unload(sound)
        }

        override fun play(sound: Int, volume: Float): Int? =
            pool.play(sound, volume, volume, 1, 0, 1f).takeIf { it != 0 }

        override fun silence(stream: Int) = pool.setVolume(stream, 0f, 0f)

        override fun stop(stream: Int) = pool.stop(stream)

        override fun release() = pool.release()
    }

    private class Player(private val player: MediaPlayer) : MpxSamplePlayer {
        override var onOver: ((Boolean) -> Unit)? = null

        init {
            player.setOnCompletionListener { onOver?.invoke(true) }
            player.setOnErrorListener { _, _, _ ->
                onOver?.invoke(false)
                true
            }
        }

        override fun play(volume: Float): Boolean = try {
            player.setVolume(volume, volume)
            player.start()
            true
        } catch (_: IllegalStateException) {
            // It broke while it waited.
            false
        }

        override fun silence() = player.setVolume(0f, 0f)

        override fun rest() {
            try {
                player.pause()
                player.seekTo(0)
            } catch (_: IllegalStateException) {
                // The next play finds out.
            }
        }

        override fun release() = player.release()
    }
}
