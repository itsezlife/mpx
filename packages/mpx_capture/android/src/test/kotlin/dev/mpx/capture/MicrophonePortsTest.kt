package dev.mpx.capture

import android.media.AudioDeviceInfo
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class MicrophonePortsTest {
    private val bottom = MicrophonePort(1, AudioDeviceInfo.TYPE_BUILTIN_MIC, "bottom", "Phone")
    private val back = MicrophonePort(2, AudioDeviceInfo.TYPE_BUILTIN_MIC, "back", "Phone")
    private val wired = MicrophonePort(3, AudioDeviceInfo.TYPE_WIRED_HEADSET, "", "Phone")
    private val sco = MicrophonePort(4, AudioDeviceInfo.TYPE_BLUETOOTH_SCO, "AA:BB", "Buds")
    private val call = MicrophonePort(5, AudioDeviceInfo.TYPE_TELEPHONY, "", "Phone")

    private fun ids(vararg ports: MicrophonePort) = MicrophonePorts(ports.toList()).list()
        .map { it["id"] to it["isDefault"] }

    @Test
    fun thePhoneHasOneMicrophoneAndNoOtherInputIsOne() {
        assertEquals(listOf("15:bottom" to true), ids(call, bottom, back))
        assertEquals(emptyList<Any>(), ids(call))
    }

    // The system records with a cable's microphone, and with a Bluetooth one
    // only when it is told to.
    @Test
    fun aCableIsTheDefaultBluetoothIsNot() {
        assertEquals(
            listOf("15:bottom" to false, "3:Phone" to true, "7:AA:BB" to false),
            ids(bottom, back, wired, sco),
        )
        assertEquals(listOf("15:bottom" to true, "7:AA:BB" to false), ids(bottom, sco))
    }

    @Test
    fun aDeviceIsFoundByItsIdAndAGoneOneIsNot() {
        val ports = MicrophonePorts(listOf(bottom, back, sco))
        assertEquals(sco, ports.wanted("7:AA:BB", headset = false, routedTo = null))
        assertNull(ports.wanted("3:Phone", headset = false, routedTo = null))
        assertNull(ports.wanted(null, headset = false, routedTo = AudioDeviceInfo.TYPE_BLUETOOTH_SCO))
    }

    // The arbiter routes to a headset; its microphone follows, and none is
    // taken that is not routed to.
    @Test
    fun theHeadsetIsTheOneRoutedTo() {
        val ports = MicrophonePorts(listOf(bottom, sco))
        assertEquals(
            sco,
            ports.wanted(null, headset = true, routedTo = AudioDeviceInfo.TYPE_BLUETOOTH_SCO),
        )
        assertNull(ports.wanted(null, headset = true, routedTo = null))
        assertNull(
            ports.wanted(null, headset = true, routedTo = AudioDeviceInfo.TYPE_BUILTIN_SPEAKER),
        )
    }

    // The system tells of the new route and of the removed device apart, in
    // either order.
    @Test
    fun theMicrophoneInUseIsGoneInEitherOrder() {
        val before = MicrophoneRoute().apply { routed(3, nowMs = 0) }
        assertTrue(before.removed(listOf(3), nowMs = 5000))

        val after = MicrophoneRoute().apply { routed(3, nowMs = 0) }
        after.routed(1, nowMs = 5000)
        assertTrue(after.removed(listOf(3), nowMs = 5200))
    }

    @Test
    fun anotherDeviceThatGoesAwayIsNotOurs() {
        val route = MicrophoneRoute().apply { routed(3, nowMs = 0) }
        assertFalse(route.removed(listOf(4), nowMs = 10))
        route.routed(1, nowMs = 1000)
        assertFalse("left long ago", route.removed(listOf(3), nowMs = 5000))
        assertFalse(MicrophoneRoute().removed(listOf(3), nowMs = 0))
    }

    @Test
    fun whatTheUserSaid() {
        fun access(granted: Boolean, refused: Boolean, canAskAgain: Boolean) =
            MicrophoneAccess.of(granted, refused, canAskAgain)
        assertEquals("granted", access(granted = true, refused = true, canAskAgain = false))
        assertEquals("notDetermined", access(granted = false, refused = false, canAskAgain = false))
        assertEquals("notDetermined", access(granted = false, refused = true, canAskAgain = true))
        assertEquals("denied", access(granted = false, refused = true, canAskAgain = false))
    }
}
