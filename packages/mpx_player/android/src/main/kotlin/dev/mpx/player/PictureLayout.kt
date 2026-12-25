package dev.mpx.player

/** Where a video's picture comes to lie: on the player's surface, and as Dart is told of it. */
internal data class PictureLayout(
    /** The size to give the surface. */
    val surfaceWidth: Int,
    val surfaceHeight: Int,
    /** The picture's size in the texture. */
    val width: Int,
    val height: Int,
    /** Right angles clockwise left for Dart to turn the texture by. */
    val quarterTurns: Int,
) {
    companion object {
        /**
         * The layout of a track of [width] by [height] stored pixels, turned
         * by [rotationDegrees] to be upright.
         *
         * A decoder draws the stored pixels and leaves the turn to a
         * transform. The copying producer below API 29 applies it
         * ([producerTurns]); the zero-copy one (an image reader) ignores it,
         * and Dart turns the picture. An effect chain ([drawnUpright]) draws
         * the frame itself, turned already, so its surface is upright too.
         */
        fun of(
            width: Int,
            height: Int,
            rotationDegrees: Int,
            producerTurns: Boolean,
            drawnUpright: Boolean,
        ): PictureLayout {
            val turns = Math.floorMod(rotationDegrees / 90, 4)
            val odd = turns % 2 != 0
            val upright = if (odd) height to width else width to height
            val stored = width to height
            val surface = if (drawnUpright) upright else stored
            val isTurned = drawnUpright || producerTurns
            val picture = if (isTurned) upright else stored
            return PictureLayout(
                surface.first,
                surface.second,
                picture.first,
                picture.second,
                if (isTurned) 0 else turns,
            )
        }
    }
}
