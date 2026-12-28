package dev.mpx.capture

import android.media.AudioDeviceInfo

/** An input as the system lists it. */
internal data class MicrophonePort(
    /** The system's number for it, another one each time it is plugged in. */
    val number: Int,
    val type: Int,
    /** Empty where the system has none. */
    val address: String,
    val name: String,
) {
    /** Names the same device after it was away. */
    val id: String get() = "$type:${address.ifEmpty { name }}"
}

/** The microphones among [inputs], and which of them to record with. */
internal class MicrophonePorts(inputs: List<MicrophonePort>) {
    private val microphones = inputs.filter { it.type in TYPES }

    /** The phone's own microphones are one: the system mixes and picks them. */
    fun list(): List<Map<String, Any>> {
        val listed = microphones.distinctBy {
            if (it.type == AudioDeviceInfo.TYPE_BUILTIN_MIC) "" else it.id
        }
        val standard = listed.firstOrNull { it.type in CABLES }
            ?: listed.firstOrNull { it.type == AudioDeviceInfo.TYPE_BUILTIN_MIC }
        return listed.map {
            mapOf("id" to it.id, "name" to it.name, "isDefault" to (it === standard))
        }
    }

    /**
     * The device to ask for, or null for the system's choice. A [headset] is
     * the one the sound arbiter routed the app to, by its type [routedTo].
     */
    fun wanted(id: String?, headset: Boolean, routedTo: Int?): MicrophonePort? = when {
        id != null -> microphones.firstOrNull { it.id == id }
        headset -> microphones.firstOrNull { it.type == routedTo }
        else -> null
    }

    private companion object {
        /** The system records with these as soon as they are plugged in. */
        val CABLES = setOf(
            AudioDeviceInfo.TYPE_WIRED_HEADSET,
            AudioDeviceInfo.TYPE_USB_HEADSET,
            AudioDeviceInfo.TYPE_USB_DEVICE,
        )
        val TYPES = CABLES + setOf(
            AudioDeviceInfo.TYPE_BUILTIN_MIC,
            AudioDeviceInfo.TYPE_BLUETOOTH_SCO,
            AudioDeviceInfo.TYPE_BLE_HEADSET,
        )
    }
}

/**
 * Which device a recording uses. When it goes away the system tells of the new
 * route and of the removed device apart, in either order.
 */
internal class MicrophoneRoute {
    private var current: Int? = null
    private var left: Pair<Int, Long>? = null

    /** The recording now uses the device with this [number]. */
    @Synchronized
    fun routed(number: Int, nowMs: Long) {
        val before = current
        if (before == number) return
        if (before != null) left = before to nowMs
        current = number
    }

    /** Whether the device in use is among the removed [numbers]. */
    @Synchronized
    fun removed(numbers: List<Int>, nowMs: Long): Boolean {
        val left = left?.takeIf { nowMs - it.second < 1000 }?.first
        return current in numbers || left in numbers
    }
}

/** What the user said to the microphone, in the words of the channel. */
internal object MicrophoneAccess {
    /**
     * [refused] since the app started, and whether the system would show the
     * question again. Before the first question of a run it does not say
     * whether it would: then asking tells.
     */
    fun of(granted: Boolean, refused: Boolean, canAskAgain: Boolean) = when {
        granted -> "granted"
        refused && !canAskAgain -> "denied"
        else -> "notDetermined"
    }
}
