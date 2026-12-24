package dev.mpx.capture

import android.os.Build
import androidx.annotation.OptIn
import androidx.media3.common.util.GlUtil
import androidx.media3.common.util.UnstableApi

/** What brings an HDR video to SDR on a device: an encoded output is SDR. */
internal enum class HdrToSdr {
    /** Media3's shader, as the player's effect chain does it. */
    SHADER,

    /** The decoder, where the shader cannot run; what the player asks of it there too. */
    DECODER,

    /** Nothing: an HDR video plays and cannot be encoded. */
    NONE;

    companion object {
        /**
         * The way on a device of [api]. [readsYuv] tells whether its shaders
         * read a decoder's frames as they are, which the shader needs.
         */
        fun of(api: Int, readsYuv: () -> Boolean): HdrToSdr = when {
            // Media3 refuses to decode HDR there.
            api < Build.VERSION_CODES.Q -> NONE
            readsYuv() -> SHADER
            // The first a decoder can be asked on.
            api >= Build.VERSION_CODES.S -> DECODER
            else -> NONE
        }

        /** This device's. Asked once: the answer takes an OpenGL context to get. */
        @get:OptIn(UnstableApi::class)
        val here: HdrToSdr by lazy {
            of(Build.VERSION.SDK_INT) { GlUtil.isYuvTargetExtensionSupported() }
        }
    }
}
