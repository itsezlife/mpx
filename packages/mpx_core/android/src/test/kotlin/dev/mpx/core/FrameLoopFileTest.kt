package dev.mpx.core

import java.io.File
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

// The files and the table are the Dart side's: frame_loop_test.dart and
// frame_loop_cases_test.dart keep them equal to what FrameLoop says.
class FrameLoopFileTest {
    private val folder = File("../test/edit/frame_loops")

    private fun open(name: String) = FrameLoopFile(File(folder, name).path)

    @Test
    fun showsTheFrameOfTheTable() {
        val rows = File(folder, "cases.csv").readLines().drop(1)
        assertTrue(rows.size > 100)
        for (row in rows) {
            val (period, rate, start, time, frame) = row.split(",").map { it.toLong() }
            val timing = FrameLoopTiming(period, rate)
            assertEquals(row, frame.toInt(), timing.frameAt(time - start))
        }
    }

    // The formula is FrameLoopSample.pixelAt's.
    private fun pixels(width: Int, height: Int, i: Int): ByteArray {
        val quarter = height / 4
        val bytes = (0 until height).flatMap { y ->
            (0 until width).flatMap { x ->
                when {
                    y < quarter -> listOf(0, 0, 0, 0)
                    y < quarter * 2 -> listOf(
                        37 * x + 91 * y + 53 * i,
                        17 * x + 5 * y + 29 * i,
                        x * y + i,
                        255,
                    )
                    else -> listOf(100, 8 * i % 256 * 128 / 255, 0, 128)
                }
            }
        }
        return ByteArray(bytes.size) { bytes[it].toByte() }
    }

    @Test
    fun readsEveryPixel() {
        val sizes = mapOf("even" to (48 to 32), "odd" to (33 to 20), "single" to (1 to 1))
        val counts = mapOf("even" to 10L, "odd" to 7L, "single" to 1L)
        for ((name, size) in sizes) {
            val file = open("$name.mpxf")
            try {
                val (width, height) = size
                assertEquals(name, size, file.width to file.height)
                assertEquals(name, counts[name], file.timing.count)
                // Backwards, as a loop that begins again jumps.
                for (i in file.timing.count.toInt() - 1 downTo 0) {
                    assertArrayEquals("$name $i", pixels(width, height, i), file.read(i))
                }
            } finally {
                file.close()
            }
        }
    }

    @Test
    fun refusesWhatIsDamaged() {
        val head = listOf("empty", "other_mark", "other_form", "no_head", "cut_off", "place_outside")
        for (name in head) {
            assertThrows(name, FrameLoopException::class.java) { open("$name.mpxf") }
        }
        for (name in listOf("short_block", "long_block")) {
            val file = open("$name.mpxf")
            try {
                file.read(0)
                assertThrows(name, FrameLoopException::class.java) { file.read(1) }
            } finally {
                file.close()
            }
        }
    }

    @Test
    fun aFileThatIsGoneIsNoLoop() {
        assertThrows(java.io.IOException::class.java) { open("none.mpxf") }
    }

    @Test
    fun samplesEveryPixelOfAReduction() {
        val taps = listOf(0.2f, 1f, 1.005f, 1.5f, 4f, 40f).map(LayerProgram::taps)
        assertEquals(listOf(1f, 1f, 1f, 2f, 4f, 16f), taps)
    }
}
