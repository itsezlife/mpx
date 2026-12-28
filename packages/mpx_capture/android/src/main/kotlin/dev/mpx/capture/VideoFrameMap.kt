package dev.mpx.capture

import kotlin.math.cos
import kotlin.math.max
import kotlin.math.sin

/**
 * Where the pixels of an upright source frame land in the output, for one
 * [VideoEdit.Geometry]: turned by the free angle about the kept rectangle's
 * centre, cut to it, mirrored, turned by quarters and scaled.
 *
 * One matrix for all of it, instead of a chain of stock crops and rotations:
 * a stock rotation by a free angle grows the frame, so the crop after it
 * would have to be stated in the grown frame, rounded to its whole pixels.
 */
internal class VideoFrameMap(
    val sourceWidth: Int,
    val sourceHeight: Int,
    geometry: VideoEdit.Geometry,
    val outputWidth: Int,
    val outputHeight: Int,
) {
    /**
     * The map between normalized device coordinates (-1 to 1, y up) of the
     * source and of the output, 4 x 4, by columns.
     */
    val matrix: FloatArray

    /** How many source pixels lie across one output pixel. */
    val reduction: Double

    init {
        val turned = geometry.quarterTurns % 2 != 0
        val shownWidth = if (turned) geometry.height else geometry.width
        val shownHeight = if (turned) geometry.width else geometry.height
        reduction = max(shownWidth / outputWidth, shownHeight / outputHeight)

        // In pixels, y down, so a positive turn is clockwise.
        val angle = Math.toRadians(geometry.angle)
        val flip = if (geometry.mirrored) -1.0 else 1.0
        val ax = flip * cos(angle)
        val bx = -flip * sin(angle)
        val ay = sin(angle)
        val by = cos(angle)
        // A quarter turn takes (x, y) to (-y, x). By hand, not by a sine:
        // the edges of an unturned crop must stay exactly on the output's.
        val (xRow, yRow) = when (Math.floorMod(geometry.quarterTurns, 4)) {
            1 -> doubleArrayOf(-ay, -by) to doubleArrayOf(ax, bx)
            2 -> doubleArrayOf(-ax, -bx) to doubleArrayOf(-ay, -by)
            3 -> doubleArrayOf(ay, by) to doubleArrayOf(-ax, -bx)
            else -> doubleArrayOf(ax, bx) to doubleArrayOf(ay, by)
        }

        // The source's centre from the kept one, which lands in the middle.
        val dx = sourceWidth / 2.0 - geometry.centerX
        val dy = sourceHeight / 2.0 - geometry.centerY
        matrix = floatArrayOf(
            (xRow[0] * sourceWidth / shownWidth).toFloat(),
            (-yRow[0] * sourceWidth / shownHeight).toFloat(),
            0f, 0f,
            (-xRow[1] * sourceHeight / shownWidth).toFloat(),
            (yRow[1] * sourceHeight / shownHeight).toFloat(),
            0f, 0f,
            0f, 0f, 1f, 0f,
            (2 * (xRow[0] * dx + xRow[1] * dy) / shownWidth).toFloat(),
            (-2 * (yRow[0] * dx + yRow[1] * dy) / shownHeight).toFloat(),
            0f, 1f,
        )
    }
}
