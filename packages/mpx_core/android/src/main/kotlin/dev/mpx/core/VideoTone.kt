package dev.mpx.core

/**
 * The colour changes of a video, as the Dart `VideoTone` sends them to a
 * native chain: the format is written there. Immutable, so a chain may be
 * handed a new one from another thread while it draws. Another number of
 * [values] or of bytes in [curves] than the format has is refused.
 */
class VideoTone(values: DoubleArray, private val curves: ByteArray? = null) {
    private val numbers = FloatArray(values.size) { values[it].toFloat() }

    init {
        require(values.size == NUMBERS) { "${values.size} colour numbers, not $NUMBERS" }
        require(curves == null || curves.size == CURVE_BYTES) {
            "${curves?.size} bytes of curves, not $CURVE_BYTES"
        }
    }

    /** RGBA of the table, [CURVES_WIDTH] by [CURVES_HEIGHT]; null when no curve is changed. */
    internal val table: ByteArray? get() = curves

    /** Hands every uniform of the shader its numbers, by name. */
    internal fun forEachUniform(set: (name: String, numbers: FloatArray) -> Unit) {
        var at = 0
        for ((name, size) in UNIFORMS) {
            set(name, numbers.copyOfRange(at, at + size))
            at += size
        }
        set(CURVES_UNIFORM, floatArrayOf(if (curves == null) 0f else 1f))
    }

    override fun equals(other: Any?) =
        other is VideoTone &&
            other.numbers.contentEquals(numbers) &&
            other.curves.contentEquals(curves)

    override fun hashCode() = 31 * numbers.contentHashCode() + curves.contentHashCode()

    override fun toString() = "VideoTone(${numbers.toList()}, curves: ${curves != null})"

    companion object {
        /** Leaves every pixel as it is. */
        val UNTOUCHED = VideoTone(
            doubleArrayOf(1.0, 1.0, 1.0, 0.0, 1.0) + DoubleArray(12),
        )

        internal const val CURVES_WIDTH = 256
        internal const val CURVES_HEIGHT = 2
        internal const val CURVES_UNIFORM = "uCurves"

        /**
         * The uniforms in the order of the numbers, and how many each takes.
         * Grain has a number and no uniform: a video is drawn without it.
         */
        internal val UNIFORMS = listOf(
            "uShadows" to 1,
            "uHighlights" to 1,
            "uContrast" to 1,
            "uFade" to 1,
            "uSaturation" to 1,
            "uShadowsTint" to 4,
            "uHighlightsTint" to 4,
            "uExposure" to 1,
            "uWarmth" to 1,
            GRAIN to 1,
            "uVignette" to 1,
        )

        internal const val GRAIN = "uGrain"
        private const val NUMBERS = 17
        private const val CURVE_BYTES = CURVES_WIDTH * CURVES_HEIGHT * 4
    }
}
