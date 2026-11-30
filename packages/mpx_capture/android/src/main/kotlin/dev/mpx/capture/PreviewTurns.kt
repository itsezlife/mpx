package dev.mpx.capture

/**
 * The quarter turns that stand a camera's preview upright, worked out from
 * the display's rotation alone.
 *
 * The camera library reports the same turn through its transformation info,
 * but only after the new target rotation has gone through it, frames after
 * the interface has laid out in its new size. Worked out here when the
 * interface turns, the turn reaches Dart with that size.
 */
internal object PreviewTurns {
    /**
     * Degrees clockwise the camera's frames turn to stand upright on a
     * display at [rotation] (a `Surface.ROTATION_*`): the sensor's turn less
     * the display's for a back camera, plus it for a front camera (whose
     * frames come mirrored).
     */
    fun rotationDegrees(sensorDegrees: Int, rotation: Int, front: Boolean): Int {
        val display = Math.floorMod(rotation, 4) * 90
        return if (front) {
            (sensorDegrees + display) % 360
        } else {
            (sensorDegrees - display + 360) % 360
        }
    }

    /**
     * The quarter turns the preview takes: [rotationDegrees] less the
     * [matrixTurns] the frames' own transform matrix already applies.
     */
    fun of(sensorDegrees: Int, rotation: Int, front: Boolean, matrixTurns: Int): Int =
        Math.floorMod(rotationDegrees(sensorDegrees, rotation, front) - matrixTurns * 90, 360) / 90
}
