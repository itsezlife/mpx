package dev.mpx.core

import java.io.File
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertThrows
import org.junit.Test

class VideoToneTest {
    // Each number is its own index, so a uniform tells which it was given.
    private val numbered = DoubleArray(17) { it.toDouble() }

    private fun VideoTone.uniforms() = buildMap {
        forEachUniform { name, numbers -> put(name, numbers.toList()) }
    }

    // The table of the format is with the Dart VideoTone.
    @Test
    fun everyNumberReachesItsUniform() {
        assertEquals(
            mapOf(
                "uShadows" to listOf(0f),
                "uHighlights" to listOf(1f),
                "uContrast" to listOf(2f),
                "uFade" to listOf(3f),
                "uSaturation" to listOf(4f),
                "uShadowsTint" to listOf(5f, 6f, 7f, 8f),
                "uHighlightsTint" to listOf(9f, 10f, 11f, 12f),
                "uExposure" to listOf(13f),
                "uWarmth" to listOf(14f),
                "uGrain" to listOf(15f),
                "uVignette" to listOf(16f),
                "uCurves" to listOf(0f),
            ),
            VideoTone(numbered).uniforms(),
        )
    }

    @Test
    fun theShaderDeclaresEveryUniformButGrain() {
        val declared = Regex("""^uniform (\w+) (\w+);""", RegexOption.MULTILINE)
            .findAll(File("src/main/assets/mpx/tone.frag").readText())
            .map { it.groupValues[2] to it.groupValues[1] }
            .toMap()
        val given = VideoTone(numbered).uniforms()
            .filterKeys { it != VideoTone.GRAIN }
            .mapValues { if (it.value.size == 4) "vec4" else "float" }
        val samplers = mapOf("uPicture" to "sampler2D", "uCurveTable" to "sampler2D")
        assertEquals(given + samplers, declared)
    }

    @Test
    fun changedCurvesTurnTheTableOn() {
        val table = ByteArray(256 * 2 * 4) { it.toByte() }
        val tone = VideoTone(numbered, table)
        assertEquals(listOf(1f), tone.uniforms()["uCurves"])
        assertArrayEquals(table, tone.table)
    }

    @Test
    fun untouchedHasEveryToolAtItsDefault() {
        val neutral = VideoTone.UNTOUCHED.uniforms()
        val ones = setOf("uShadows", "uHighlights", "uContrast", "uSaturation")
        for ((name, numbers) in neutral) {
            val expected = if (name in ones) 1f else 0f
            assertEquals(name, List(numbers.size) { expected }, numbers)
        }
    }

    // Half a format would draw colours nobody chose.
    @Test
    fun refusesAnotherLength() {
        assertThrows(IllegalArgumentException::class.java) { VideoTone(DoubleArray(16)) }
        assertThrows(IllegalArgumentException::class.java) { VideoTone(numbered, ByteArray(1024)) }
    }

    @Test
    fun isEqualByWhatItHolds() {
        val table = ByteArray(256 * 2 * 4)
        assertEquals(VideoTone(numbered, table), VideoTone(numbered.copyOf(), table.copyOf()))
        assertNotEquals(VideoTone(numbered), VideoTone(numbered, table))
    }
}
