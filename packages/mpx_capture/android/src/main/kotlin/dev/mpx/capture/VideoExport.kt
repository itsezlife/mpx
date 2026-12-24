package dev.mpx.capture

import dev.mpx.core.VideoTone

/** What an export must know of its source beyond the plan. */
internal class VideoSource(
    /** The upright frame, as `probe` reports it: the plan's geometry is in its pixels. */
    val width: Int,
    val height: Int,
    /** Frames a second, or null when the container does not tell. */
    val frameRate: Double?,
    /** Presentation time of the frame that shows where the plan's range starts. */
    val firstFrameUs: Long,
)

/** One change to a frame. */
internal sealed interface VideoStep {
    /** The colours changed, over the whole frame. */
    data class Tone(val tone: VideoTone) : VideoStep

    /** The image at [path] laid over the whole frame, which is [width] by [height]. */
    data class Overlay(val path: String, val width: Int, val height: Int) : VideoStep

    /** Frames start [us] earlier; the first, which would start before zero, at zero. */
    data class Lead(val us: Long) : VideoStep {
        fun timeOf(presentationTimeUs: Long): Long = maxOf(0L, presentationTimeUs - us)
    }

    /** Cut, turned and scaled to the output, all at once. */
    class Frame(val map: VideoFrameMap) : VideoStep

    /**
     * Pictures over the frame [map] made, in one pass: [moving], the last in
     * front, then the image at [above] over all of the source's frame.
     */
    class Layers(
        val moving: List<VideoEdit.Moving>,
        /** How long those have played at the output's time 0. */
        val offsetUs: Long,
        val above: String?,
        val map: VideoFrameMap,
    ) : VideoStep

    /** Scaled to the output, whole. */
    data class Fit(val width: Int, val height: Int) : VideoStep
}

/**
 * Everything decided about one export before Media3 is asked for it: what is
 * read of the source, what is done to its frames and in which order. Plain
 * values, so that the rules can be checked without a device.
 */
internal class VideoExport private constructor(
    /** The photo that is every frame, or null for the frames of the source. */
    val picture: String?,
    /** Start and end of what is read, in microseconds; null for all of the source. */
    val clip: VideoEdit.Range?,
    /** How much sound is dropped at the start of [clip]. */
    val soundLeadUs: Long,
    val removeAudio: Boolean,
    /**
     * An encoded output is SDR. Left to itself Media3 keeps HDR where the
     * device can, and writes H.265 for it whatever codec was asked for.
     */
    val toneMap: Boolean,
    /**
     * The frame rate to thin frames out to, or null to keep them all; the one
     * to make them at of a [picture].
     */
    val maxFrameRate: Int?,
    /** In the order they are applied. Empty when samples are copied. */
    val steps: List<VideoStep>,
) {
    companion object {
        /** The export of [request]; an edited one that is encoded needs its [source]. */
        fun of(request: CompressionRequest, source: VideoSource?): VideoExport {
            val edit = request.edit
            if (request.passthrough) {
                // Tone mapping or any step would make Media3 encode.
                return VideoExport(
                    picture = null,
                    clip = edit?.range,
                    soundLeadUs = 0,
                    removeAudio = edit?.muted == true,
                    toneMap = false,
                    maxFrameRate = null,
                    steps = emptyList(),
                )
            }
            if (edit == null) {
                return VideoExport(
                    picture = null,
                    clip = null,
                    soundLeadUs = 0,
                    removeAudio = false,
                    toneMap = true,
                    maxFrameRate = null,
                    steps = listOf(VideoStep.Fit(request.width, request.height)),
                )
            }
            requireNotNull(source) { "an edited export needs its source" }

            // Media3 starts at the first frame at or after the start, while
            // the frame before it is the one that shows there. So that one
            // is read too, and its lead taken off both tracks again.
            val lead = edit.range?.let { maxOf(0L, it.startUs - source.firstFrameUs) } ?: 0L
            val limit = edit.frameRate
            val map = VideoFrameMap(
                source.width,
                source.height,
                edit.geometry ?: VideoEdit.Geometry.full(source.width, source.height),
                request.width,
                request.height,
            )
            return VideoExport(
                picture = edit.picture,
                clip = edit.range?.let { VideoEdit.Range(it.startUs - lead, it.endUs) },
                soundLeadUs = if (edit.muted) 0 else lead,
                removeAudio = edit.muted,
                toneMap = edit.picture == null,
                // Thinning measures against an even beat, so it would also
                // drop frames of an uneven source that has none too many.
                maxFrameRate = limit
                    ?.takeIf {
                        edit.picture != null || source.frameRate == null || source.frameRate > it
                    }
                    ?.let { maxOf(1, it.toInt()) },
                steps = buildList {
                    if (lead > 0) add(VideoStep.Lead(lead))
                    // Before the overlay, which keeps its own colours, and
                    // before the cut, which a vignette is not measured by.
                    edit.tone?.let { add(VideoStep.Tone(it)) }
                    edit.overlay?.let { add(VideoStep.Overlay(it, source.width, source.height)) }
                    add(VideoStep.Frame(map))
                    // On the frame already cut and scaled: each picture is
                    // sampled once, and no more pixels are drawn than kept.
                    if (edit.moving.isNotEmpty() || edit.overlayAbove != null) {
                        add(VideoStep.Layers(edit.moving, edit.movingOffsetUs, edit.overlayAbove, map))
                    }
                },
            )
        }

        /**
         * The frame that shows at [atUs]: the last of [times] not after it,
         * or [atUs] itself when there is none. [times] are in decoding
         * order, from the sync frame before; no more are read than needed.
         */
        fun shownAt(atUs: Long, times: Sequence<Long>): Long {
            var shown: Long? = null
            var later = 0
            for (time in times) {
                // Read to decode what follows; an edit list leaves it out.
                if (time < 0) continue
                if (time > atUs) {
                    if (++later > MAX_REORDER) break
                } else {
                    later = 0
                    if (shown == null || time > shown) shown = time
                }
            }
            return shown ?: atUs
        }

        /**
         * How long Media3 has to show a photo for a frame at each step of
         * [frameRate] that begins within [durationUs]. It rounds the number
         * of frames, and the last one may be shown for less: the muxer ends
         * the file at [durationUs].
         */
        fun pictureDurationUs(durationUs: Long, frameRate: Int): Long {
            val frames = (durationUs - 1) * frameRate / 1_000_000 + 1
            return (frames * 1_000_000 + frameRate - 1) / frameRate
        }

        /**
         * The output's size as displayed, from the size Media3 [encoded]. A
         * portrait frame is encoded lying down with a rotation in the file,
         * and an encoder may settle for another size than was [planned].
         */
        fun displayedSize(planned: Pair<Int, Int>, encoded: Pair<Int, Int>): Pair<Int, Int> {
            val (width, height) = encoded
            return when {
                width <= 0 || height <= 0 -> planned
                encoded == planned -> planned
                (planned.first < planned.second) != (width < height) -> height to width
                else -> encoded
            }
        }

        // The most frames either codec lets one be decoded ahead of.
        private const val MAX_REORDER = 16
    }
}
