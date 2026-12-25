package dev.mpx.capture

import android.view.OrientationEventListener
import android.view.Surface
import org.junit.Assert.assertEquals
import org.junit.Test

// A photo takes the orientation the device is held in: the accelerometer's
// reading snapped to a quarter, with a few degrees past each edge before the
// next quarter counts, and kept while the device lies flat.
class DeviceRotationTest {
    @Test
    fun snapsReadingsToQuarters() {
        // reading, last quarter (-1 none) -> quarter
        val table = listOf(
            Triple(0, -1, 0),
            Triple(44, -1, 0),
            Triple(46, -1, 90),
            Triple(200, -1, 180),
            Triple(300, -1, 270),
            Triple(350, -1, 0),
            // Within 50 degrees of the last quarter: kept.
            Triple(50, 0, 0),
            Triple(310, 0, 0),
            Triple(130, 90, 90),
            Triple(40, 90, 90),
            // Past it: the nearest quarter.
            Triple(51, 0, 90),
            Triple(309, 0, 270),
            Triple(141, 90, 180),
            Triple(185, 0, 180),
            Triple(5, 270, 0),
            // Flat: no reading, the last quarter stays.
            Triple(OrientationEventListener.ORIENTATION_UNKNOWN, 90, 90),
            Triple(OrientationEventListener.ORIENTATION_UNKNOWN, -1, -1),
        )
        for ((reading, last, quarter) in table) {
            assertEquals("$reading after $last", quarter, DeviceRotation.snap(reading, last))
        }
    }

    @Test
    fun turnsTheOtherWayFromTheDevice() {
        val table = mapOf(
            0 to Surface.ROTATION_0,
            90 to Surface.ROTATION_270,
            180 to Surface.ROTATION_180,
            270 to Surface.ROTATION_90,
        )
        for ((degrees, rotation) in table) {
            assertEquals("$degrees", rotation, DeviceRotation.surfaceRotation(degrees))
            assertEquals("$degrees", degrees / 90, DeviceRotation.quarterTurns(rotation))
        }
    }
}
