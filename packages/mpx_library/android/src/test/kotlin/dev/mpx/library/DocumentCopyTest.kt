package dev.mpx.library

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.IOException
import java.io.InputStream

class DocumentCopyTest {
    @get:Rule
    val temp = TemporaryFolder()

    /** A source of [size] bytes that never holds them: each read makes the next chunk. */
    private class Generated(private val size: Long, private val failAt: Long = Long.MAX_VALUE) : InputStream() {
        var position = 0L
            private set
        var largestRead = 0
            private set
        var closed = false
            private set

        override fun read(): Int {
            val one = ByteArray(1)
            return if (read(one, 0, 1) < 0) -1 else one[0].toInt() and 0xff
        }

        override fun read(b: ByteArray, off: Int, len: Int): Int {
            if (position >= failAt) throw IOException("provider went away")
            if (position >= size) return -1
            val count = minOf(len.toLong(), size - position).toInt()
            for (i in 0 until count) b[off + i] = ((position + i) % 251).toByte()
            position += count
            largestRead = maxOf(largestRead, len)
            return count
        }

        override fun close() {
            closed = true
        }
    }

    @Test
    fun copiesALargeDocumentAChunkAtATime() {
        val size = 64L * 1024 * 1024
        val source = Generated(size)
        val target = DocumentCopy.target(temp.root, "clip.mp4")

        DocumentCopy.copy(source, target)

        assertEquals(size, target.length())
        assertEquals(64 * 1024, source.largestRead)
        assertTrue(source.closed)
    }

    @Test
    fun copiesTheBytesAsTheyAre() {
        val source = Generated(1000)
        val target = DocumentCopy.target(temp.root, "a.bin")

        DocumentCopy.copy(source, target, buffer = 7)

        assertArrayEquals(ByteArray(1000) { (it % 251).toByte() }, target.readBytes())
    }

    @Test
    fun aFailedCopyLeavesNoPartialFile() {
        val target = DocumentCopy.target(temp.root, "a.bin")
        try {
            DocumentCopy.copy(Generated(10_000, failAt = 4096), target, buffer = 1024)
            fail("the copy should fail")
        } catch (expected: IOException) {
        }
        assertFalse(target.exists())
    }

    @Test
    fun aTakenNameGetsACount() {
        val folder = temp.newFolder("pick")
        DocumentCopy.target(folder, "report.pdf").writeText("x")
        DocumentCopy.target(folder, "report.pdf").also { assertEquals("report (1).pdf", it.name) }.writeText("x")
        assertEquals("report (2).pdf", DocumentCopy.target(folder, "report.pdf").name)
        DocumentCopy.target(folder, "notes").writeText("x")
        assertEquals("notes (1)", DocumentCopy.target(folder, "notes").name)
    }

    @Test
    fun aNameCannotLeaveTheFolder() {
        assertEquals(".._.._etc_passwd", DocumentCopy.safeName("../../etc/passwd"))
        assertEquals("a_b", DocumentCopy.safeName("a\\b"))
        assertEquals("document", DocumentCopy.safeName(null))
        assertEquals("document", DocumentCopy.safeName(".."))
        assertEquals("document", DocumentCopy.safeName("  "))
    }
}
