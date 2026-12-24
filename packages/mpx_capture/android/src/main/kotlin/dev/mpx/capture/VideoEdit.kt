package dev.mpx.capture

/** The edit keys of the transcode plan (the format is with the Dart `TranscodePlanEncoder`). */
data class VideoEdit(
    /** The part of the source that plays, in microseconds, end exclusive. */
    val range: Range? = null,
    val muted: Boolean = false,
    /** Path of the image laid over the whole upright frame. */
    val overlay: String? = null,
    val geometry: Geometry? = null,
    /** The most frames a second. */
    val frameRate: Double? = null,
) {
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
            )
        }
    }
}
