package dev.mpx.capture

import android.content.Context
import android.graphics.Bitmap
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.Effect
import androidx.media3.common.GlObjectsProvider
import androidx.media3.common.GlTextureInfo
import androidx.media3.common.OverlaySettings
import androidx.media3.common.VideoFrameProcessingException
import androidx.media3.common.util.GlUtil
import androidx.media3.common.util.Size
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.BaseGlShaderProgram
import androidx.media3.effect.BitmapOverlay
import androidx.media3.effect.GlEffect
import androidx.media3.effect.GlMatrixTransformation
import androidx.media3.effect.GlShaderProgram
import androidx.media3.effect.OverlayEffect
import androidx.media3.effect.PassthroughShaderProgram
import androidx.media3.effect.Presentation
import androidx.media3.effect.StaticOverlaySettings
import dev.mpx.core.FrameLoopFile
import dev.mpx.core.FrameLoopTexture
import dev.mpx.core.LayerProgram
import dev.mpx.core.ToneProgram
import dev.mpx.core.VideoTone
import java.io.IOException

/** [VideoStep]s as Media3 runs them. It hands them upright SDR frames, in gamma space. */
@OptIn(UnstableApi::class)
internal object VideoStepEffects {
    /** Reads the overlay's file, so not for the main thread. */
    fun of(steps: List<VideoStep>): List<Effect> = steps.map { step ->
        when (step) {
            is VideoStep.Lead -> LeadEffect(step)
            is VideoStep.Tone -> ToneEffect(step.tone)
            is VideoStep.Overlay ->
                OverlayEffect(listOf(FrameOverlay(OverlayImage.load(step.path, step.width, step.height))))
            is VideoStep.Frame -> FrameTransformation(step.map)
            is VideoStep.Layers -> LayersEffect(step)
            is VideoStep.Fit -> Presentation.createForWidthAndHeight(
                step.width,
                step.height,
                Presentation.LAYOUT_SCALE_TO_FIT,
            )
        }
    }

    private class LeadEffect(private val lead: VideoStep.Lead) : GlEffect {
        override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram =
            object : PassthroughShaderProgram() {
                override fun queueInputFrame(
                    glObjectsProvider: GlObjectsProvider,
                    inputTexture: GlTextureInfo,
                    presentationTimeUs: Long,
                ) = super.queueInputFrame(
                    glObjectsProvider,
                    inputTexture,
                    lead.timeOf(presentationTimeUs),
                )
            }
    }

    private class ToneEffect(private val tone: VideoTone) : GlEffect {
        override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram =
            object : BaseGlShaderProgram(useHdr, /* texturePoolCapacity= */ 1) {
                private val program = drawing { ToneProgram(context) }

                override fun configure(inputWidth: Int, inputHeight: Int) =
                    Size(inputWidth, inputHeight)

                override fun drawFrame(inputTexId: Int, presentationTimeUs: Long) =
                    drawing { program.draw(inputTexId, tone) }

                override fun release() {
                    super.release()
                    program.release()
                }
            }
    }

    private class LayersEffect(private val step: VideoStep.Layers) : GlEffect {
        // Here and not on the first frame: a file that is no loop is told
        // before anything is encoded.
        init {
            for (moving in step.moving) FrameLoopFile(moving.path).close()
        }

        private val above = step.above?.let(OverlayImage::loadPremultiplied)

        override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram =
            drawing { LayersProgram(context, step, above, useHdr) }
    }

    private class LayersProgram(
        context: Context,
        private val step: VideoStep.Layers,
        above: Bitmap?,
        useHdr: Boolean,
    ) : BaseGlShaderProgram(useHdr, /* texturePoolCapacity= */ 1) {
        private val program = LayerProgram(context)
        private val loops = mutableListOf<Pair<FrameLoopTexture, LayerProgram.Place>>()
        private val above: Pair<Int, LayerProgram.Place>?
        private var width = 0
        private var height = 0

        init {
            try {
                for (moving in step.moving) {
                    val file = FrameLoopFile(moving.path)
                    loops += FrameLoopTexture(file) to
                        VideoLayerPlace.of(moving, step.map, file.width, file.height)
                }
                this.above = above?.let {
                    GlUtil.createTexture(it) to
                        VideoLayerPlace.whole(step.map, it.width, it.height)
                }
            } catch (error: Exception) {
                // The context goes with its textures; the files would stay open.
                loops.forEach { (loop) -> loop.release() }
                throw error
            }
        }

        override fun configure(inputWidth: Int, inputHeight: Int): Size {
            width = inputWidth
            height = inputHeight
            return Size(inputWidth, inputHeight)
        }

        override fun drawFrame(inputTexId: Int, presentationTimeUs: Long) = drawing {
            // Read before the first of them is drawn: putting a frame into a
            // texture binds it.
            val textures = loops.map { (loop) -> loop.at(presentationTimeUs + step.offsetUs) }
            program.begin(inputTexId, width, height)
            loops.forEachIndexed { i, (_, place) -> program.draw(textures[i], place) }
            above?.let { (texture, place) -> program.draw(texture, place) }
            program.end()
        }

        override fun release() {
            super.release()
            loops.forEach { (loop) -> loop.release() }
            above?.let { (texture) -> drawing { GlUtil.deleteTexture(texture) } }
            program.release()
        }
    }

    // Media3 reports only its own exceptions as a failed export.
    private fun <T> drawing(run: () -> T): T = try {
        run()
    } catch (error: IllegalStateException) {
        throw VideoFrameProcessingException(error)
    } catch (error: IOException) {
        throw VideoFrameProcessingException(error)
    } catch (error: GlUtil.GlException) {
        throw VideoFrameProcessingException(error)
    }

    // Covers the frame whatever its size: a decoder may hand out another one
    // than the container says.
    private class FrameOverlay(private val bitmap: Bitmap) : BitmapOverlay() {
        private var settings: OverlaySettings = StaticOverlaySettings.Builder().build()

        override fun getBitmap(presentationTimeUs: Long) = bitmap

        override fun configure(videoSize: Size) {
            settings = StaticOverlaySettings.Builder()
                .setScale(
                    videoSize.width.toFloat() / bitmap.width,
                    videoSize.height.toFloat() / bitmap.height,
                )
                .build()
        }

        override fun getOverlaySettings(presentationTimeUs: Long) = settings
    }

    private class FrameTransformation(private val map: VideoFrameMap) : GlMatrixTransformation {
        override fun configure(inputWidth: Int, inputHeight: Int) =
            Size(map.outputWidth, map.outputHeight)

        override fun getGlMatrixArray(presentationTimeUs: Long) = map.matrix

        // Past half size bilinear sampling skips source pixels.
        override fun getGlTextureMinFilter() = if (map.reduction > 2) {
            C.TEXTURE_MIN_FILTER_LINEAR_MIPMAP_LINEAR
        } else {
            C.TEXTURE_MIN_FILTER_LINEAR
        }
    }
}
