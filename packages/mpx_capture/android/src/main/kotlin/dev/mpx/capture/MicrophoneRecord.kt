package dev.mpx.capture

import android.content.Context
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.AudioRouting
import android.media.MediaRecorder
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock

/**
 * The system's microphone. It asks for a device for its own recording only;
 * the route, the focus and the mode of the app's sound are the arbiter's, and
 * are read here at most.
 *
 * [onLost] is called when the device in use is unplugged.
 */
internal class MicrophoneRecord(
    private val context: Context,
    private val source: String,
    private val device: String?,
    private val headset: Boolean,
    private val onLost: () -> Unit,
) : MicrophoneSource {
    private val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val main = Handler(Looper.getMainLooper())
    private val route = MicrophoneRoute()
    private var record: AudioRecord? = null

    private val removals = object : AudioDeviceCallback() {
        override fun onAudioDevicesRemoved(removed: Array<out AudioDeviceInfo>) {
            if (route.removed(removed.map { it.id }, SystemClock.elapsedRealtime())) onLost()
        }
    }
    private val changes = AudioRouting.OnRoutingChangedListener { routing ->
        noteRoute(routing.routedDevice)
    }

    private fun noteRoute(device: AudioDeviceInfo?) {
        if (device != null) route.routed(device.id, SystemClock.elapsedRealtime())
    }

    override fun start() {
        if (!CameraSession.hasMicrophone(context)) {
            throw CaptureException.permission("no access to the microphone")
        }
        val record = try {
            make()
        } catch (error: RuntimeException) {
            throw CaptureException.failed("no microphone opens: ${error.message}")
        }
        this.record = record
        if (record.state != AudioRecord.STATE_INITIALIZED) {
            throw CaptureException.failed("no microphone opens")
        }
        wanted()?.let(record::setPreferredDevice)
        record.addOnRoutingChangedListener(changes, main)
        audio.registerAudioDeviceCallback(removals, main)
        try {
            record.startRecording()
        } catch (error: IllegalStateException) {
            throw CaptureException.failed("the microphone does not start: ${error.message}")
        }
        if (record.recordingState != AudioRecord.RECORDSTATE_RECORDING) {
            throw CaptureException.failed("the microphone is taken")
        }
        noteRoute(record.routedDevice)
    }

    // Checked above.
    @Suppress("MissingPermission")
    private fun make(): AudioRecord {
        val least = AudioRecord.getMinBufferSize(
            Microphone.RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT,
        )
        return AudioRecord.Builder()
            .setAudioSource(number(source))
            .setAudioFormat(
                AudioFormat.Builder()
                    .setSampleRate(Microphone.RATE)
                    .setChannelMask(AudioFormat.CHANNEL_IN_MONO)
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .build(),
            )
            // Half a second: what a held up thread may be late by.
            .setBufferSizeInBytes(maxOf(least, Microphone.RATE))
            .build()
    }

    private fun number(source: String) = when (source) {
        "recognition" -> MediaRecorder.AudioSource.VOICE_RECOGNITION
        "communication" -> MediaRecorder.AudioSource.VOICE_COMMUNICATION
        "camcorder" -> MediaRecorder.AudioSource.CAMCORDER
        "unprocessed" ->
            if (audio.getProperty(AudioManager.PROPERTY_SUPPORT_AUDIO_SOURCE_UNPROCESSED) == "true") {
                MediaRecorder.AudioSource.UNPROCESSED
            } else {
                MediaRecorder.AudioSource.DEFAULT
            }
        else -> MediaRecorder.AudioSource.DEFAULT
    }

    private fun wanted(): AudioDeviceInfo? {
        val inputs = inputs(audio)
        val routedTo =
            if (Build.VERSION.SDK_INT >= 31) audio.communicationDevice?.type else null
        val port = MicrophonePorts(inputs.map(::port)).wanted(device, headset, routedTo)
        return inputs.firstOrNull { it.id == port?.number }
    }

    override fun read(into: ShortArray): Int =
        record?.read(into, 0, into.size, AudioRecord.READ_BLOCKING) ?: 0

    override fun stop() {
        audio.unregisterAudioDeviceCallback(removals)
        val record = record ?: return
        this.record = null
        record.removeOnRoutingChangedListener(changes)
        if (record.recordingState == AudioRecord.RECORDSTATE_RECORDING) record.stop()
        record.release()
    }

    companion object {
        /** The microphones there are. Asks the user nothing. */
        fun devices(context: Context): List<Map<String, Any>> {
            val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
            return MicrophonePorts(inputs(audio).map(::port)).list()
        }

        private fun inputs(audio: AudioManager) =
            audio.getDevices(AudioManager.GET_DEVICES_INPUTS).toList()

        private fun port(device: AudioDeviceInfo) = MicrophonePort(
            number = device.id,
            type = device.type,
            address = if (Build.VERSION.SDK_INT >= 28) device.address else "",
            name = device.productName.toString(),
        )
    }
}
