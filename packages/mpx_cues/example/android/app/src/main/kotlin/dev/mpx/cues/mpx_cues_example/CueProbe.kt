package dev.mpx.cues.mpx_cues_example

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.app.NotificationManager
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.AudioTimestamp
import android.media.MediaRecorder
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import kotlin.concurrent.thread

/**
 * What the integration tests of this example ask the platform: what the
 * phone's microphone hears and when, and which volume a sound follows. In this
 * example alone.
 */
internal class CueProbe(private val activity: Activity, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {
    private val main = Handler(Looper.getMainLooper())
    private val audio = activity.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private var asked: MethodChannel.Result? = null

    @Volatile private var listens = false
    private var listener: Thread? = null

    init {
        MethodChannel(messenger, "dev.mpx.cues_probe").setMethodCallHandler(this)
    }

    private val mayListen: Boolean
        get() = activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "now" -> result.success(System.nanoTime() / 1000)
            "mayListen" -> if (mayListen) {
                result.success(true)
            } else {
                asked = result
                activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 1)
            }
            "listen" -> listen(call.arguments as Int, result)
            "leave" -> {
                listens = false
                result.success(null)
            }
            "playing" -> result.success(playing())
            "ringer" -> result.success(
                listOf(
                    audio.ringerMode,
                    activity.getSystemService(NotificationManager::class.java).currentInterruptionFilter,
                ),
            )
            else -> result.notImplemented()
        }
    }

    fun permissionAnswered() {
        asked?.success(mayListen)
        asked = null
    }

    /** The usage and the stream, which names the volume, of all that plays. */
    private fun playing(): List<Map<String, Int>>? =
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            null
        } else {
            audio.activePlaybackConfigurations.map {
                val attributes = it.audioAttributes
                mapOf("usage" to attributes.usage, "stream" to attributes.volumeControlStream)
            }
        }

    /**
     * Hears the room until "leave", for [milliseconds] at most. The answer has
     * the frames, of 16 bits and one channel, and when the first was heard, on
     * the clock of "now".
     */
    @SuppressLint("MissingPermission")
    private fun listen(milliseconds: Int, result: MethodChannel.Result) {
        listens = true
        listener = thread {
            val rate = 48000
            val format = AudioFormat.ENCODING_PCM_16BIT
            val least = AudioRecord.getMinBufferSize(rate, AudioFormat.CHANNEL_IN_MONO, format)
            val record = AudioRecord(
                MediaRecorder.AudioSource.VOICE_RECOGNITION, rate, AudioFormat.CHANNEL_IN_MONO, format, least * 4,
            )
            val heard = ByteArrayOutputStream()
            val buffer = ByteArray(least)
            val stamp = AudioTimestamp()
            var began: Long? = null
            try {
                record.startRecording()
                while (listens && heard.size() < rate / 1000 * milliseconds * 2) {
                    val read = record.read(buffer, 0, buffer.size)
                    if (read <= 0) break
                    heard.write(buffer, 0, read)
                    if (record.getTimestamp(stamp, AudioTimestamp.TIMEBASE_MONOTONIC) == AudioRecord.SUCCESS) {
                        began = (stamp.nanoTime - stamp.framePosition * 1_000_000_000 / rate) / 1000
                    }
                }
            } finally {
                record.release()
            }
            main.post { result.success(mapOf("rate" to rate, "began" to began, "frames" to heard.toByteArray())) }
        }
    }
}
