package dev.mpx.capture

import android.graphics.Bitmap
import android.graphics.Matrix
import android.opengl.EGLSurface
import android.opengl.GLES20
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.exp
import kotlin.math.ln

/**
 * What a round video shows between two cameras: the last picture of the old
 * one, held in a texture and blurred, and the new one's coming over it. Beside
 * a [stage] and on its thread; its textures go with the stage's context.
 */
internal class RoundSwitchStage(private val stage: GlStage, private val side: Int) {
    private class Target(val texture: Int, val framebuffer: Int, val side: Int)

    private val explicitLod: Boolean
    private val old: Target
    private val oldSmall: Target
    private val new: Target
    private val newBlurred: Target
    private val work: Target
    private val probe: Target
    private val copyProgram: Int
    private val blurProgram: Int
    private val mixProgram: Int
    private var hasNew = false
    private var newBlurRadius = -1f

    init {
        stage.makeIdle()
        explicitLod = GLES20.glGetString(GLES20.GL_EXTENSIONS)?.contains(LOD_EXTENSION) == true
        copyProgram = stage.link(VERTEX_SHADER, COPY_SHADER)
        blurProgram = stage.link(VERTEX_SHADER, blurShader())
        mixProgram = stage.link(VERTEX_SHADER, mixShader(explicitLod))
        old = target(side)
        oldSmall = target(SMALL_SIDE)
        new = target(side)
        newBlurred = target(side / 2)
        work = target(side / 2)
        probe = target(PROBE_SIDE)
    }

    /** Keeps what [paint] paints as the old camera's last picture. */
    fun holdOld(paint: (side: Int) -> Unit) {
        into(old) { paint(side) }
        into(oldSmall) {
            GLES20.glUseProgram(copyProgram)
            bind(0, old.texture)
            sampler(copyProgram, "uTexture", 0)
            fill(copyProgram)
        }
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, oldSmall.texture)
        GLES20.glTexParameteri(
            GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR_MIPMAP_LINEAR,
        )
        GLES20.glGenerateMipmap(GLES20.GL_TEXTURE_2D)
        hasNew = false
        newBlurRadius = -1f
    }

    /** Takes what [paint] paints as the new camera's picture. */
    fun holdNew(paint: (side: Int) -> Unit) {
        into(new) { paint(side) }
        hasNew = true
        newBlurRadius = -1f
    }

    /** Draws [frame] into [target], for the file at [presentationNs]. */
    fun draw(target: EGLSurface, frame: RoundSwitchFrame, presentationNs: Long) {
        if (hasNew && frame.newBlur > 0) blurNew(minOf(frame.oldBlur, KERNEL.toFloat()))
        stage.makeCurrent(target)
        GLES20.glViewport(0, 0, side, side)
        GLES20.glUseProgram(mixProgram)
        bind(0, old.texture)
        bind(1, oldSmall.texture)
        bind(2, new.texture)
        bind(3, newBlurred.texture)
        sampler(mixProgram, "uOld", 0)
        sampler(mixProgram, "uOldSmall", 1)
        sampler(mixProgram, "uNew", 2)
        sampler(mixProgram, "uNewBlurred", 3)
        uniform(mixProgram, "uOldStep", maxOf(0f, frame.oldBlur) * STEP_SCALE / side)
        uniform(mixProgram, "uOldLod", oldLod(frame.oldBlur))
        uniform(mixProgram, "uOldBlur", (frame.oldBlur / SHARP_UNDER).coerceIn(0f, 1f))
        uniform(mixProgram, "uNewBlur", frame.newBlur)
        uniform(mixProgram, "uMix", if (hasNew) frame.mix else 0f)
        fill(mixProgram)
        stage.present(target, presentationNs)
    }

    /** What [paint] paints, as a picture of its own. */
    fun read(paint: (side: Int) -> Unit): Bitmap {
        val pixels = ByteBuffer.allocateDirect(side * side * 4).order(ByteOrder.nativeOrder())
        into(new) {
            paint(side)
            GLES20.glReadPixels(0, 0, side, side, GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, pixels)
        }
        hasNew = false
        pixels.rewind()
        val read = Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888)
        read.copyPixelsFromBuffer(pixels)
        // The rows come from the bottom up.
        val upright = Matrix().apply { postScale(1f, -1f) }
        return Bitmap.createBitmap(read, 0, 0, side, side, upright, false)
    }

    /** Whether what [paint] paints is wholly black, by a look at a few points. */
    fun isBlack(paint: (side: Int) -> Unit): Boolean {
        val pixels = ByteBuffer.allocateDirect(PROBE_SIDE * PROBE_SIDE * 4)
        into(probe) {
            paint(PROBE_SIDE)
            GLES20.glReadPixels(
                0, 0, PROBE_SIDE, PROBE_SIDE, GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, pixels,
            )
        }
        pixels.rewind()
        return RoundOpening.isBlack(ByteArray(pixels.remaining()).also(pixels::get))
    }

    private fun blurNew(radius: Float) {
        if (kotlin.math.abs(newBlurRadius - radius) < .2f) return
        newBlurRadius = radius
        val step = radius / (KERNEL * side)
        fun pass(from: Target, to: Target, x: Float, y: Float) = into(to) {
            GLES20.glUseProgram(blurProgram)
            bind(0, from.texture)
            sampler(blurProgram, "uTexture", 0)
            GLES20.glUniform2f(GLES20.glGetUniformLocation(blurProgram, "uStep"), x, y)
            fill(blurProgram)
        }
        pass(new, work, step, 0f)
        pass(work, newBlurred, 0f, step)
    }

    private fun oldLod(radius: Float): Float {
        val texels = maxOf(1f, radius) * STEP_SCALE * SMALL_SIDE / side
        val lod = minOf(8f, log2(texels)) + LOD_OFFSET
        // Without the extension the shader can only shift what is chosen for it.
        return maxOf(0f, if (explicitLod) lod else lod - log2(SMALL_SIDE / side.toFloat()))
    }

    private fun log2(value: Float) = ln(value) / ln(2f)

    private fun target(side: Int): Target {
        val names = IntArray(1)
        GLES20.glGenTextures(1, names, 0)
        val texture = names[0]
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, texture)
        GLES20.glTexImage2D(
            GLES20.GL_TEXTURE_2D, 0, GLES20.GL_RGBA, side, side, 0,
            GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, null,
        )
        for ((name, value) in listOf(
            GLES20.GL_TEXTURE_MIN_FILTER to GLES20.GL_LINEAR,
            GLES20.GL_TEXTURE_MAG_FILTER to GLES20.GL_LINEAR,
            GLES20.GL_TEXTURE_WRAP_S to GLES20.GL_CLAMP_TO_EDGE,
            GLES20.GL_TEXTURE_WRAP_T to GLES20.GL_CLAMP_TO_EDGE,
        )) {
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, name, value)
        }
        GLES20.glGenFramebuffers(1, names, 0)
        GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, names[0])
        GLES20.glFramebufferTexture2D(
            GLES20.GL_FRAMEBUFFER, GLES20.GL_COLOR_ATTACHMENT0, GLES20.GL_TEXTURE_2D, texture, 0,
        )
        val status = GLES20.glCheckFramebufferStatus(GLES20.GL_FRAMEBUFFER)
        GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, 0)
        check(status == GLES20.GL_FRAMEBUFFER_COMPLETE) { "framebuffer: $status" }
        return Target(texture, names[0], side)
    }

    private fun into(target: Target, draw: () -> Unit) {
        stage.makeIdle()
        GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, target.framebuffer)
        GLES20.glViewport(0, 0, target.side, target.side)
        try {
            draw()
        } finally {
            GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, 0)
        }
    }

    private fun bind(unit: Int, texture: Int) {
        GLES20.glActiveTexture(GLES20.GL_TEXTURE0 + unit)
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, texture)
        GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
    }

    private fun sampler(program: Int, name: String, unit: Int) =
        GLES20.glUniform1i(GLES20.glGetUniformLocation(program, name), unit)

    private fun uniform(program: Int, name: String, value: Float) =
        GLES20.glUniform1f(GLES20.glGetUniformLocation(program, name), value)

    private fun fill(program: Int) = stage.fill(
        GLES20.glGetAttribLocation(program, "aPosition"),
        GLES20.glGetAttribLocation(program, "aTexCoord"),
    )

    private companion object {
        const val LOD_EXTENSION = "GL_EXT_shader_texture_lod"
        const val SMALL_SIDE = 512
        const val PROBE_SIDE = 16
        const val KERNEL = 9
        const val SIGMA = 4.0
        const val STEP_SCALE = .625f
        const val LOD_OFFSET = 1.25f
        const val SHARP_UNDER = 2f

        const val VERTEX_SHADER = """
            attribute vec4 aPosition;
            attribute vec4 aTexCoord;
            varying vec2 vTexCoord;
            void main() {
                gl_Position = aPosition;
                vTexCoord = aTexCoord.xy;
            }
        """

        const val COPY_SHADER = """
            precision mediump float;
            varying vec2 vTexCoord;
            uniform sampler2D uTexture;
            void main() {
                gl_FragColor = texture2D(uTexture, vTexCoord);
            }
        """

        /** One way of a Gaussian blur; two neighbours are read at once, between them. */
        fun blurShader(): String {
            fun weight(i: Int) = exp(-(i * i) / (2 * SIGMA * SIGMA))
            val sum = (-KERNEL..KERNEL).sumOf(::weight)
            val reads = (1..KERNEL step 2).joinToString("\n") { first ->
                val second = first + 1
                val a = weight(first) / sum
                val b = if (second <= KERNEL) weight(second) / sum else 0.0
                val at = (first * a + second * b) / (a + b)
                "color += (texture2D(uTexture, vTexCoord + uStep * ${number(at)}).rgb" +
                    " + texture2D(uTexture, vTexCoord - uStep * ${number(at)}).rgb) * ${number(a + b)};"
            }
            return """
                precision mediump float;
                varying vec2 vTexCoord;
                uniform sampler2D uTexture;
                uniform vec2 uStep;
                void main() {
                    vec3 color = texture2D(uTexture, vTexCoord).rgb * ${number(1 / sum)};
                    $reads
                    gl_FragColor = vec4(color, 1.0);
                }
            """
        }

        // GLSL takes no exponent of a locale, and needs the point.
        fun number(value: Double) = String.format(java.util.Locale.ROOT, "%.8f", value)

        fun mixShader(explicitLod: Boolean): String {
            val read = if (explicitLod) "texture2DLodEXT" else "texture2D"
            val extension = if (explicitLod) "#extension $LOD_EXTENSION : require\n" else ""
            return extension + """
                #ifdef GL_FRAGMENT_PRECISION_HIGH
                precision highp float;
                #else
                precision mediump float;
                #endif
                varying vec2 vTexCoord;
                uniform sampler2D uOld;
                uniform sampler2D uOldSmall;
                uniform sampler2D uNew;
                uniform sampler2D uNewBlurred;
                uniform float uOldStep;
                uniform float uOldLod;
                uniform float uOldBlur;
                uniform float uNewBlur;
                uniform float uMix;
                vec4 small(vec2 shift) {
                    return $read(uOldSmall, vTexCoord + shift, uOldLod);
                }
                vec4 oldPicture() {
                    vec2 x = vec2(uOldStep, 0.0);
                    vec2 up = vec2(uOldStep * 0.5, uOldStep * 0.8660254);
                    vec2 down = vec2(uOldStep * 0.5, -uOldStep * 0.8660254);
                    vec4 color = small(vec2(0.0)) * 0.25;
                    color += (small(x) + small(-x) + small(up) + small(-up) + small(down) + small(-down)) * 0.125;
                    return mix(texture2D(uOld, vTexCoord), color, uOldBlur);
                }
                void main() {
                    vec4 newPicture = mix(texture2D(uNew, vTexCoord), texture2D(uNewBlurred, vTexCoord), uNewBlur);
                    gl_FragColor = mix(oldPicture(), newPicture, uMix);
                }
            """
        }
    }
}
