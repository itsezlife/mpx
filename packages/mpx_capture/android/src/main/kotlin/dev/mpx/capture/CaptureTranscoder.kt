package dev.mpx.capture

import android.content.Context
import android.graphics.BitmapFactory
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.annotation.OptIn
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.ChannelMixingAudioProcessor
import androidx.media3.common.audio.ChannelMixingMatrix
import androidx.media3.common.util.UnstableApi
import androidx.media3.inspector.MediaExtractorCompat
import androidx.media3.transformer.AudioEncoderSettings
import androidx.media3.transformer.Composition
import androidx.media3.transformer.DefaultEncoderFactory
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.InAppMp4Muxer
import androidx.media3.transformer.ProgressHolder
import androidx.media3.transformer.Transformer
import androidx.media3.transformer.VideoEncoderSettings
import io.flutter.plugin.common.MethodCall
import java.io.File
import java.util.concurrent.Executor

/** One compression as the Dart side planned it. */
class CompressionRequest(
    val job: Int,
    val source: String,
    val output: String,
    /** Output frame as displayed (after the track's rotation). */
    val width: Int,
    val height: Int,
    val videoBitrate: Int,
    val audioBitrate: Int,
    val audioChannels: Int,
    val passthrough: Boolean,
    val durationUs: Long,
    val edit: VideoEdit? = null,
) {
    companion object {
        fun from(call: MethodCall): CompressionRequest {
            fun <T> need(key: String): T =
                call.argument<T>(key) ?: throw CaptureException.failed("compress: missing $key")
            return CompressionRequest(
                job = need("job"),
                source = need("source"),
                output = need("output"),
                width = need("width"),
                height = need("height"),
                videoBitrate = need("videoBitrate"),
                audioBitrate = need("audioBitrate"),
                audioChannels = need("audioChannels"),
                passthrough = call.argument<Boolean>("passthrough") ?: false,
                durationUs = call.argument<Number>("durationUs")?.toLong() ?: 0L,
                edit = (call.arguments as? Map<*, *>)?.let(VideoEdit::from),
            )
        }
    }
}

/**
 * Runs compressions through Media3 Transformer, one at a time in the order
 * they were asked for. Transformer wants one application thread, so every
 * call here runs on the main looper. What an edit has to read first (its
 * overlay, the source's frame times) is read on [reader].
 */
@OptIn(UnstableApi::class)
class CaptureTranscoder(
    private val context: Context,
    private val reader: Executor,
    private val emit: (Map<String, Any?>) -> Unit,
) {
    private val main = Handler(Looper.getMainLooper())
    private val pending = ArrayDeque<CompressionRequest>()
    private var running: Running? = null

    private class Running(val request: CompressionRequest) {
        /** Null until the edit is read. */
        var transformer: Transformer? = null
        var finished = false
    }

    fun enqueue(request: CompressionRequest) {
        pending.addLast(request)
        startNext()
    }

    fun cancel(job: Int) {
        if (pending.removeAll { it.job == job }) return
        val current = running ?: return
        if (current.request.job != job) return
        current.finished = true
        current.transformer?.cancel()
        File(current.request.output).delete()
        running = null
        startNext()
    }

    fun cancelAll() {
        pending.clear()
        running?.let { cancel(it.request.job) }
    }

    private fun startNext() {
        if (running != null) return
        val current = Running(pending.removeFirstOrNull() ?: return)
        running = current
        val request = current.request
        File(request.output).delete()
        if (request.passthrough) {
            return attempt(current) { launch(current, item(request, source = null)) }
        }
        reader.execute {
            val read = runCatching {
                item(request, if (request.edit == null) null else readSource(request))
            }
            main.post {
                // A cancel may have come first.
                if (!current.finished) attempt(current) { launch(current, read.getOrThrow()) }
            }
        }
    }

    private fun attempt(current: Running, start: () -> Unit) {
        try {
            start()
        } catch (error: Exception) {
            fail(current, error)
        } catch (_: OutOfMemoryError) {
            fail(current, CaptureException.failed("no memory for the overlay"))
        }
    }

    private fun fail(current: Running, error: Throwable) = finish(current) {
        File(current.request.output).delete()
        emit(CaptureException.of(error).event(current.request.job))
    }

    private fun launch(current: Running, composition: Composition) {
        val request = current.request
        val builder = Transformer.Builder(context).setMuxerFactory(muxerFor(request))
        // Requested encoder settings make Transformer re-encode, so a
        // passthrough keeps the defaults and the source's formats.
        if (!request.passthrough) {
            builder
                .setVideoMimeType(MimeTypes.VIDEO_H264)
                .setAudioMimeType(MimeTypes.AUDIO_AAC)
                .setEncoderFactory(encodersFor(request))
        }
        val transformer = builder
            .addListener(object : Transformer.Listener {
                override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                    finish(current) { done(request, exportResult) }
                }

                override fun onError(
                    composition: Composition,
                    exportResult: ExportResult,
                    exportException: ExportException,
                ) = fail(current, exportException)
            })
            .build()
        current.transformer = transformer
        transformer.start(composition, request.output)
        poll(current, transformer)
    }

    /** What Transformer is asked to do. Reads the edit's overlay. */
    private fun item(request: CompressionRequest, source: VideoSource?): Composition {
        val export = VideoExport.of(request, source)
        val media = MediaItem.Builder()
            .setUri(Uri.fromFile(File(export.picture ?: request.source)))
        val pictureUs = export.picture?.let {
            val rate = export.maxFrameRate
                ?: throw CaptureException.failed("compress: a picture needs frameRate")
            VideoExport.pictureDurationUs(request.durationUs, rate)
        }
        if (pictureUs != null) {
            // Named, as the file may have any extension.
            media.setMimeType(imageBounds(export.picture).outMimeType)
            media.setImageDurationMs((pictureUs + 999) / 1000)
        }
        export.clip?.let {
            media.setClippingConfiguration(
                MediaItem.ClippingConfiguration.Builder()
                    .setStartPositionUs(it.startUs)
                    .setEndPositionUs(it.endUs)
                    .build(),
            )
        }
        val audio = mutableListOf<AudioProcessor>()
        if (export.soundLeadUs > 0) audio += SoundLead(export.soundLeadUs)
        if (request.audioChannels == 1 && !request.passthrough) {
            audio += ChannelMixingAudioProcessor().apply {
                for (input in 1..2) {
                    putChannelMixingMatrix(ChannelMixingMatrix.createForConstantGain(input, 1))
                }
            }
        }
        val item = EditedMediaItem.Builder(media.build())
            .setRemoveAudio(export.removeAudio)
            .setEffects(Effects(audio, VideoStepEffects.of(export.steps)))
        export.maxFrameRate?.let(item::setFrameRate)
        pictureUs?.let(item::setDurationUs)
        // Deprecated for builders that name the tracks and would add a silent
        // one to a video without sound; Transformer's own start(EditedMediaItem)
        // builds this too.
        @Suppress("DEPRECATION")
        val sequence = EditedMediaItemSequence.Builder(item.build()).build()
        return Composition.Builder(sequence)
            .setHdrMode(
                when {
                    !export.toneMap -> Composition.HDR_MODE_KEEP_HDR
                    HdrToSdr.here == HdrToSdr.DECODER ->
                        Composition.HDR_MODE_TONE_MAP_HDR_TO_SDR_USING_MEDIACODEC
                    // Without a way it fails on an HDR source, and no other.
                    else -> Composition.HDR_MODE_TONE_MAP_HDR_TO_SDR_USING_OPEN_GL
                },
            )
            .build()
    }

    private fun readSource(request: CompressionRequest): VideoSource {
        request.edit?.files?.firstOrNull { !File(it).exists() }?.let {
            throw CaptureException.missingFile()
        }
        request.edit?.picture?.let { return pictureSource(it, request.edit.frameRate) }
        val probed = probe(request.source)
        val startUs = request.edit?.range?.startUs ?: 0L
        return VideoSource(
            width = probed["width"] as Int,
            height = probed["height"] as Int,
            frameRate = probed["frameRate"] as Double?,
            firstFrameUs = if (startUs > 0) shownAt(startUs, request.source) else 0L,
        )
    }

    private fun pictureSource(path: String, frameRate: Double?): VideoSource {
        val bounds = imageBounds(path)
        return VideoSource(
            width = bounds.outWidth,
            height = bounds.outHeight,
            frameRate = frameRate,
            firstFrameUs = 0L,
        )
    }

    private fun imageBounds(path: String): BitmapFactory.Options {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) {
            throw CaptureException.failed("cannot read the photo")
        }
        return bounds
    }

    // Media3's own reader, not the platform's: the two round frame times and
    // read edit lists differently, and a start a microsecond past the frame
    // would lose it.
    private fun shownAt(startUs: Long, path: String): Long {
        val extractor = MediaExtractorCompat(context)
        try {
            extractor.setDataSource(Uri.fromFile(File(path)), 0)
            val video = (0 until extractor.trackCount).first {
                extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)
                    ?.startsWith("video/") == true
            }
            extractor.selectTrack(video)
            extractor.seekTo(startUs, MediaExtractorCompat.SEEK_TO_PREVIOUS_SYNC)
            return VideoExport.shownAt(
                startUs,
                generateSequence(extractor.sampleTime.takeIf { extractor.sampleTrackIndex >= 0 }) {
                    if (extractor.advance()) extractor.sampleTime else null
                },
            )
        } finally {
            extractor.release()
        }
    }

    private fun encodersFor(request: CompressionRequest) = DefaultEncoderFactory.Builder(context)
        .setRequestedVideoEncoderSettings(
            VideoEncoderSettings.Builder()
                .setBitrate(request.videoBitrate)
                .setiFrameIntervalSeconds(1f)
                .build(),
        )
        .setRequestedAudioEncoderSettings(
            AudioEncoderSettings.Builder().setBitrate(request.audioBitrate).build(),
        )
        .setEnableFallback(true)
        .build()

    // A streamable file reserves a fixed 400 KB at its head for the index,
    // more than a short clip weighs; the index goes at the end instead, which
    // a player reads with one range request. The output keeps nothing of
    // where, when or on what the source was shot (CompressionMetadata).
    private fun muxerFor(request: CompressionRequest) =
        InAppMp4Muxer.Factory(CompressionMetadata.provider)
            .setVideoDurationUs(request.durationUs)
            .setAttemptStreamableOutputEnabled(false)

    private fun finish(current: Running, report: () -> Unit) {
        if (current.finished) return
        current.finished = true
        report()
        if (running === current) running = null
        startNext()
    }

    private fun done(request: CompressionRequest, result: ExportResult) {
        val file = File(request.output)
        val reencoded = result.videoConversionProcess != ExportResult.CONVERSION_PROCESS_TRANSMUXED
        val (width, height) = VideoExport.displayedSize(
            planned = request.width to request.height,
            encoded = result.width to result.height,
        )
        emit(
            mapOf(
                "job" to request.job,
                "type" to "done",
                "path" to request.output,
                "size" to file.length(),
                // The muxer ends an edited video at the plan's length; what
                // Media3 tells is an approximation.
                "durationUs" to if (request.edit == null && result.approximateDurationMs > 0) {
                    result.approximateDurationMs * 1000
                } else {
                    request.durationUs
                },
                "width" to width,
                "height" to height,
                // The muxer patches the media box size at the head once the
                // samples are written: the head of the file changes at the end.
                "headerRewritten" to true,
                "reencoded" to reencoded,
            ),
        )
    }

    private fun poll(current: Running, transformer: Transformer) {
        val holder = ProgressHolder()
        val tick = object : Runnable {
            override fun run() {
                if (current.finished) return
                val state = transformer.getProgress(holder)
                val fraction = if (state == Transformer.PROGRESS_STATE_AVAILABLE) holder.progress / 100.0 else 0.0
                emit(
                    mapOf(
                        "job" to current.request.job,
                        "type" to "progress",
                        // The muxer pre-sizes the file and trims it at the end,
                        // so its length says nothing about the bytes written.
                        "bytes" to 0L,
                        "positionUs" to (current.request.durationUs * fraction).toLong(),
                        "fraction" to fraction,
                    ),
                )
                main.postDelayed(this, 100)
            }
        }
        main.postDelayed(tick, 100)
    }

    companion object {
        /**
         * What the Dart `SourceVideo` reads: display size, duration, codec,
         * bitrate, frame rate, audio, whether it can be encoded here.
         */
        fun probe(path: String): Map<String, Any?> {
            if (!File(path).canRead()) throw CaptureException.failed("cannot read $path")
            val extractor = MediaExtractor()
            try {
                extractor.setDataSource(path)
            } catch (error: Exception) {
                extractor.release()
                throw CaptureException.failed("not a video: $path (${error.message})")
            }
            try {
                var video: MediaFormat? = null
                var audio: MediaFormat? = null
                for (i in 0 until extractor.trackCount) {
                    val format = extractor.getTrackFormat(i)
                    val mime = format.getString(MediaFormat.KEY_MIME) ?: continue
                    if (video == null && mime.startsWith("video/")) video = format
                    if (audio == null && mime.startsWith("audio/")) audio = format
                }
                val format = video ?: throw CaptureException.failed("no video track: $path")
                val retriever = MediaMetadataRetriever()
                try {
                    retriever.setDataSource(path)
                    val rotation = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)
                        ?.toIntOrNull() ?: 0
                    val width = format.getInteger(MediaFormat.KEY_WIDTH)
                    val height = format.getInteger(MediaFormat.KEY_HEIGHT)
                    val quarterTurn = rotation % 180 != 0
                    // The longest track's, as a player counts: sound may go
                    // on after the last frame.
                    val durationUs = listOfNotNull(format, audio)
                        .filter { it.containsKey(MediaFormat.KEY_DURATION) }
                        .maxOfOrNull { it.getLong(MediaFormat.KEY_DURATION) }
                        ?: (retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                            ?.toLongOrNull() ?: 0L) * 1000
                    val codec = when (format.getString(MediaFormat.KEY_MIME)) {
                        MimeTypes.VIDEO_H264 -> "h264"
                        MimeTypes.VIDEO_H265 -> "hevc"
                        else -> "other"
                    }
                    return mapOf(
                        "width" to if (quarterTurn) height else width,
                        "height" to if (quarterTurn) width else height,
                        "durationUs" to durationUs,
                        "codec" to codec,
                        "videoBitrate" to videoBitrate(format, audio, retriever),
                        "frameRate" to frameRate(format),
                        "hasAudio" to (audio != null),
                        "encodable" to (!isHdr(format) || HdrToSdr.here != HdrToSdr.NONE),
                    )
                } finally {
                    retriever.release()
                }
            } finally {
                extractor.release()
            }
        }

        private fun isHdr(video: MediaFormat): Boolean =
            video.containsKey(MediaFormat.KEY_COLOR_TRANSFER) &&
                when (video.getInteger(MediaFormat.KEY_COLOR_TRANSFER)) {
                    MediaFormat.COLOR_TRANSFER_ST2084, MediaFormat.COLOR_TRANSFER_HLG -> true
                    else -> false
                }

        // An integer from the platform's own extractors, a float elsewhere.
        private fun frameRate(video: MediaFormat): Double? {
            if (!video.containsKey(MediaFormat.KEY_FRAME_RATE)) return null
            val rate = try {
                video.getInteger(MediaFormat.KEY_FRAME_RATE).toDouble()
            } catch (_: ClassCastException) {
                video.getFloat(MediaFormat.KEY_FRAME_RATE).toDouble()
            }
            return rate.takeIf { it > 0 }
        }

        // The track's own bitrate when the container states it; else the
        // file's minus the audio track's.
        private fun videoBitrate(video: MediaFormat, audio: MediaFormat?, retriever: MediaMetadataRetriever): Int? {
            if (video.containsKey(MediaFormat.KEY_BIT_RATE)) return video.getInteger(MediaFormat.KEY_BIT_RATE)
            val total = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_BITRATE)?.toIntOrNull()
                ?: return null
            val audioBitrate = if (audio?.containsKey(MediaFormat.KEY_BIT_RATE) == true) {
                audio.getInteger(MediaFormat.KEY_BIT_RATE)
            } else {
                0
            }
            return (total - audioBitrate).takeIf { it > 0 }
        }
    }
}
