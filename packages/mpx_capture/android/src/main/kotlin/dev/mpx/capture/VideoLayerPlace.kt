package dev.mpx.capture

import dev.mpx.core.LayerProgram
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.sin

/** Where a picture over the source lands on the output of a [VideoFrameMap]. */
internal object VideoLayerPlace {
    /** The place of a loop whose frames have [width] by [height] pixels. */
    fun of(
        moving: VideoEdit.Moving,
        map: VideoFrameMap,
        width: Int,
        height: Int,
    ): LayerProgram.Place {
        val angle = Math.toRadians(moving.angle)
        val across = if (moving.mirrored) -moving.width else moving.width
        // Scaled, mirrored, turned clockwise (y is down), put at its middle.
        return place(map, width, height) { u, v ->
            val x = (u - 0.5) * across
            val y = (v - 0.5) * moving.height
            Point(
                moving.centerX + x * cos(angle) - y * sin(angle),
                moving.centerY + x * sin(angle) + y * cos(angle),
            )
        }
    }

    /** The place of an image of [width] by [height] over the whole source. */
    fun whole(map: VideoFrameMap, width: Int, height: Int): LayerProgram.Place =
        place(map, width, height) { u, v -> Point(u * map.sourceWidth, v * map.sourceHeight) }

    private class Point(val x: Double, val y: Double) {
        operator fun minus(other: Point) = Point(x - other.x, y - other.y)
        val length get() = hypot(x, y)
    }

    // [toSource] takes a place in the picture, from 0 to 1, y down.
    private fun place(
        map: VideoFrameMap,
        width: Int,
        height: Int,
        toSource: (Double, Double) -> Point,
    ): LayerProgram.Place {
        fun land(u: Double, v: Double) = map.land(toSource(u, v))
        // The map is affine, so three points tell all of it.
        val origin = land(0.0, 0.0)
        val right = land(1.0, 0.0) - origin
        val down = land(0.0, 1.0) - origin
        val area = right.x * down.y - right.y * down.x
        // A pixel past the picture on every side, for its edge to fade in.
        val marginX = 1 / right.length
        val marginY = 1 / down.length
        val corners = FloatArray(16)
        for (i in 0 until 4) {
            val u = if (i % 2 == 0) -marginX else 1 + marginX
            val v = if (i < 2) -marginY else 1 + marginY
            val x = origin.x + u * right.x + v * down.x
            val y = origin.y + u * right.y + v * down.y
            corners[i * 4] = (x / map.outputWidth * 2 - 1).toFloat()
            corners[i * 4 + 1] = (1 - y / map.outputHeight * 2).toFloat()
            corners[i * 4 + 2] = u.toFloat()
            corners[i * 4 + 3] = v.toFloat()
        }
        return LayerProgram.Place(
            corners = corners,
            width = right.length.toFloat(),
            height = down.length.toFloat(),
            step = floatArrayOf(
                (down.y / area).toFloat(),
                (-right.y / area).toFloat(),
                (-down.x / area).toFloat(),
                (right.x / area).toFloat(),
            ),
            reduction = max(width / right.length, height / down.length).toFloat(),
        )
    }

    // A source pixel to an output one, y down, through the map's device
    // coordinates.
    private fun VideoFrameMap.land(at: Point): Point {
        val u = at.x / sourceWidth * 2 - 1
        val v = 1 - at.y / sourceHeight * 2
        return Point(
            (matrix[0] * u + matrix[4] * v + matrix[12] + 1) / 2 * outputWidth,
            (1 - (matrix[1] * u + matrix[5] * v + matrix[13])) / 2 * outputHeight,
        )
    }
}
