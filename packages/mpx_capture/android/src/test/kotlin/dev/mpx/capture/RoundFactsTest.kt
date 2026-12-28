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

    @Test
    fun aFrontPictureIsMirroredOnceAndABackOneNever() {
        for (carried in listOf(true, false)) {
            for (mirrored in listOf(true, false)) {
                val flips = RoundFacts.flips("front", mirrored = mirrored, carried = carried)
                // What the matrix does, and the stage after it.
                assertEquals("carried $carried", mirrored, carried != flips)
                assertEquals(false, RoundFacts.flips("back", mirrored = mirrored, carried = carried))
            }
        }
    }

    @Test
    fun aPictureStandsUpright() {
        // A display turned by 0, 90, 180 and 270 degrees: what the picture is
        // still to be turned by is the same for both cameras.
        for (display in listOf(0, 90, 180, 270)) {
            val front = (270 + display) % 360
            val back = (90 - display + 360) % 360
            val left = (360 - display) % 360
            assertEquals("$display", left, RoundFacts.turn("front", front, sensor = 270, carried = true))
            assertEquals("$display", left, RoundFacts.turn("back", back, sensor = 90, carried = true))
            assertEquals(front, RoundFacts.turn("front", front, sensor = 270, carried = false))
        }
    }

    @Test
    fun bothCamerasAreOpenOnlyWhereTheDeviceCan() {
        fun opens(
            sdk: Int = 35,
            maker: String? = "QTI",
            hardware: String = "qcom",
            together: Set<Set<String>> = setOf(setOf("2", "3"), setOf("0", "1")),
            frameRate: Int = 30,
        ) = RoundFacts.opensBoth(sdk, maker, hardware, "1", "0", together, frameRate)

        assertEquals(true, opens())
        assertEquals("nobody tells before", false, opens(sdk = 29))
        assertEquals("not these two", false, opens(together = setOf(setOf("0", "2"))))
        assertEquals("too fast", false, opens(frameRate = 60))
        assertEquals("none", false, opens(together = emptySet()))
        assertEquals("the chip", false, opens(maker = "Samsung"))
        assertEquals("the chip, unnamed", false, opens(maker = "unknown", hardware = "s5e9945"))
        assertEquals("the chip, before it had a name", false, opens(sdk = 30, maker = null, hardware = "exynos2100"))
    }
}
