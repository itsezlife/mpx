package dev.mpx.player

import android.content.Context
import android.media.MediaCrypto
import android.media.MediaFormat
import android.os.Build
import android.os.Handler
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.util.GlUtil
import androidx.media3.common.util.Size
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.Renderer
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.DefaultAudioSink
import androidx.media3.exoplayer.audio.TeeAudioProcessor
import androidx.media3.exoplayer.mediacodec.MediaCodecAdapter
import androidx.media3.exoplayer.mediacodec.MediaCodecInfo
import androidx.media3.exoplayer.mediacodec.MediaCodecSelector
import androidx.media3.exoplayer.video.MediaCodecVideoRenderer
import androidx.media3.exoplayer.video.PlaybackVideoGraphWrapper
import androidx.media3.exoplayer.video.VideoFrameReleaseControl
import androidx.media3.exoplayer.video.VideoRendererEventListener
import androidx.media3.exoplayer.video.VideoSink
import java.nio.ByteBuffer

/**
 * ExoPlayer's renderers, with a video renderer that asks the decoder to
 * tone-map HDR to SDR.
 *
 * Speed stays on the audio sink's software time-stretching, which takes a
 * new speed once the audio already processed has played out (about half a
 * second). AudioTrack playback params would apply it at once, but on a
 * device a quick run of speed changes left the track's clock standing
 * still: the player reported playing and its position never moved again,
 * with no error. The Dart playhead follows the rate it measures, so the bar
 * shows the late change as it happens.
 *
 * Flutter's texture has no HDR path: an HDR frame shown as is looks washed
 * out. From API 31 a decoder can tone-map itself when the configuration asks
 * for an SDR transfer; one that cannot ignores the key, and below API 31 HDR
 * shows SDR-clipped.
 *
 * The sound goes through [sound], which any thread can pause, and past [tap]
 * where there is one.
 *
 * With a [chain] the video renderer is one for a player that has it.
 */
@UnstableApi
internal class MpxRenderersFactory(
    context: Context,
    private val chain: EffectChain? = null,
    private val tap: SoundTap? = null,
) : DefaultRenderersFactory(context) {
    /** The audio output of the player built from this; null before. */
    var sound: SilencedAudioSink? = null
        private set

    override fun buildAudioSink(
        context: Context,
        enableFloatOutput: Boolean,
        enableAudioOutputPlaybackParams: Boolean,
    ): AudioSink? =
        plainSink(context, enableFloatOutput, enableAudioOutputPlaybackParams)
            ?.let(::SilencedAudioSink)
            .also { sound = it }

    // The one of the factory, with [tap] in the sound's way.
    private fun plainSink(context: Context, floats: Boolean, playbackParams: Boolean): AudioSink? =
        if (tap == null) {
            super.buildAudioSink(context, floats, playbackParams)
        } else {
            DefaultAudioSink.Builder(context)
                .setEnableFloatOutput(floats)
                .setEnableAudioOutputPlaybackParameters(playbackParams)
                .setAudioProcessors(arrayOf(TeeAudioProcessor(tap)))
                .build()
        }

    override fun buildVideoRenderers(
        context: Context,
        extensionRendererMode: Int,
        mediaCodecSelector: MediaCodecSelector,
        enableDecoderFallback: Boolean,
        eventHandler: Handler,
        eventListener: VideoRendererEventListener,
        allowedVideoJoiningTimeMs: Long,
        out: ArrayList<Renderer>,
    ) {
        out.add(
            if (chain == null) {
                SdrVideoRenderer(
                    context,
                    mediaCodecSelector,
                    allowedVideoJoiningTimeMs,
                    enableDecoderFallback,
                    eventHandler,
                    eventListener,
                )
            } else {
                ChainedVideoRenderer(
                    chain.times,
                    context,
                    mediaCodecSelector,
                    allowedVideoJoiningTimeMs,
                    enableDecoderFallback,
                    eventHandler,
                    eventListener,
                )
            },
        )
    }
}

@UnstableApi
private open class SdrVideoRenderer(
    context: Context,
    selector: MediaCodecSelector,
    joiningTimeMs: Long,
    decoderFallback: Boolean,
    handler: Handler,
    listener: VideoRendererEventListener,
) : MediaCodecVideoRenderer(
        context,
        selector,
        joiningTimeMs,
        decoderFallback,
        handler,
        listener,
        DefaultRenderersFactory.MAX_DROPPED_VIDEO_FRAME_COUNT_TO_NOTIFY,
    ) {
    /** Whether the decoder is asked for SDR frames. */
    protected open val decoderToneMaps: Boolean
        get() = true

    override fun getMediaCodecConfiguration(
        codecInfo: MediaCodecInfo,
        format: Format,
        crypto: MediaCrypto?,
        codecOperatingRate: Float,
    ): MediaCodecAdapter.Configuration {
        val configuration =
            super.getMediaCodecConfiguration(codecInfo, format, crypto, codecOperatingRate)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && decoderToneMaps && isHdr(format)) {
            configuration.mediaFormat.setInteger(
                MediaFormat.KEY_COLOR_TRANSFER_REQUEST,
                MediaFormat.COLOR_TRANSFER_SDR_VIDEO,
            )
        }
        return configuration
    }

    private fun isHdr(format: Format): Boolean {
        val transfer = format.colorInfo?.colorTransfer ?: return false
        return transfer == C.COLOR_TRANSFER_ST2084 || transfer == C.COLOR_TRANSFER_HLG
    }
}

/**
 * The video renderer of a player with an [EffectChain]: Media3 draws each
 * decoded frame through the chain onto the surface.
 *
 * The chain gets SDR frames. Where it can, it maps HDR down itself, as an
 * export of the same video does, so the two look alike and the decoder is
 * not asked to; elsewhere the decoder is, as for a player without a chain.
 */
@UnstableApi
private class ChainedVideoRenderer(
    private val times: FrameTimes,
    context: Context,
    selector: MediaCodecSelector,
    joiningTimeMs: Long,
    decoderFallback: Boolean,
    handler: Handler,
    listener: VideoRendererEventListener,
) : SdrVideoRenderer(context, selector, joiningTimeMs, decoderFallback, handler, listener) {
    override val decoderToneMaps: Boolean
        get() = !chainToneMaps

    override fun createPlaybackVideoGraphWrapper(
        context: Context,
        videoFrameReleaseControl: VideoFrameReleaseControl,
    ): PlaybackVideoGraphWrapper =
        super.createPlaybackVideoGraphWrapper(context, videoFrameReleaseControl).apply {
            setRequestOpenGlToneMapping(chainToneMaps)
            setIsInputSdrToneMapped(!chainToneMaps)
        }

    // The chain names a frame by a time counted from where playback began, and
    // only here are that and the frame's own time both known.
    override fun processOutputBuffer(
        positionUs: Long,
        elapsedRealtimeUs: Long,
        codec: MediaCodecAdapter?,
        buffer: ByteBuffer?,
        bufferIndex: Int,
        bufferFlags: Int,
        sampleCount: Int,
        bufferPresentationTimeUs: Long,
        isDecodeOnlyBuffer: Boolean,
        isLastBuffer: Boolean,
        format: Format,
    ): Boolean {
        times.enter(
            chainUs = bufferPresentationTimeUs + bufferTimestampAdjustmentUs,
            mediaUs = bufferPresentationTimeUs - outputStreamOffsetUs,
        )
        return super.processOutputBuffer(
            positionUs,
            elapsedRealtimeUs,
            codec,
            buffer,
            bufferIndex,
            bufferFlags,
            sampleCount,
            bufferPresentationTimeUs,
            isDecodeOnlyBuffer,
            isLastBuffer,
            format,
        )
    }

    // The surface has the size of the stored pixels, as without a chain. Told
    // of pixels that are not square, the chain would widen the frame and then
    // fit it into that surface between black bars.
    override fun changeVideoSinkInputStream(
        videoSink: VideoSink,
        inputType: Int,
        format: Format,
        firstFrameReleaseInstruction: Int,
    ) = super.changeVideoSinkInputStream(
        videoSink,
        inputType,
        format.buildUpon().setPixelWidthHeightRatio(1f).build(),
        firstFrameReleaseInstruction,
    )

    // ExoPlayer sends "unknown" (-1 by -1) for a new bare surface after an
    // old one was cleared. The renderer would take it for a size and fail at
    // the next frame; the true one follows ([EffectChain.show]).
    override fun handleMessage(messageType: Int, message: Any?) {
        if (messageType == Renderer.MSG_SET_VIDEO_OUTPUT_RESOLUTION && message == Size.UNKNOWN) return
        super.handleMessage(messageType, message)
    }

    private companion object {
        // What Media3's own tone mapping needs (it reads the frames as YUV).
        // Asked once: the answer takes an OpenGL context to get.
        val chainToneMaps by lazy {
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && GlUtil.isYuvTargetExtensionSupported()
        }
    }
}
