package dev.mpx.core

import android.content.Context
import android.opengl.GLES20

/** One program of two shaders in `assets/mpx`, on the thread of the context it was made on. */
internal class GlesProgram(context: Context, private val name: String) {
    private val id: Int
    private val locations = HashMap<String, Int>()

    init {
        fun text(kind: String) =
            context.assets.open("mpx/$name.$kind").bufferedReader().use { it.readText() }
        id = link(text("vert"), text("frag"))
    }

    fun use() = GLES20.glUseProgram(id)

    fun attribute(name: String): Int = GLES20.glGetAttribLocation(id, name)

    /** -1 for one the program does not have, which OpenGL ignores. */
    fun uniform(name: String): Int =
        locations.getOrPut(name) { GLES20.glGetUniformLocation(id, name) }

    /** Reads the 2D [texture] through [unit] as the sampler [sampler]. */
    fun sample(unit: Int, sampler: String, texture: Int) {
        GLES20.glActiveTexture(GLES20.GL_TEXTURE0 + unit)
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, texture)
        // Every texture's sampling is set here: one straight from its making
        // reads as black until it is.
        for ((key, value) in SAMPLING) {
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, key, value)
        }
        GLES20.glUniform1i(uniform(sampler), unit)
    }

    fun release() = GLES20.glDeleteProgram(id)

    /** Fails when OpenGL reports an error of what was done until now. */
    fun check(what: String) {
        val error = GLES20.glGetError()
        check(error == GLES20.GL_NO_ERROR) { "$name $what: OpenGL error 0x${error.toString(16)}" }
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
            check(done[0] != 0) { "$name shader: ${GLES20.glGetShaderInfoLog(shader)}" }
            GLES20.glAttachShader(program, shader)
            shader
        }
        GLES20.glLinkProgram(program)
        // They go with the program.
        shaders.forEach(GLES20::glDeleteShader)
        val done = IntArray(1)
        GLES20.glGetProgramiv(program, GLES20.GL_LINK_STATUS, done, 0)
        check(done[0] != 0) { "$name program: ${GLES20.glGetProgramInfoLog(program)}" }
        return program
    }

    private companion object {
        val SAMPLING = listOf(
            GLES20.GL_TEXTURE_MIN_FILTER to GLES20.GL_LINEAR,
            GLES20.GL_TEXTURE_MAG_FILTER to GLES20.GL_LINEAR,
            GLES20.GL_TEXTURE_WRAP_S to GLES20.GL_CLAMP_TO_EDGE,
            GLES20.GL_TEXTURE_WRAP_T to GLES20.GL_CLAMP_TO_EDGE,
        )
    }
}
