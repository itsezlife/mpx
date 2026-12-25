package dev.mpx.capture

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager

/**
 * Which way is up in the device's own axes (x to its right side, y to its
 * top edge, z out of the screen), from its gravity sensor, or the
 * accelerometer without one: followed while started, on the main thread.
 *
 * [DeviceRotation] tells the quarter a photo is saved in; this the few
 * degrees past it, which the Dart side turns into the photo's level angle.
 */
internal class DeviceTilt(context: Context) : SensorEventListener {
    private val sensors = context.getSystemService(Context.SENSOR_SERVICE) as? SensorManager
    private var started = false

    /** The way up now, or null when not known. */
    var up: List<Double>? = null
        private set

    fun start() {
        val sensors = sensors ?: return
        if (started) return
        val sensor = sensors.getDefaultSensor(Sensor.TYPE_GRAVITY)
            ?: sensors.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
            ?: return
        started = sensors.registerListener(this, sensor, SensorManager.SENSOR_DELAY_UI)
    }

    fun stop() {
        sensors?.unregisterListener(this)
        started = false
        up = null
    }

    // A device at rest reads the push that holds it up, which points up.
    override fun onSensorChanged(event: SensorEvent) {
        if (started) up = List(3) { event.values[it].toDouble() }
    }

    override fun onAccuracyChanged(sensor: Sensor, accuracy: Int) {}
}
