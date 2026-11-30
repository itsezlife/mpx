package dev.mpx.capture

import android.content.Context
import android.hardware.display.DisplayManager
import android.os.Handler
import android.os.Looper
import android.view.Display
import android.view.Surface
import android.view.View
import android.view.ViewTreeObserver

/**
 * The default display's rotation (a `Surface.ROTATION_*`) and the shape of
 * the view the interface is drawn in, followed while started: [onChange]
 * runs on the main thread when either changes.
 *
 * Two sources. The layout pass of [window] (the interface's view) comes
 * first: it is the pass that hands the interface its new size, so a turn
 * heard there reaches Dart with that size. The display listener can come
 * some 50 ms later (seen on a turn from portrait to landscape), three
 * frames drawn at the new size with the old turn. It stays for what no
 * layout tells: a turn of 180 degrees (one landscape to the other,
 * portrait to upside down) changes neither the size nor the configuration,
 * while the camera's frames must turn half round.
 */
internal class DisplayRotation(
    context: Context,
    // The view the interface is drawn in, or null without an activity.
    private val window: () -> View?,
    private val onChange: () -> Unit,
) {
    private val displays = context.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager
    private var lastRotation = -1
    private var lastLandscape: Boolean? = null
    private var started = false

    // The view whose layout passes are heard, and the observer the listener
    // was added to (a view's observer can change when it attaches).
    private var observed: View? = null
    private var observer: ViewTreeObserver? = null

    private val displayListener = object : DisplayManager.DisplayListener {
        override fun onDisplayAdded(displayId: Int) {}

        override fun onDisplayRemoved(displayId: Int) {}

        override fun onDisplayChanged(displayId: Int) {
            if (displayId == Display.DEFAULT_DISPLAY) check()
        }
    }

    private val layoutListener = ViewTreeObserver.OnGlobalLayoutListener { check() }

    /** The rotation now; `ROTATION_0` without a default display. */
    val rotation: Int
        get() = displays.getDisplay(Display.DEFAULT_DISPLAY)?.rotation ?: Surface.ROTATION_0

    /**
     * Whether the interface's view is wider than tall now, or null when
     * there is none laid out.
     */
    val landscape: Boolean?
        get() {
            val view = window() ?: return null
            if (!view.isAttachedToWindow || view.width == 0 || view.height == 0) return null
            return view.width > view.height
        }

    fun start() {
        if (started) return
        started = true
        lastRotation = rotation
        lastLandscape = landscape
        displays.registerDisplayListener(displayListener, Handler(Looper.getMainLooper()))
        observe()
    }

    fun stop() {
        if (!started) return
        started = false
        displays.unregisterDisplayListener(displayListener)
        unobserve()
    }

    // Listens to the interface view's layout passes; moves to a new view
    // when the activity changed.
    private fun observe() {
        val view = window()
        if (view === observed && observer?.isAlive == true) return
        unobserve()
        view ?: return
        observed = view
        observer = view.viewTreeObserver.also { it.addOnGlobalLayoutListener(layoutListener) }
    }

    private fun unobserve() {
        val old = observer
        if (old != null && old.isAlive) old.removeOnGlobalLayoutListener(layoutListener)
        observed?.viewTreeObserver?.let { if (it.isAlive) it.removeOnGlobalLayoutListener(layoutListener) }
        observer = null
        observed = null
    }

    private fun check() {
        if (!started) return
        observe()
        val nowRotation = rotation
        val nowLandscape = landscape
        if (nowRotation == lastRotation && nowLandscape == lastLandscape) return
        lastRotation = nowRotation
        lastLandscape = nowLandscape
        onChange()
    }
}
