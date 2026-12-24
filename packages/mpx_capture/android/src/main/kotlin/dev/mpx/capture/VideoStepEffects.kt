package dev.mpx.capture

import android.content.Context
import android.graphics.Bitmap
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.Effect
import androidx.media3.common.GlObjectsProvider
import androidx.media3.common.GlTextureInfo
import androidx.media3.common.OverlaySettings
import androidx.media3.common.util.Size
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.BitmapOverlay
import androidx.media3.effect.GlEffect
import androidx.media3.effect.GlMatrixTransformation
import androidx.media3.effect.GlShaderProgram
import androidx.media3.effect.OverlayEffect
import androidx.media3.effect.PassthroughShaderProgram
import androidx.media3.effect.Presentation
import androidx.media3.effect.StaticOverlaySettings

/** [VideoStep]s as Media3 runs them. It hands them upright SDR frames, in gamma space. */
@OptIn(UnstableApi::class)
internal object VideoStepEffects {
    /** Reads the overlay's file, so not for the main thread. */
    fun of(steps: List<VideoStep>): List<Effect> = steps.map { step ->
        when (step) {
            is VideoStep.Lead -> LeadEffect(step)
            is VideoStep.Overlay ->
                OverlayEffect(listOf(FrameOverlay(OverlayImage.load(step.path, step.width, step.height))))
            is VideoStep.Frame -> FrameTransformation(step.map)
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
