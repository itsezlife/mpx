package dev.mpx.capture

import android.view.Surface
import org.junit.Assert.assertEquals
import org.junit.Test

// The preview's turn is worked out from the display's rotation the moment
// the interface turns, without waiting for the camera's transformation
// info: the two must agree on every rotation, camera and matrix.
class PreviewTurnsTest {
    private data class Row(
        val sensor: Int,
        val front: Boolean,
        val rotation: Int,
        val matrixTurns: Int,
        // The transformation info's rotation the camera library reports for
        // this target rotation.
        val infoDegrees: Int,
    )

    @Test
    fun matchesTheCameraTransformationInfo() {
        val table = listOf(
            // A phone's back camera (sensor 90).
            Row(90, false, Surface.ROTATION_0, 0, 90),
            Row(90, false, Surface.ROTATION_90, 0, 0),
            Row(90, false, Surface.ROTATION_180, 0, 270),
            Row(90, false, Surface.ROTATION_270, 0, 180),
            // A phone's front camera (sensor 270).
            Row(270, true, Surface.ROTATION_0, 0, 270),
            Row(270, true, Surface.ROTATION_90, 0, 0),
            Row(270, true, Surface.ROTATION_180, 0, 90),
            Row(270, true, Surface.ROTATION_270, 0, 180),
            // A tablet's back camera (sensor 0).
            Row(0, false, Surface.ROTATION_90, 0, 270),
            // A camera whose buffers carry its sensor's turn (the matrix
            // turns them a quarter).
            Row(90, false, Surface.ROTATION_0, 1, 90),
            Row(90, false, Surface.ROTATION_90, 1, 0),
            Row(270, true, Surface.ROTATION_270, 3, 180),
        )
        for (row in table) {
            val fromInfo = ((row.infoDegrees - row.matrixTurns * 90 + 360) % 360) / 90
            assertEquals(
                "$row",
                fromInfo,
                PreviewTurns.of(row.sensor, row.rotation, row.front, row.matrixTurns),
            )
        }
    }

    @Test
    fun relativeRotationIsTheCameraLibrarys() {
        for (row in listOf(
            Row(90, false, Surface.ROTATION_90, 0, 0),
            Row(270, true, Surface.ROTATION_90, 0, 0),
            Row(270, true, Surface.ROTATION_180, 0, 90),
            Row(90, false, Surface.ROTATION_270, 0, 180),
        )) {
            assertEquals("$row", row.infoDegrees, PreviewTurns.rotationDegrees(row.sensor, row.rotation, row.front))
        }
    }
}
