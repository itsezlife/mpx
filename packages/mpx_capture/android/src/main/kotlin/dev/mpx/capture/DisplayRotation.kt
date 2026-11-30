package dev.mpx.capture

import android.content.Context
import android.hardware.display.DisplayManager
import android.os.Handler
import android.os.Looper
import android.view.Display
import android.view.Surface

/**
 * The default display's rotation (a `Surface.ROTATION_*`), followed while
 * started: [onChange] runs on the main thread with each new rotation.
 *
 * A display listener, not the configuration: a turn of 180 degrees (one
 * landscape to the other, portrait to upside down) changes no
 * configuration, so an activity hears nothing of it, while the camera's
 * frames must turn half round.
 */
internal class DisplayRotation(
    context: Context,
    private val onChange: (Int) -> Unit,
) {
    private val displays = context.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager
    private var last = -1
    private var started = false

    private val listener = object : DisplayManager.DisplayListener {
        override fun onDisplayAdded(displayId: Int) {}

        override fun onDisplayRemoved(displayId: Int) {}

        override fun onDisplayChanged(displayId: Int) {
            if (displayId != Display.DEFAULT_DISPLAY) return
            val now = rotation
            if (now == last) return
            last = now
            onChange(now)
        }
    }

    /** The rotation now; `ROTATION_0` without a default display. */
    val rotation: Int
        get() = displays.getDisplay(Display.DEFAULT_DISPLAY)?.rotation ?: Surface.ROTATION_0

    fun start() {
        if (started) return
        started = true
        last = rotation
        displays.registerDisplayListener(listener, Handler(Looper.getMainLooper()))
    }

    fun stop() {
        if (!started) return
        started = false
        displays.unregisterDisplayListener(listener)
    }
}
