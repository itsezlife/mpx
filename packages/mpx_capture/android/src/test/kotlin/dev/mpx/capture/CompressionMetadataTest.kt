package dev.mpx.capture

import androidx.media3.common.Metadata
import androidx.media3.container.MdtaMetadataEntry
import androidx.media3.container.Mp4LocationData
import androidx.media3.container.Mp4OrientationData
import androidx.media3.container.Mp4TimestampData
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

// A gallery dates a saved copy by the video's own creation time. A
// re-encoded video is a new file, made at the encode: it must not carry the
// source's capture time, or a copy saved later sits beside the original.
// A remux sends the source as it is, and keeps it.
class CompressionMetadataTest {
    private val captured = Mp4TimestampData(3_700_000_000L, 3_700_000_000L)
    private val appleDate = MdtaMetadataEntry(
        "com.apple.quicktime.creationdate",
        "2019-05-01T10:00:00+0000".toByteArray(),
        MdtaMetadataEntry.TYPE_INDICATOR_STRING,
    )
    private val fps = MdtaMetadataEntry(
        "com.android.capture.fps",
        byteArrayOf(0x42, 0xF0.toByte(), 0, 0),
        MdtaMetadataEntry.TYPE_INDICATOR_FLOAT32,
    )
    private val turn = Mp4OrientationData(90)
    private val place = Mp4LocationData(1f, 2f)

    private fun source(): MutableSet<Metadata.Entry> =
        linkedSetOf(captured, appleDate, fps, turn, place)

    @Test
    fun aReencodeDropsTheSourcesCaptureDates() {
        val entries = source()
        CompressionMetadata.forOutput(passthrough = false)!!
            .updateMetadataEntries(entries)
        assertEquals(setOf(fps, turn, place), entries)
    }

    @Test
    fun aRemuxKeepsEveryEntry() {
        assertNull(CompressionMetadata.forOutput(passthrough = true))
    }
}
