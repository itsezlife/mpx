package dev.mpx.core

import android.content.Context
import android.opengl.GLES20
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Draws premultiplied pictures, each under any turn and scale, over a frame
 * (`assets/mpx/layer.frag`). As [ToneProgram], it knows OpenGL ES 2 only, and
 * every call is on the thread of the context it was made on.
 */
class LayerProgram(context: Context) {
    /** Where a picture lands, in the numbers the program takes. */
    class Place(
        /**
         * The corners of a triangle strip: the place on the output from -1 to
         * 1, y up, then the one in the picture from 0 to 1.
         */
        val corners: FloatArray,
        /** The picture as drawn, in output pixels. */
        val width: Float,
        val height: Float,
        /**
         * How far the place in the picture moves over one output pixel, to
         * the right and then down.
         */
        val step: FloatArray,
        /** Pixels of the picture under one output pixel. */
        val reduction: Float,
    )

    private val program = GlesProgram(context, "layer")
    private val corner = program.attribute("aCorner")
    private val corners = ByteBuffer.allocateDirect(16 * 4)
        .order(ByteOrder.nativeOrder())
        .asFloatBuffer()

    /** Draws [frame], a whole output of [width] by [height], over the bound framebuffer. */
    fun begin(frame: Int, width: Int, height: Int) {
        program.use()
        GLES20.glDisable(GLES20.GL_BLEND)
        // Its rows go up, as the output's do.
        val whole = floatArrayOf(-1f, -1f, 0f, 0f, 1f, -1f, 1f, 0f, -1f, 1f, 0f, 1f, 1f, 1f, 1f, 1f)
        picture(frame, Place(whole, width.toFloat(), height.toFloat(), FloatArray(4), 1f))
        GLES20.glEnable(GLES20.GL_BLEND)
        GLES20.glBlendFunc(GLES20.GL_ONE, GLES20.GL_ONE_MINUS_SRC_ALPHA)
    }

    /** Blends the 2D [texture] at [place] over what is drawn since [begin]. */
    fun draw(texture: Int, place: Place) = picture(texture, place)

    /** Ends what [begin] began. */
    fun end() {
        // As the next program in the context expects it.
        GLES20.glDisable(GLES20.GL_BLEND)
        program.check("draw")
    }

    /** Frees what it holds in the context. */
    fun release() = program.release()

    private fun picture(texture: Int, place: Place) {
        program.sample(0, "uPicture", texture)
        GLES20.glUniform2f(program.uniform("uSize"), place.width, place.height)
        GLES20.glUniform4fv(program.uniform("uStep"), 1, place.step, 0)
        GLES20.glUniform1f(program.uniform("uTaps"), taps(place.reduction))
        corners.clear()
        corners.put(place.corners).flip()
        GLES20.glBindBuffer(GLES20.GL_ARRAY_BUFFER, 0)
        GLES20.glVertexAttribPointer(corner, 4, GLES20.GL_FLOAT, false, 0, corners)
        GLES20.glEnableVertexAttribArray(corner)
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
        GLES20.glDisableVertexAttribArray(corner)
    }

    companion object {
        // Past it a deep reduction skips pixels.
        private const val MAX_TAPS = 16f

        /** Samples across an output pixel with [reduction] pixels under it: one for each. */
        internal fun taps(reduction: Float): Float =
            kotlin.math.ceil(reduction - 0.01f).coerceIn(1f, MAX_TAPS)
    }
}
