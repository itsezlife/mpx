package dev.mpx.capture

import dev.mpx.core.VideoTone

/** The edit keys of the transcode plan (the format is with the Dart `TranscodePlanEncoder`). */
data class VideoEdit(
    /** The part of the source that plays, in microseconds, end exclusive. */
    val range: Range? = null,
    val muted: Boolean = false,
    /** How the colours of every frame are changed. */
    val tone: VideoTone? = null,
    /** Path of the image laid over the whole upright frame. */
    val overlay: String? = null,
    val geometry: Geometry? = null,
    /** The most frames a second; of a [picture], exactly those. */
    val frameRate: Double? = null,
    /** What moves over the frame and [overlay], the last in front. */
    val moving: List<Moving> = emptyList(),
    /** How long the loops of [moving] have played in the first frame of the output. */
    val movingOffsetUs: Long = 0,
    /** Path of the image laid over [moving], as [overlay] is. */
    val overlayAbove: String? = null,
    /** Path of a photo that is every frame, in place of a source video. */
    val picture: String? = null,
) {
    /** The files that must be there. */
    val files: List<String>
        get() = listOfNotNull(picture, overlay, overlayAbove) + moving.map { it.path }

    /** A frame loop and where it lies in the upright frame, in its pixels, y down. */
    data class Moving(
        val path: String,
        val centerX: Double,
        val centerY: Double,
        val width: Double,
        val height: Double,
        /** Degrees, clockwise. */
        val angle: Double = 0.0,
        /** Before the turn. */
        val mirrored: Boolean = false,
    )

    data class Range(val startUs: Long, val endUs: Long)

    /** What is kept of the upright frame and how it is turned, in its pixels, y down. */
    data class Geometry(
        val centerX: Double,
        val centerY: Double,
        val width: Double,
        val height: Double,
        /** Degrees, clockwise. */
        val angle: Double = 0.0,
        /** Right angles clockwise, after [mirrored]. */
        val quarterTurns: Int = 0,
        val mirrored: Boolean = false,
    ) {
        companion object {
            /** All of a frame of [width] by [height], upright. */
            fun full(width: Int, height: Int) =
                Geometry(width / 2.0, height / 2.0, width.toDouble(), height.toDouble())
        }
    }

    companion object {
        /** The edit in the plan [args], or null when the plan has none. */
        fun from(args: Map<*, *>): VideoEdit? {
            if (args["edited"] != true) return null
            fun number(key: String) = args[key] as? Number
            fun need(key: String) =
                number(key)?.toDouble() ?: throw CaptureException.failed("compress: missing $key")
            val start = number("startUs")
            return VideoEdit(
                range = start?.let { Range(it.toLong(), need("endUs").toLong()) },
                muted = args["muted"] == true,
                tone = toneOf(args),
                overlay = args["overlay"] as? String,
                geometry = number("cropCenterX")?.let {
                    Geometry(
                        centerX = it.toDouble(),
                        centerY = need("cropCenterY"),
                        width = need("cropWidth"),
                        height = need("cropHeight"),
                        angle = need("cropAngle"),
                        quarterTurns = need("quarterTurns").toInt(),
                        mirrored = args["mirrored"] == true,
                    )
                },
                frameRate = number("frameRate")?.toDouble(),
                moving = movingOf(args),
                movingOffsetUs = number("movingOffsetUs")?.toLong() ?: 0L,
                overlayAbove = args["overlayAbove"] as? String,
                picture = args["picture"] as? String,
            )
        }

        private fun movingOf(args: Map<*, *>): List<Moving> {
            fun refused() = CaptureException.failed("compress: malformed moving")
            val list = (args["moving"] ?: return emptyList()) as? List<*> ?: throw refused()
            return list.map { entry ->
                val fields = entry as? Map<*, *> ?: throw refused()
                fun need(key: String) = (fields[key] as? Number)?.toDouble() ?: throw refused()
                Moving(
                    path = fields["path"] as? String ?: throw refused(),
                    centerX = need("centerX"),
                    centerY = need("centerY"),
                    width = need("width"),
                    height = need("height"),
                    angle = need("angle"),
                    mirrored = fields["mirrored"] == true,
                )
            }
        }

        // Anything but the documented form is refused: a video that lost its
        // colours on the way would look like the edit was wrong.
        private fun toneOf(args: Map<*, *>): VideoTone? {
            val values = args["tone"] ?: return null
            return try {
                VideoTone(values as DoubleArray, args["toneCurves"] as ByteArray?)
            } catch (error: IllegalArgumentException) {
                throw CaptureException.failed("compress: ${error.message}")
            } catch (error: ClassCastException) {
                throw CaptureException.failed("compress: ${error.message}")
            }
        }
    }
}
