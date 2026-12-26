package dev.mpx.core

import android.annotation.SuppressLint
import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Handler
import android.os.PowerManager
import android.util.Log

/**
 * The sensors of the phone, and the system's lock that darkens the screen
 * while something is at the earpiece. Readings come on [events]' thread.
 */
internal class MpxAndroidEar(
    context: Context,
    private val events: Handler,
    private val read: (kind: String, at: Long, values: DoubleArray) -> Unit,
) : MpxEarSystem {
    private val sensors = context.getSystemService(Context.SENSOR_SERVICE) as? SensorManager
    private val power = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
    private val distance = sensors?.getDefaultSensor(Sensor.TYPE_PROXIMITY)

    /** The two that tell gravity from the movement, else the one that does not. */
    private val motion: List<Sensor> = run {
        val gravity = sensors?.getDefaultSensor(Sensor.TYPE_GRAVITY)
        val movement = sensors?.getDefaultSensor(Sensor.TYPE_LINEAR_ACCELERATION)
        if (gravity != null && movement != null) {
            listOf(gravity, movement)
        } else {
            listOfNotNull(sensors?.getDefaultSensor(Sensor.TYPE_ACCELEROMETER))
        }
    }

    val hasDistance get() = distance != null
    val hasMotion get() = motion.isNotEmpty()

    private inner class Reader : SensorEventListener {
        override fun onSensorChanged(event: SensorEvent) {
            val values = event.values
            when (event.sensor.type) {
                Sensor.TYPE_PROXIMITY ->
                    tell("distance", event, values[0].toDouble(), event.sensor.maximumRange.toDouble())
                Sensor.TYPE_GRAVITY -> tellVector("gravity", event)
                Sensor.TYPE_LINEAR_ACCELERATION -> tellVector("movement", event)
                Sensor.TYPE_ACCELEROMETER -> tellVector("acceleration", event)
            }
        }

        private fun tellVector(kind: String, event: SensorEvent) = tell(
            kind,
            event,
            event.values[0].toDouble(),
            event.values[1].toDouble(),
            event.values[2].toDouble(),
        )

        private fun tell(kind: String, event: SensorEvent, vararg values: Double) =
            read(kind, event.timestamp / 1000, values)

        override fun onAccuracyChanged(sensor: Sensor, accuracy: Int) = Unit
    }

    private val distanceReader = Reader()
    private val motionReader = Reader()

    override fun readDistance(reads: Boolean) {
        val sensors = sensors ?: return
        sensors.unregisterListener(distanceReader)
        if (reads && distance != null) {
            // It tells the distance of now at once.
            sensors.registerListener(distanceReader, distance, SensorManager.SENSOR_DELAY_NORMAL, events)
        }
    }

    override fun readMotion(every: Int?) {
        val sensors = sensors ?: return
        sensors.unregisterListener(motionReader)
        if (every == null) return
        for (sensor in motion) sensors.registerListener(motionReader, sensor, every, events)
    }

    private val lock: PowerManager.WakeLock? = power
        ?.takeIf { it.isWakeLockLevelSupported(PowerManager.PROXIMITY_SCREEN_OFF_WAKE_LOCK) }
        ?.newWakeLock(PowerManager.PROXIMITY_SCREEN_OFF_WAKE_LOCK, "mpx:ear")
        ?.apply { setReferenceCounted(false) }

    // Held for as long as the phone is at the ear, however long that is: it
    // keeps nothing awake, and every way out of [MpxEar] lets it go.
    @SuppressLint("WakelockTimeout")
    override fun darken(darkens: Boolean) {
        val lock = lock ?: return
        try {
            if (darkens) lock.acquire() else if (lock.isHeld) lock.release()
        } catch (error: SecurityException) {
            // The app does not declare WAKE_LOCK: the screen stays on.
            Log.w("MpxEar", "the screen stays on at the ear", error)
        }
    }
}
