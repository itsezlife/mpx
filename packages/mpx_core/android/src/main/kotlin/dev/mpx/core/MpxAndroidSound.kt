package dev.mpx.core

import android.Manifest
import android.annotation.TargetApi
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.media.AudioAttributes
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Build
import android.os.Handler

/**
 * Android's sound as [MpxSoundHand] drives it: the one focus request, the
 * device a conversation is heard in, the headsets and the sensor at the
 * earpiece. What the system tells comes on [events]' thread.
 */
internal class MpxAndroidSound(
    private val context: Context,
    private val events: Handler,
    private val onClosed: () -> Unit,
) : MpxSoundSystem {
    private val manager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val sensors = context.getSystemService(Context.SENSOR_SERVICE) as? SensorManager
    private var request: AudioFocusRequest? = null
    private var headsetLink = false
    private lateinit var hand: MpxSoundHand

    override fun open(hand: MpxSoundHand) {
        this.hand = hand
        manager.registerAudioDeviceCallback(devices, events)
        calls.open()
    }

    private val calls = MpxPhoneCalls(
        context,
        events,
        onFailed = { hand.failed("calls", it) },
        onChanged = { hand.phoneCall(it) },
    )

    private val focusListener = AudioManager.OnAudioFocusChangeListener { change ->
        when (change) {
            AudioManager.AUDIOFOCUS_GAIN -> hand.focusChanged(MpxFocusChange.GAINED)
            AudioManager.AUDIOFOCUS_LOSS -> hand.focusChanged(MpxFocusChange.LOST)
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> hand.focusChanged(MpxFocusChange.LOST_BRIEFLY)
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> hand.focusChanged(MpxFocusChange.DUCK)
        }
    }

    override fun requestFocus(setup: MpxSoundSetup): Boolean {
        val gain = when (setup.focus) {
            "gain" -> AudioManager.AUDIOFOCUS_GAIN
            "gainTransient" -> AudioManager.AUDIOFOCUS_GAIN_TRANSIENT
            "gainTransientExclusive" -> AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_EXCLUSIVE
            "gainTransientMayDuck" -> AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK
            else -> return true
        }
        val answer = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val asked = AudioFocusRequest.Builder(gain)
                .setAudioAttributes(attributes(setup))
                // Asked to be quieter, the app decides what to do; left alone
                // the system would turn it down and say nothing.
                .setWillPauseWhenDucked(true)
                .setOnAudioFocusChangeListener(focusListener, events)
                .build()
            manager.requestAudioFocus(asked).also { request = asked }
        } else {
            requestBefore26(setup, gain)
        }
        return answer == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
    }

    // Told on the main thread there: the old call takes no other.
    @Suppress("DEPRECATION")
    private fun requestBefore26(setup: MpxSoundSetup, gain: Int): Int = manager.requestAudioFocus(
        focusListener,
        if (setup.usage == TALKS) AudioManager.STREAM_VOICE_CALL else AudioManager.STREAM_MUSIC,
        gain,
    )

    private fun attributes(setup: MpxSoundSetup) = AudioAttributes.Builder()
        .setUsage(
            if (setup.usage == TALKS) {
                AudioAttributes.USAGE_VOICE_COMMUNICATION
            } else {
                AudioAttributes.USAGE_MEDIA
            },
        )
        .setContentType(
            when (setup.content) {
                "music" -> AudioAttributes.CONTENT_TYPE_MUSIC
                "movie" -> AudioAttributes.CONTENT_TYPE_MOVIE
                else -> AudioAttributes.CONTENT_TYPE_SPEECH
            },
        )
        .build()

    @Suppress("DEPRECATION")
    override fun abandonFocus() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            request?.let(manager::abandonAudioFocusRequest)
            request = null
        } else {
            manager.abandonAudioFocus(focusListener)
        }
    }

    // Where it is heard.

    override fun talkThrough(devices: List<String>, deviceId: String?) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val there = manager.availableCommunicationDevices
            val chosen = there.firstOrNull { it.id.toString() == deviceId }
                ?: devices.firstNotNullOfOrNull { kind -> there.firstOrNull { isA(kind, it) } }
            // One that cannot be had leaves the system's.
            if (chosen == null) manager.clearCommunicationDevice() else manager.setCommunicationDevice(chosen)
        } else {
            linkHeadset("headset" in devices)
        }
    }

    @TargetApi(Build.VERSION_CODES.S)
    private fun isA(kind: String, device: AudioDeviceInfo): Boolean = when (kind) {
        "earpiece" -> device.type == AudioDeviceInfo.TYPE_BUILTIN_EARPIECE
        "speaker" -> device.type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER
        else -> device.type in TALKING_HEADSETS
    }

    @Suppress("DEPRECATION")
    private fun linkHeadset(links: Boolean) {
        val may = context.checkSelfPermission(Manifest.permission.MODIFY_AUDIO_SETTINGS) ==
            PackageManager.PERMISSION_GRANTED
        val wants = links && may && manager.isBluetoothScoAvailableOffCall &&
            outputs().any { it.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO }
        if (wants == headsetLink) return
        headsetLink = wants
        if (wants) manager.startBluetoothSco() else manager.stopBluetoothSco()
    }

    private fun outputs(): Array<AudioDeviceInfo> = manager.getDevices(AudioManager.GET_DEVICES_OUTPUTS)

    override fun hasHeadset(): Boolean = outputs().any { it.type in HEADSETS }

    private val devices = object : AudioDeviceCallback() {
        override fun onAudioDevicesAdded(added: Array<out AudioDeviceInfo>) = hand.devicesChanged()

        override fun onAudioDevicesRemoved(removed: Array<out AudioDeviceInfo>) = hand.devicesChanged()
    }

    // The headset pulled.

    private val noisy = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action == AudioManager.ACTION_AUDIO_BECOMING_NOISY) hand.becameNoisy()
        }
    }

    override fun hearNoisy(hears: Boolean) {
        if (hears) {
            // Only the system can send it, so it needs no export flag.
            context.registerReceiver(noisy, IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY), null, events)
        } else {
            context.unregisterReceiver(noisy)
        }
    }

    // The phone at the ear.

    private var ear: SensorEventListener? = null

    override fun watchNear(watches: Boolean) {
        val sensors = sensors ?: return
        ear?.let(sensors::unregisterListener)
        ear = null
        if (!watches) return
        val sensor = sensors.getDefaultSensor(Sensor.TYPE_PROXIMITY) ?: return
        val proximity = MpxProximity(sensor.maximumRange)
        ear = object : SensorEventListener {
            override fun onSensorChanged(event: SensorEvent) {
                proximity.read(event.values[0])?.let { hand.near(it) }
            }

            override fun onAccuracyChanged(sensor: Sensor, accuracy: Int) = Unit
        }.also { sensors.registerListener(it, sensor, SensorManager.SENSOR_DELAY_NORMAL, events) }
    }

    override fun close() {
        try {
            calls.close()
            manager.unregisterAudioDeviceCallback(devices)
        } finally {
            onClosed()
        }
    }

    private companion object {
        const val TALKS = "voiceCommunication"

        // Numbers are those of types newer than the oldest Android there is.
        const val HEARING_AID = 23
        const val BLE_HEADSET = 26
        const val BLE_SPEAKER = 27

        val TALKING_HEADSETS = setOf(
            AudioDeviceInfo.TYPE_BLUETOOTH_SCO,
            BLE_HEADSET,
            AudioDeviceInfo.TYPE_WIRED_HEADSET,
            AudioDeviceInfo.TYPE_USB_HEADSET,
            HEARING_AID,
        )
        val HEADSETS = TALKING_HEADSETS + setOf(
            AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
            AudioDeviceInfo.TYPE_BLUETOOTH_A2DP,
            BLE_SPEAKER,
        )
    }
}
