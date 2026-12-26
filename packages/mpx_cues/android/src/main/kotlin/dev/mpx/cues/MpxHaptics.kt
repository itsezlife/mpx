package dev.mpx.cues

/** The tiers by the names `AndroidHapticTier` in Dart has, the best first. */
internal enum class MpxHapticTier { primitives, predefined, waveform, pulse }

/** The motor as [MpxHaptics] drives it. */
internal interface MpxHapticMotor {
    /** Whether there is one and touch feedback is on. */
    val isOn: Boolean

    /** Whether the device has every one of these primitives. */
    fun has(primitives: List<String>): Boolean

    fun has(tier: MpxHapticTier): Boolean

    fun touch(primitives: List<MpxHapticTouch>)

    fun predefined(effect: String)

    fun waveform(timings: LongArray, amplitudes: IntArray)

    fun pulse(milliseconds: Long)
}

internal data class MpxHapticTouch(val primitive: String, val scale: Float, val after: Int)

/** What a haptic is on each tier, by the names of `AndroidHapticFigure`. */
internal class MpxHapticFigure(
    val primitives: List<MpxHapticTouch> = emptyList(),
    val predefined: String? = null,
    val timings: List<Int> = emptyList(),
    val amplitudes: List<Int> = emptyList(),
    val pulse: Long = 0,
)

/** Plays a haptic on the best tier the device has and the figure describes. */
internal class MpxHaptics(private val motor: MpxHapticMotor) {
    /** [highest] is the best tier that may be used. */
    fun play(figure: MpxHapticFigure, highest: MpxHapticTier) {
        if (!motor.isOn) return
        val tier = MpxHapticTier.entries.firstOrNull {
            it >= highest && describes(figure, it) && motor.has(it)
        }
        when (tier) {
            MpxHapticTier.primitives -> motor.touch(figure.primitives)
            MpxHapticTier.predefined -> motor.predefined(figure.predefined!!)
            MpxHapticTier.waveform ->
                motor.waveform(LongArray(figure.timings.size) { figure.timings[it].toLong() }, figure.amplitudes.toIntArray())
            MpxHapticTier.pulse -> motor.pulse(figure.pulse)
            null -> Unit
        }
    }

    private fun describes(figure: MpxHapticFigure, tier: MpxHapticTier) = when (tier) {
        MpxHapticTier.primitives ->
            figure.primitives.isNotEmpty() && motor.has(figure.primitives.map { it.primitive })
        MpxHapticTier.predefined -> figure.predefined != null
        MpxHapticTier.waveform -> figure.timings.isNotEmpty()
        MpxHapticTier.pulse -> figure.pulse > 0
    }
}
