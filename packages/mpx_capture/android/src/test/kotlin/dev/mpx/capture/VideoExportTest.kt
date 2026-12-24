package dev.mpx.capture

import dev.mpx.core.VideoTone
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class VideoExportTest {
    private fun request(edit: VideoEdit?, passthrough: Boolean = false) = CompressionRequest(
        job = 1,
        source = "/in.mp4",
        output = "/out.mp4",
        width = 432,
        height = 242,
        videoBitrate = 1_000_000,
        audioBitrate = 64_000,
        audioChannels = 2,
        passthrough = passthrough,
        durationUs = 1_000_000,
        edit = edit,
    )

    private fun export(edit: VideoEdit, frameRate: Double? = 30.0, firstFrameUs: Long = 0) =
        VideoExport.of(request(edit), VideoSource(640, 360, frameRate, firstFrameUs))

    private fun VideoExport.stepNames() = steps.map { it::class.simpleName }

    @Test
    fun anUneditedVideoIsOnlyScaled() {
        val export = VideoExport.of(request(null), null)
        assertEquals(listOf(VideoStep.Fit(432, 242)), export.steps)
        assertNull(export.clip)
        assertNull(export.maxFrameRate)
        assertFalse(export.removeAudio)
        assertTrue(export.toneMap)
    }

    // Any step, and tone mapping too, makes Media3 encode.
    @Test
    fun aCopyAsksForNothingThatEncodes() {
        for (edit in listOf(null, VideoEdit(range = VideoEdit.Range(0, 1_500_000), muted = true))) {
            val export = VideoExport.of(request(edit, passthrough = true), null)
            assertEquals(emptyList<VideoStep>(), export.steps)
            assertFalse(export.toneMap)
            assertNull(export.maxFrameRate)
            assertEquals(0, export.soundLeadUs)
            assertEquals(edit?.range, export.clip)
            assertEquals(edit != null, export.removeAudio)
        }
    }

    // The overlay lies over the upright source, so it goes on before the cut.
    @Test
    fun theOverlayGoesOnBeforeTheGeometry() {
        val export = export(
            VideoEdit(
                range = VideoEdit.Range(715_000, 1_500_000),
                overlay = "/over.png",
                geometry = VideoEdit.Geometry(250.0, 170.0, 320.0, 240.0),
            ),
            firstFrameUs = 700_000,
        )
        assertEquals(listOf("Lead", "Overlay", "Frame"), export.stepNames())
        assertEquals(VideoStep.Overlay("/over.png", 640, 360), export.steps[1])
        val map = (export.steps[2] as VideoStep.Frame).map
        assertEquals(432 to 242, map.outputWidth to map.outputHeight)
    }

    // Under the overlay, which keeps its colours, and over the whole frame,
    // which a vignette is measured by.
    @Test
    fun theColoursChangeBeforeTheOverlayAndTheGeometry() {
        val tone = VideoTone(DoubleArray(17) { 1.0 })
        val geometry = VideoEdit.Geometry(250.0, 170.0, 320.0, 240.0)
        val export = export(
            VideoEdit(
                range = VideoEdit.Range(715_000, 1_500_000),
                tone = tone,
                overlay = "/over.png",
                geometry = geometry,
            ),
            firstFrameUs = 700_000,
        )
        assertEquals(listOf("Lead", "Tone", "Overlay", "Frame"), export.stepNames())
        assertEquals(VideoStep.Tone(tone), export.steps[1])
        assertEquals(listOf("Tone", "Frame"), export(VideoEdit(tone = tone)).stepNames())
    }

    private val moving = VideoEdit.Moving("/loop.mpxf", 100.0, 80.0, 60.0, 40.0)

    // On the frame already cut, so that each picture is sampled once.
    @Test
    fun whatMovesGoesOnAfterTheGeometry() {
        val export = export(
            VideoEdit(
                range = VideoEdit.Range(715_000, 1_500_000),
                overlay = "/below.png",
                moving = listOf(moving),
                movingOffsetUs = 400_000,
                overlayAbove = "/above.png",
            ),
            firstFrameUs = 700_000,
        )
        assertEquals(listOf("Lead", "Overlay", "Frame", "Layers"), export.stepNames())
        val layers = export.steps.last() as VideoStep.Layers
        assertEquals(listOf(moving), layers.moving)
        assertEquals("/above.png", layers.above)
        assertEquals(400_000, layers.offsetUs)
        assertEquals((export.steps[2] as VideoStep.Frame).map, layers.map)
        assertEquals(listOf("Frame", "Layers"), export(VideoEdit(moving = listOf(moving))).stepNames())
    }

    @Test
    fun aPhotoIsEveryFrame() {
        val export = export(
            VideoEdit(picture = "/photo.jpg", moving = listOf(moving), muted = true, frameRate = 30.0),
        )
        assertEquals("/photo.jpg", export.picture)
        assertEquals(30, export.maxFrameRate)
        assertFalse(export.toneMap)
        assertNull(export.clip)
        assertEquals(listOf("Frame", "Layers"), export.stepNames())
    }

    // As many frames as begin within the length, whatever Media3 rounds to.
    @Test
    fun aPhotoIsShownForWholeFrames() {
        for ((durationUs, frames) in listOf(
            3_000_000L to 90, 2_017_000L to 61, 2_016_666L to 61, 33_333L to 1,
            33_334L to 1, 33_335L to 2, 1L to 1, 1_000_000L to 30,
        )) {
            val shownUs = VideoExport.pictureDurationUs(durationUs, 30)
            // Media3's ConstantRateTimestampIterator.
            assertEquals("$durationUs", frames, Math.round(30f * (shownUs / 1_000_000f)))
        }
    }

    @Test
    fun withoutGeometryTheWholeFrameIsKept() {
        val export = export(VideoEdit(overlay = "/over.png"))
        assertEquals(listOf("Overlay", "Frame"), export.stepNames())
        val matrix = (export.steps[1] as VideoStep.Frame).map.matrix
        val identity = FloatArray(16) { if (it % 5 == 0) 1f else 0f }
        assertArrayEquals(identity, matrix, 0f)
    }

    // Read from the frame that shows at the start; what is read too early
    // comes off both tracks, so the output is as long as planned.
    @Test
    fun aStartBetweenFramesShowsTheFrameBefore() {
        val range = VideoEdit.Range(715_000, 1_500_000)
        val export = export(VideoEdit(range = range), firstFrameUs = 700_000)
        assertEquals(VideoEdit.Range(700_000, 1_500_000), export.clip)
        assertEquals(15_000, export.soundLeadUs)
        val lead = export.steps.first() as VideoStep.Lead
        assertEquals(
            listOf(0L, 18_333L, 51_667L),
            listOf(0L, 33_333L, 66_667L).map(lead::timeOf),
        )
    }

    @Test
    fun aStartOnAFrameNeedsNoLead() {
        val range = VideoEdit.Range(700_000, 1_500_000)
        val export = export(VideoEdit(range = range), firstFrameUs = 700_000)
        assertEquals(range, export.clip)
        assertEquals(0, export.soundLeadUs)
        assertEquals(listOf("Frame"), export.stepNames())
    }

    @Test
    fun aMutedVideoHasNoSoundToTrim() {
        val edit = VideoEdit(range = VideoEdit.Range(715_000, 1_500_000), muted = true)
        val export = export(edit, firstFrameUs = 700_000)
        assertTrue(export.removeAudio)
        assertEquals(0, export.soundLeadUs)
        assertEquals(listOf("Lead", "Frame"), export.stepNames())
    }

    @Test
    fun framesAreThinnedOnlyWhenThereAreTooMany() {
        fun limited(limit: Double?, source: Double?) =
            export(VideoEdit(frameRate = limit), frameRate = source).maxFrameRate
        assertEquals(59, limited(59.0, 60.0))
        assertEquals(59, limited(59.0, 240.0))
        assertNull(limited(30.0, 30.0))
        assertNull(limited(29.97, 29.97))
        // The plan's guess for a source that does not tell.
        assertEquals(25, limited(25.0, null))
        assertNull(limited(null, 60.0))
    }

    @Test
    fun findsTheFrameThatShows() {
        val even = List(60) { it * 1_000_000L / 30 }
        fun shown(at: Long, times: List<Long> = even) = VideoExport.shownAt(at, times.asSequence())
        assertEquals(700_000, shown(700_000))
        assertEquals(700_000, shown(715_000))
        assertEquals(666_666, shown(699_999))
        assertEquals(even.last(), shown(5_000_000))
        // Decoding order: the frame wanted comes after later ones.
        val reordered = listOf(0L, 133_333L, 66_666L, 33_333L, 100_000L, 266_666L)
        assertEquals(33_333, shown(50_000, reordered))
        // An edit list leaves the frames before zero out.
        assertEquals(0, shown(20_000, listOf(-66_666L, -33_333L, 0L, 33_333L)))
        // Before the first frame there is none: the asked time stands.
        assertEquals(20_000, shown(20_000, listOf(-33_333L, 66_666L, 100_000L)))
        assertEquals(100_000, shown(120_000, reordered))
        // Nothing before the start: there is no frame to go back to.
        assertEquals(10, shown(10, listOf(20L, 30L)))
        assertEquals(10, shown(10, emptyList()))
    }

    @Test
    fun stopsReadingOnceTheFrameIsSure() {
        var read = 0
        val endless = generateSequence(0L) { it + 10 }.onEach { read++ }
        assertEquals(50, VideoExport.shownAt(55, endless))
        assertTrue("read $read", read < 40)
    }

    // A portrait output is a landscape stream with a rotation in the file.
    @Test
    fun reportsTheSizeAsDisplayed() {
        val table = listOf(
            // planned, encoded -> displayed
            Triple(640 to 360, 640 to 360, 640 to 360),
            Triple(360 to 640, 640 to 360, 360 to 640),
            Triple(300 to 400, 400 to 300, 300 to 400),
            Triple(360 to 360, 360 to 360, 360 to 360),
            // The encoder took another size than asked.
            Triple(854 to 480, 848 to 480, 848 to 480),
            Triple(480 to 854, 848 to 480, 480 to 848),
            // Media3 did not tell.
            Triple(360 to 640, -1 to -1, 360 to 640),
        )
        for ((planned, encoded, displayed) in table) {
            assertEquals("$planned $encoded", displayed, VideoExport.displayedSize(planned, encoded))
        }
    }

    @Test
    fun scalesAnOverlayByHalvesAtMost() {
        assertEquals(emptyList<Any>(), OverlayImage.scalings(640, 360, 640, 360))
        assertEquals(listOf(640 to 360), OverlayImage.scalings(1280, 720, 640, 360))
        assertEquals(listOf(1920 to 1080), OverlayImage.scalings(1280, 720, 1920, 1080))
        assertEquals(
            listOf(1280 to 720, 640 to 360, 480 to 270),
            OverlayImage.scalings(2560, 1440, 480, 270),
        )
        assertEquals(listOf(501 to 800, 251 to 800), OverlayImage.scalings(1001, 400, 251, 800))
    }
}
