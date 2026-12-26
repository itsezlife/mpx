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

    /** The lenses of the device. Needs no access; not for the main thread. */
    fun lenses(context: Context): List<Int?> {
        val manager = context.getSystemService(CameraManager::class.java) ?: return emptyList()
        return manager.cameraIdList.map {
            manager.getCameraCharacteristics(it).get(CameraCharacteristics.LENS_FACING)
        }
    }
}
