package dev.mpx.cues

import dev.mpx.cues.MpxHapticTier.predefined
import dev.mpx.cues.MpxHapticTier.primitives
import dev.mpx.cues.MpxHapticTier.pulse
import dev.mpx.cues.MpxHapticTier.waveform
import org.junit.Assert.assertEquals
import org.junit.Test

private class FakeMotor(
    private val tiers: Set<MpxHapticTier>,
    private val known: Set<String> = setOf("click", "tick"),
    override val isOn: Boolean = true,
) : MpxHapticMotor {
    val calls = ArrayList<String>()

    override fun has(primitives: List<String>) = known.containsAll(primitives)

    override fun has(tier: MpxHapticTier) = tier in tiers

    override fun touch(primitives: List<MpxHapticTouch>) {
        calls += primitives.joinToString { "${it.primitive} ${it.scale} after ${it.after}" }
    }

    override fun predefined(effect: String) {
        calls += "predefined $effect"
    }

    override fun waveform(timings: LongArray, amplitudes: IntArray) {
        calls += "waveform ${timings.toList()} ${amplitudes.toList()}"
    }

    override fun pulse(milliseconds: Long) {
        calls += "pulse $milliseconds"
    }
}

class MpxHapticsTest {
    private val figure = MpxHapticFigure(
        primitives = listOf(MpxHapticTouch("click", .7f, 0), MpxHapticTouch("tick", 1f, 65)),
        predefined = "doubleClick",
        timings = listOf(14, 65, 14),
        amplitudes = listOf(175, 0, 255),
        pulse = 65,
    )

    private val played = mapOf(
        primitives to "click 0.7 after 0, tick 1.0 after 65",
        predefined to "predefined doubleClick",
        waveform to "waveform [14, 65, 14] [175, 0, 255]",
        pulse to "pulse 65",
    )

    private fun play(
        motor: FakeMotor,
        figure: MpxHapticFigure = this.figure,
        highest: MpxHapticTier = primitives,
    ): List<String> {
        MpxHaptics(motor).play(figure, highest)
        return motor.calls
    }

    private fun from(tier: MpxHapticTier) = MpxHapticTier.entries.filter { it >= tier }.toSet()

    @Test
    fun aDevicePlaysTheBestTierItHas() {
        for (tier in MpxHapticTier.entries) {
            assertEquals(listOf(played[tier]), play(FakeMotor(from(tier))))
        }
    }

    @Test
    fun aLowerTierCanBeForcedOnADeviceThatHasThemAll() {
        for (tier in MpxHapticTier.entries) {
            assertEquals(listOf(played[tier]), play(FakeMotor(from(primitives)), highest = tier))
        }
    }

    @Test
    fun onePrimitiveTheDeviceLacksLeavesTheTier() {
        val motor = FakeMotor(from(primitives), known = setOf("click"))
        assertEquals(listOf(played[predefined]), play(motor))
    }

    @Test
    fun aTierWithoutAFigureIsPassedOver() {
        val figure = MpxHapticFigure(timings = listOf(1), amplitudes = listOf(65))
        assertEquals(listOf("waveform [1] [65]"), play(FakeMotor(from(primitives)), figure))
        assertEquals(emptyList<String>(), play(FakeMotor(from(pulse)), figure))
    }

    @Test
    fun nothingTremblesWithTouchFeedbackOffOrWithoutAMotor() {
        assertEquals(emptyList<String>(), play(FakeMotor(from(primitives), isOn = false)))
    }
}
