package dev.mpx.capture

import android.content.Context
import android.hardware.SensorManager
import android.view.OrientationEventListener
import android.view.Surface

/**
 * How the device is held, from its accelerometer, as the `Surface.ROTATION_*`
 * a photo takes: followed while started, [onChange] runs on the main thread
 * with each new one. Null until the first reading, and on a device without
 * an accelerometer.
 *
 * The photo's orientation is the device's, not the display's: a phone held
 * landscape with the system's rotation lock on, or before the interface has
 * turned, still takes a landscape photo.
 */
internal class DeviceRotation(
    context: Context,
    private val onChange: (Int) -> Unit,
) {
    // Degrees clockwise the device is turned from its natural orientation,
    // snapped to a quarter; -1 until the first reading.
    private var degrees = -1

    private val listener = object : OrientationEventListener(context, SensorManager.SENSOR_DELAY_NORMAL) {
        override fun onOrientationChanged(orientation: Int) {
            val snapped = snap(orientation, degrees)
            if (snapped == degrees) return
            degrees = snapped
            if (snapped >= 0) onChange(surfaceRotation(snapped))
        }
    }

    /** The rotation now, or null when not known. */
    val rotation: Int?
        get() = if (degrees < 0) null else surfaceRotation(degrees)

    fun start() {
        if (listener.canDetectOrientation()) listener.enable()
    }

    fun stop() {
        listener.disable()
        degrees = -1
    }

    companion object {
        /**
         * Past a quarter's edge by this many degrees before the next quarter
         * counts: a device held near 45 degrees does not flip between two.
         */
        const val HYSTERESIS = 5

        /**
         * The quarter (0, 90, 180, 270) a reading of [orientation] degrees
         * means after [last] (a quarter, or -1 for none yet). A device lying
         * flat (no reading) keeps [last].
         */
        fun snap(orientation: Int, last: Int): Int {
            if (orientation == OrientationEventListener.ORIENTATION_UNKNOWN) return last
            if (last < 0) return ((orientation + 45) / 90 * 90) % 360
            var away = kotlin.math.abs(orientation - last)
            away = minOf(away, 360 - away)
            if (away <= 45 + HYSTERESIS) return last
            return ((orientation + 45) / 90 * 90) % 360
        }

        /**
         * The target rotation of a capture taken with the device turned
         * [degrees] clockwise: the display's rotation that would show it
         * upright, which turns the other way.
         */
        fun surfaceRotation(degrees: Int): Int = when (degrees) {
            90 -> Surface.ROTATION_270
            180 -> Surface.ROTATION_180
            270 -> Surface.ROTATION_90
            else -> Surface.ROTATION_0
        }

        /**
         * The quarter turns clockwise the device is held at when a capture
         * takes [surfaceRotation]: the inverse of [surfaceRotation].
         */
        fun quarterTurns(surfaceRotation: Int): Int = when (surfaceRotation) {
            Surface.ROTATION_270 -> 1
            Surface.ROTATION_180 -> 2
            Surface.ROTATION_90 -> 3
            else -> 0
        }
    }
}
