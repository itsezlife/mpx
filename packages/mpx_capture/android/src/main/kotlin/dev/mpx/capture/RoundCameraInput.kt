package dev.mpx.capture

import android.graphics.SurfaceTexture
import android.os.Handler
import android.os.SystemClock
import android.util.Size
import android.view.Surface
import androidx.camera.core.SurfaceRequest
import java.util.concurrent.Executor
import kotlin.math.abs

/**
 * One camera's frames as a round video takes them: the texture they come in
 * and how it stands upright. On the thread of its [stage].
 */
internal class RoundCameraInput(
    val facing: String,
    private val stage: GlStage,
    private val mirrorsFront: Boolean,
    private val opening: RoundOpening,
    private val onFrame: (RoundCameraInput) -> Unit,
) {
    /** The sensor's own turn; known once the camera is bound. */
    @Volatile var sensorDegrees = 0
    private var texture = 0
    private var target: SurfaceTexture? = null
    private var bufferSize = Size(640, 480)
    private var rotationDegrees = 0

    // A camera that writes its orientation into the buffer (the
    // SurfaceTexture's matrix carries it) has already turned the frame by the
    // sensor's rotation, and a front one has mirrored it.
    private var cameraTransform = false
    private val matrix = FloatArray(16)

    /** What a timestamp of this camera is short of the recording's clock. */
    private var skewNs = 0L

    /** Whether [paint] has something to paint. */
    var hasFrame = false
        private set

    /** The time of the latest frame, on the clock of [nowNs]. */
    var timeNs = 0L
        private set

    /** How long its first frames were black, and left out. */
    val blackMs get() = opening.waitedMs

    /** Whether its latest frame counts: from its first real picture on. */
    fun isOpen(isBlack: () -> Boolean) = opening.takes(nowNs(), isBlack)

    fun provide(request: SurfaceRequest, handler: Handler, executor: Executor, isOver: () -> Boolean) {
        val name = stage.externalTexture()
        val source = SurfaceTexture(name).apply {
            setDefaultBufferSize(request.resolution.width, request.resolution.height)
            setOnFrameAvailableListener({ if (!isOver() && it === target) take(it) }, handler)
        }
        request.setTransformationInfoListener(executor) { info ->
            rotationDegrees = info.rotationDegrees
            cameraTransform = info.hasCameraTransform()
        }
        val surface = Surface(source)
        request.provideSurface(surface, executor) {
            surface.release()
            source.release()
            if (!isOver()) stage.deleteTexture(name)
            if (target === source) release()
        }
        texture = name
        target = source
        bufferSize = request.resolution
    }

    private fun take(source: SurfaceTexture) {
        source.updateTexImage()
        source.getTransformMatrix(matrix)
        if (!hasFrame) skewNs = skewOf(source.timestamp)
        hasFrame = true
        timeNs = source.timestamp + skewNs
        onFrame(this)
    }

    /** Paints the latest frame upright into what is bound. */
    fun paint(side: Int) = stage.paint(
        side, texture, matrix, bufferSize.width, bufferSize.height, rotationDegrees,
        RoundFacts.turn(facing, rotationDegrees, sensorDegrees, cameraTransform),
        RoundFacts.flips(facing, mirrorsFront, cameraTransform),
    )

    /** Nothing is painted of it any more. */
    fun release() {
        target?.release()
        target = null
        hasFrame = false
    }

    companion object {
        /** The clock everything in a recording is timed by. */
        fun nowNs() = SystemClock.elapsedRealtimeNanos()

        // A camera stamps its frames with boot or with monotonic time, by
        // device; one that does with neither has its first frame count as now.
        private fun skewOf(frameNs: Long): Long {
            val boot = nowNs()
            val monotonic = System.nanoTime()
            return when {
                minOf(abs(frameNs - boot), abs(frameNs - monotonic)) > 1_000_000_000L -> boot - frameNs
                abs(frameNs - boot) <= abs(frameNs - monotonic) -> 0
                else -> boot - monotonic
            }
        }
    }
}
