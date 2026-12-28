package dev.mpx.core

import android.opengl.GLES20
import java.nio.ByteBuffer

/**
 * The frames of a [FrameLoopFile] as 2D textures, for the thread of one
 * context. It holds the same few textures whatever the length of the loop.
 */
class FrameLoopTexture(private val file: FrameLoopFile) {
    val width: Int get() = file.width
    val height: Int get() = file.height

    // More than one, so that putting in a frame does not wait for the pass
    // that still draws the frame before it.
    private val textures = IntArray(TEXTURES)
    private val buffer = ByteBuffer.allocateDirect(width * height * 4)
    private var turn = 0
    private var shown = -1

    init {
        GLES20.glGenTextures(textures.size, textures, 0)
        for (texture in textures) {
            GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, texture)
            GLES20.glTexImage2D(
                GLES20.GL_TEXTURE_2D,
                0,
                GLES20.GL_RGBA,
                width,
                height,
                0,
                GLES20.GL_RGBA,
                GLES20.GL_UNSIGNED_BYTE,
                null,
            )
        }
    }

    /** The texture of the frame shown [timeUs] after the output began, until the next call. */
    fun at(timeUs: Long): Int {
        val index = file.timing.frameAt(timeUs)
        if (index != shown) {
            val pixels = file.read(index)
            turn = (turn + 1) % textures.size
            buffer.clear()
            buffer.put(pixels).flip()
            GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, textures[turn])
            GLES20.glTexSubImage2D(
                GLES20.GL_TEXTURE_2D,
                0,
                0,
                0,
                width,
                height,
                GLES20.GL_RGBA,
                GLES20.GL_UNSIGNED_BYTE,
                buffer,
            )
            shown = index
        }
        return textures[turn]
    }

    /** Frees the textures and closes the file. */
    fun release() {
        GLES20.glDeleteTextures(textures.size, textures, 0)
        file.close()
    }

    private companion object {
        const val TEXTURES = 3
    }
}
