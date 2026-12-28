package dev.mpx.segmentation

import java.nio.FloatBuffer
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertThrows
import org.junit.Test

class SubjectMaskTest {
    @Test
    fun `confidence becomes bytes, kept in range`() {
        val confidence = FloatBuffer.wrap(floatArrayOf(0f, 0.5f, 1f, 1.2f, -0.1f))
        val expected = byteArrayOf(0, 128.toByte(), 255.toByte(), 255.toByte(), 0)

        assertArrayEquals(expected, SubjectMask.coverage(confidence, 5))
        // Read from the start again, wherever the buffer was left.
        confidence.position(3)
        assertArrayEquals(expected, SubjectMask.coverage(confidence, 5))
    }

    @Test
    fun `a mask of another size is refused`() {
        assertThrows(IllegalArgumentException::class.java) {
            SubjectMask.coverage(FloatBuffer.allocate(3), 4)
        }
    }
}
