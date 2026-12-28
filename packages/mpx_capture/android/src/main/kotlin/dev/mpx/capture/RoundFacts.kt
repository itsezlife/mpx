package dev.mpx.capture

import android.content.Context
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CameraMetadata

/** What is known of a round video before its camera is open. */
internal object RoundFacts {
    /**
     * Whether the system would put a question to the person, by what is known
     * of the [camera] and the [microphone] (as [MicrophoneAccess.of] says it).
     * Both are asked for at once, so one that is still open is enough.
     */
    fun asks(camera: String, microphone: String): Boolean =
        camera == "notDetermined" || microphone == "notDetermined"

    /** The cameras among [lenses], one `LENS_FACING` each, that a round uses. */
    fun cameras(lenses: List<Int?>): List<String> = buildList {
        if (CameraMetadata.LENS_FACING_FRONT in lenses) add("front")
        if (CameraMetadata.LENS_FACING_BACK in lenses) add("back")
    }

    /**
     * Whether the stage turns a picture left to right by itself. A front
     * camera's frames are [carried] mirrored by their own matrix, so that only
     * a picture that is not to be [mirrored], or one the matrix does not
     * carry, is turned.
     */
    fun flips(facing: String, mirrored: Boolean, carried: Boolean): Boolean =
        facing == "front" && mirrored != carried

    /**
     * How far, clockwise, the stage turns a picture that stands upright after
     * [rotation]: all of it, or the rest where the matrix [carried] the
     * [sensor]'s. A front one it mirrored after that turns the other way round.
     */
    fun turn(facing: String, rotation: Int, sensor: Int, carried: Boolean): Int = when {
        !carried -> rotation
        facing == "front" -> (sensor - rotation + 360) % 360
        else -> (rotation - sensor + 360) % 360
    }

    /**
     * Whether a round keeps both cameras open: the [sdk] can tell which go
     * together, one of the [together] sets has the [front] and the [back] one,
     * and the chip does not break down over it ([hardware], [socMaker]). Two at 60
     * frames a second are too much for any.
     */
    fun opensBoth(
        sdk: Int,
        socMaker: String?,
        hardware: String,
        front: String,
        back: String,
        together: Set<Set<String>>,
        frameRate: Int,
    ): Boolean = sdk >= 30 &&
        frameRate < 60 &&
        !isExynos(sdk, socMaker, hardware) &&
        together.any { front in it && back in it }

    // Two open cameras bring its kernel down.
    private fun isExynos(sdk: Int, socMaker: String?, hardware: String): Boolean {
        if (sdk >= 31 && !socMaker.isNullOrEmpty() && socMaker != "unknown") {
            return socMaker.equals("Samsung", ignoreCase = true)
        }
        val name = hardware.lowercase()
        return "exynos" in name || name.startsWith("s5e") || name.startsWith("universal")
    }

    /** The lenses of the device. Needs no access; not for the main thread. */
    fun lenses(context: Context): List<Int?> {
        val manager = context.getSystemService(CameraManager::class.java) ?: return emptyList()
        return manager.cameraIdList.map {
            manager.getCameraCharacteristics(it).get(CameraCharacteristics.LENS_FACING)
        }
    }
}
