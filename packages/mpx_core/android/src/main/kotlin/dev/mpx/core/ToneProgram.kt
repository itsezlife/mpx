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
    private val program: Int
    private val table: Int
    private val place: Int
    private val locations = HashMap<String, Int>()
    private val corners = floats(-1f, -1f, 1f, -1f, -1f, 1f, 1f, 1f)
    private var uploaded: ByteArray? = null

    init {
        fun text(name: String) =
            context.assets.open("mpx/$name").bufferedReader().use { it.readText() }
        program = link(text("tone.vert"), text("tone.frag"))
        place = GLES20.glGetAttribLocation(program, "aPlace")
        val names = IntArray(1)
        GLES20.glGenTextures(1, names, 0)
        table = names[0]
        // A sampler needs a texture with pixels, also one that is not read.
        upload(null)
        check("prepare")
    }

    /** Draws the 2D [texture], a whole frame, over the whole of the bound framebuffer. */
    fun draw(texture: Int, tone: VideoTone) {
        GLES20.glUseProgram(program)
        tone.table?.let { if (!it.contentEquals(uploaded)) upload(it) }
        sample(0, "uPicture", texture)
        sample(1, "uCurveTable", table)
        tone.forEachUniform { name, numbers ->
            // -1 for grain, which no video has; OpenGL ignores it.
            val location = location(name)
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
        check("draw")
    }

    /** Frees what it holds in the context. */
    fun release() {
        GLES20.glDeleteProgram(program)
        GLES20.glDeleteTextures(1, intArrayOf(table), 0)
    }

    private fun location(name: String) =
        locations.getOrPut(name) { GLES20.glGetUniformLocation(program, name) }

    // Every texture's sampling is set here: one straight from its making
    // reads as black until it is.
    private fun sample(unit: Int, name: String, texture: Int) {
        GLES20.glActiveTexture(GLES20.GL_TEXTURE0 + unit)
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, texture)
        for ((key, value) in SAMPLING) {
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, key, value)
        }
        GLES20.glUniform1i(location(name), unit)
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

    private fun link(vertex: String, fragment: String): Int {
        val program = GLES20.glCreateProgram()
        val shaders = listOf(
            GLES20.GL_VERTEX_SHADER to vertex,
            GLES20.GL_FRAGMENT_SHADER to fragment,
        ).map { (kind, text) ->
            val shader = GLES20.glCreateShader(kind)
            GLES20.glShaderSource(shader, text)
            GLES20.glCompileShader(shader)
            val done = IntArray(1)
            GLES20.glGetShaderiv(shader, GLES20.GL_COMPILE_STATUS, done, 0)
            check(done[0] != 0) { "tone shader: ${GLES20.glGetShaderInfoLog(shader)}" }
            GLES20.glAttachShader(program, shader)
            shader
        }
        GLES20.glLinkProgram(program)
        // They go with the program.
        shaders.forEach(GLES20::glDeleteShader)
        val done = IntArray(1)
        GLES20.glGetProgramiv(program, GLES20.GL_LINK_STATUS, done, 0)
        check(done[0] != 0) { "tone program: ${GLES20.glGetProgramInfoLog(program)}" }
        return program
    }

    private fun check(what: String) {
        val error = GLES20.glGetError()
        check(error == GLES20.GL_NO_ERROR) { "tone $what: OpenGL error 0x${error.toString(16)}" }
    }

    private companion object {
        val SAMPLING = listOf(
            GLES20.GL_TEXTURE_MIN_FILTER to GLES20.GL_LINEAR,
            GLES20.GL_TEXTURE_MAG_FILTER to GLES20.GL_LINEAR,
            GLES20.GL_TEXTURE_WRAP_S to GLES20.GL_CLAMP_TO_EDGE,
            GLES20.GL_TEXTURE_WRAP_T to GLES20.GL_CLAMP_TO_EDGE,
        )

        fun floats(vararg values: Float) =
            ByteBuffer.allocateDirect(values.size * 4)
                .order(ByteOrder.nativeOrder())
                .asFloatBuffer()
                .apply { put(values).position(0) }
    }
}
