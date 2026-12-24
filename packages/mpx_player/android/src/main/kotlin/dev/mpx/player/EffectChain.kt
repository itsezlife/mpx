package dev.mpx.player

import android.content.Context
import android.view.Surface
import androidx.media3.common.C
import androidx.media3.common.VideoFrameProcessingException
import androidx.media3.common.util.Size
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.BaseGlShaderProgram
import androidx.media3.effect.GlEffect
import androidx.media3.effect.GlShaderProgram
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.Renderer
import dev.mpx.core.ToneProgram
import dev.mpx.core.VideoTone

/**
 * The colour changes a player draws into its frames.
 *
 * Its one effect is given to the player once, before the first frame, and
 * reads [tone] on every frame. A second `setVideoEffects` in the middle of
 * playback draws one more frame and then none, so the list never changes.
 *
 * The player it is on needs the renderers of `MpxRenderersFactory(chain)`,
 * and its surface only through [show].
 */
@UnstableApi
internal class EffectChain(@Volatile var tone: VideoTone?) {
    /** The frames in the chain. The playback thread's. */
    val times = FrameTimes()

    /**
     * Calls [shown] with the media time of each frame on its way to the
     * surface, and with the moment it gets there, by [System.nanoTime]. On the
     * playback thread.
     */
    fun follow(player: ExoPlayer, shown: (timeUs: Long, atNs: Long) -> Unit) =
        player.setVideoFrameMetadataListener { chainUs, releaseNs, _, _ ->
            val atNs = if (releaseNs == C.TIME_UNSET) System.nanoTime() else releaseNs
            times.mediaUsOf(chainUs)?.let { shown(it, atNs) }
        }

    /** Puts the effect into [player], which has not been prepared yet. */
    fun install(player: ExoPlayer) =
        player.setVideoEffects(listOf(ToneEffect { tone ?: VideoTone.UNTOUCHED }))

    /**
     * Draws into [surface], which is [width] by [height].
     *
     * The size goes to the renderer in a message of its own: a bare [Surface]
     * tells the player none, and the chain draws nothing until it has one, with
     * no error. It is needed again after every new surface. It comes second,
     * because the renderer fails when it has no surface for the size yet.
     */
    fun show(player: ExoPlayer, surface: Surface, width: Int, height: Int) {
        player.setVideoSurface(surface)
        for (index in 0 until player.rendererCount) {
            if (player.getRendererType(index) != C.TRACK_TYPE_VIDEO) continue
            player.createMessage(player.getRenderer(index))
                .setType(Renderer.MSG_SET_VIDEO_OUTPUT_RESOLUTION)
                .setPayload(Size(width, height))
                .send()
        }
    }
}

@UnstableApi
private class ToneEffect(private val tone: () -> VideoTone) : GlEffect {
    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram =
        object : BaseGlShaderProgram(useHdr, /* texturePoolCapacity= */ 1) {
            private val program = drawing { ToneProgram(context) }

            override fun configure(inputWidth: Int, inputHeight: Int) =
                Size(inputWidth, inputHeight)

            override fun drawFrame(inputTexId: Int, presentationTimeUs: Long) =
                drawing { program.draw(inputTexId, tone()) }

            override fun release() {
                super.release()
                program.release()
            }
        }

    // Media3 takes only its own exceptions for a failure of the frame.
    private fun <T> drawing(run: () -> T): T = try {
        run()
    } catch (error: IllegalStateException) {
        throw VideoFrameProcessingException(error)
    }
}
