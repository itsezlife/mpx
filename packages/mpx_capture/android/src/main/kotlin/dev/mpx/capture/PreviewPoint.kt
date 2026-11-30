package dev.mpx.capture

/** Points of a camera preview as it is shown, back on its frames. */
internal object PreviewPoint {
    /**
     * The point (0 to 1 from the top left) of the frame drawn under ([x],
     * [y]) of a preview that shows it turned [quarterTurns] clockwise and
     * then, with [mirrored], flipped across.
     */
    fun toFrame(x: Double, y: Double, quarterTurns: Int, mirrored: Boolean): Pair<Double, Double> {
        val u = if (mirrored) 1 - x else x
        return when (Math.floorMod(quarterTurns, 4)) {
            1 -> y to 1 - u
            2 -> 1 - u to 1 - y
            3 -> 1 - y to u
            else -> u to y
        }
    }
}
