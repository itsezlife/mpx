package dev.mpx.core

import android.content.Context
import android.opengl.GLES20
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Draws a frame with its colours changed by a [VideoTone]: the one program
 * behind the export and the player (`assets/mpx/tone.frag`).
 *
 * It knows OpenGL ES 2 and nothing of a media library, so this package needs
 * none; whoever runs a chain wraps it in that chain's own effect. Every call
 * is on the thread of one context, the one it was made on.
 */
class ToneProgram(context: Context) {
    private val program = GlesProgram(context, "tone")
    private val place = program.attribute("aPlace")
    private val table: Int
    private val corners = floats(-1f, -1f, 1f, -1f, -1f, 1f, 1f, 1f)
    private var uploaded: ByteArray? = null

    init {
        val names = IntArray(1)
        GLES20.glGenTextures(1, names, 0)
        table = names[0]
        // A sampler needs a texture with pixels, also one that is not read.
        upload(null)
        program.check("prepare")
    }

    /** Draws the 2D [texture], a whole frame, over the whole of the bound framebuffer. */
    fun draw(texture: Int, tone: VideoTone) {
        program.use()
        tone.table?.let { if (!it.contentEquals(uploaded)) upload(it) }
        program.sample(0, "uPicture", texture)
        program.sample(1, "uCurveTable", table)
        tone.forEachUniform { name, numbers ->
            // None for grain, which no video has.
            val location = program.uniform(name)
            when (numbers.size) {
                1 -> GLES20.glUniform1fv(location, 1, numbers, 0)
                else -> GLES20.glUniform4fv(location, 1, numbers, 0)
            }
        }
        GLES20.glBindBuffer(GLES20.GL_ARRAY_BUFFER, 0)
        GLES20.glVertexAttribPointer(place, 2, GLES20.GL_FLOAT, false, 0, corners)
        GLES20.glEnableVertexAttribArray(place)
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
        // Left on, the next program in the context would read these corners.
        GLES20.glDisableVertexAttribArray(place)
        program.check("draw")
    }

    /** Frees what it holds in the context. */
    fun release() {
        program.release()
        GLES20.glDeleteTextures(1, intArrayOf(table), 0)
    }

    // Again only when the curves are others: a slider beside them moves far
    // more often, and each of its values brings the same curves in a new array.
    private fun upload(pixels: ByteArray?) {
        val size = VideoTone.CURVES_WIDTH * VideoTone.CURVES_HEIGHT * 4
        val buffer = ByteBuffer.allocateDirect(size)
        pixels?.let(buffer::put)
        buffer.position(0)
        GLES20.glActiveTexture(GLES20.GL_TEXTURE1)
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, table)
        GLES20.glTexImage2D(
            GLES20.GL_TEXTURE_2D,
            0,
            GLES20.GL_RGBA,
            VideoTone.CURVES_WIDTH,
            VideoTone.CURVES_HEIGHT,
            0,
            GLES20.GL_RGBA,
            GLES20.GL_UNSIGNED_BYTE,
            buffer,
        )
        uploaded = pixels
    }

    private companion object {
        fun floats(vararg values: Float) =
            ByteBuffer.allocateDirect(values.size * 4)
                .order(ByteOrder.nativeOrder())
                .asFloatBuffer()
                .apply { put(values).position(0) }
    }
}
