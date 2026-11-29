package dev.mpx.capture

import androidx.media3.container.MdtaMetadataEntry
import androidx.media3.container.Mp4OrientationData
import androidx.media3.transformer.InAppMp4Muxer

/**
 * What a compression's output keeps of its source's metadata.
 *
 * Transformer copies the source's container metadata into the output: the
 * `mvhd` creation time, the `©xyz` location, XMP, and every QuickTime `mdta`
 * key a camera wrote (place, capture date, make, model, software). A
 * compressed video, re-encoded or only remuxed, is a new file made now and
 * sent to other people: it says nothing of where, when or on what the
 * source was shot. A gallery dates a saved copy by the creation time, and
 * without one the muxer stamps the compression's time.
 *
 * The rule is an allowlist, not a list of what to drop, so a key a camera
 * adds later does not leak: only what plays the video stays, its
 * orientation and its capture frame rate (a high-speed capture plays as
 * slow motion by it). A video sent as it is never reaches the muxer and
 * keeps everything.
 */
internal object CompressionMetadata {
    // The capture frame rate an Android camera writes.
    private const val CAPTURE_FPS = "com.android.capture.fps"

    /** The muxer's metadata hook, for a re-encode and a remux alike. */
    val provider = InAppMp4Muxer.MetadataProvider { entries ->
        entries.retainAll { entry ->
            entry is Mp4OrientationData ||
                (entry is MdtaMetadataEntry && entry.key == CAPTURE_FPS)
        }
    }
}
