package dev.mpx.capture

import androidx.media3.container.MdtaMetadataEntry
import androidx.media3.container.Mp4TimestampData
import androidx.media3.transformer.InAppMp4Muxer

/**
 * What a compression's output keeps of its source's metadata.
 *
 * Transformer copies the source's container metadata into the output,
 * its `mvhd` creation time included. A gallery dates a video by that time,
 * so a re-encoded video saved later (by its sender, from the file it sent)
 * was listed at the source's capture time, beside the original. A
 * re-encode is a new file made now: its capture dates are dropped, and the
 * muxer stamps the encode time. A remux sends the source as it is and keeps
 * everything. Orientation, frame rate and the rest stay either way.
 */
internal object CompressionMetadata {
    // The QuickTime key a phone camera writes its capture date under.
    private const val APPLE_CREATION_DATE = "com.apple.quicktime.creationdate"

    /** The muxer's metadata hook for an output, null for a remux. */
    fun forOutput(passthrough: Boolean): InAppMp4Muxer.MetadataProvider? =
        if (passthrough) {
            null
        } else {
            InAppMp4Muxer.MetadataProvider { entries ->
                entries.removeAll { entry ->
                    entry is Mp4TimestampData ||
                        (entry is MdtaMetadataEntry && entry.key == APPLE_CREATION_DATE)
                }
            }
        }
}
