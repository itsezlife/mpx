package dev.mpx.capture

import androidx.media3.common.Metadata
import androidx.media3.container.MdtaMetadataEntry
import androidx.media3.container.Mp4LocationData
import androidx.media3.container.Mp4OrientationData
import androidx.media3.container.Mp4TimestampData
import androidx.media3.container.XmpData
import org.junit.Assert.assertEquals
import org.junit.Test

// A compressed video is a new file made at the compression, whether it was
// re-encoded or only remuxed. It carries how to play it (orientation, the
// capture frame rate) and nothing about where, when or on what the source
// was shot: no place, no capture date (a gallery would list a saved copy
// beside the original), no device.
class CompressionMetadataTest {
    private val captured = Mp4TimestampData(3_700_000_000L, 3_700_000_000L)
    private val place = Mp4LocationData(55.75f, 37.61f)
    private val fps = MdtaMetadataEntry(
        "com.android.capture.fps",
        byteArrayOf(0x42, 0xF0.toByte(), 0, 0),
        MdtaMetadataEntry.TYPE_INDICATOR_FLOAT32,
    )
    private val turn = Mp4OrientationData(90)
    private val xmp = XmpData(
        "<x:xmpmeta><exif:GPSLatitude>55,45N</exif:GPSLatitude></x:xmpmeta>".toByteArray(),
    )

    // What phone cameras write under QuickTime keys.
    private val appleDate = mdta("com.apple.quicktime.creationdate", "2019-05-01T10:00:00+0000")
    private val applePlace = mdta("com.apple.quicktime.location.ISO6709", "+55.7500+037.6100+150.000/")
    private val appleMake = mdta("com.apple.quicktime.make", "Apple")
    private val appleModel = mdta("com.apple.quicktime.model", "iPhone 15 Pro")
    private val appleSoftware = mdta("com.apple.quicktime.software", "17.4")
    private val androidModel = mdta("com.android.model", "SM-S918B")
    private val androidMaker = mdta("com.android.manufacturer", "samsung")

    private fun mdta(key: String, value: String) =
        MdtaMetadataEntry(key, value.toByteArray(), MdtaMetadataEntry.TYPE_INDICATOR_STRING)

    private fun source(): MutableSet<Metadata.Entry> = linkedSetOf(
        captured, place, fps, turn, xmp,
        appleDate, applePlace, appleMake, appleModel, appleSoftware,
        androidModel, androidMaker,
    )

    @Test
    fun aCompressionKeepsOnlyHowToPlayIt() {
        val entries = source()
        CompressionMetadata.provider.updateMetadataEntries(entries)
        assertEquals(setOf(fps, turn), entries)
    }
}
