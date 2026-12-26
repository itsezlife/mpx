package dev.mpx.capture

import android.hardware.camera2.CameraMetadata.LENS_FACING_BACK
import android.hardware.camera2.CameraMetadata.LENS_FACING_EXTERNAL
import android.hardware.camera2.CameraMetadata.LENS_FACING_FRONT
import org.junit.Assert.assertEquals
import org.junit.Test

class RoundFactsTest {
    @Test
    fun aQuestionIsDueWhileOneOfThemIsOpen() {
        val answers = listOf("granted", "denied", "notDetermined")
        for (camera in answers) {
            for (microphone in answers) {
                assertEquals(
                    "$camera, $microphone",
                    camera == "notDetermined" || microphone == "notDetermined",
                    RoundFacts.asks(camera = camera, microphone = microphone),
                )
            }
        }
    }

    @Test
    fun theCamerasOfARound() {
        assertEquals(
            listOf("front", "back"),
            RoundFacts.cameras(
                listOf(LENS_FACING_BACK, LENS_FACING_FRONT, LENS_FACING_BACK, LENS_FACING_EXTERNAL),
            ),
        )
        assertEquals(listOf("back"), RoundFacts.cameras(listOf(LENS_FACING_BACK)))
        assertEquals(emptyList<String>(), RoundFacts.cameras(listOf(LENS_FACING_EXTERNAL, null)))
    }
}
