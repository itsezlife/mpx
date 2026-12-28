package dev.mpx.capture

import android.graphics.Bitmap
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.io.OutputStream
import java.nio.ByteBuffer
import java.util.concurrent.Executor

/**
 * Encodes rendered pixels through `Bitmap.compress` (the Dart
 * `PlatformPixelEncoder`): JPEG, PNG and WebP. The error's code is the Dart
 * `PixelEncodeFailed.code`.
 */
object PixelCodec {
    private class Failure(val code: String, message: String) : Exception(message)

    private val main = Handler(Looper.getMainLooper())

    /** Answers `pixelsEncode` on the main thread; the work runs on [executor]. */
    fun handle(call: MethodCall, result: MethodChannel.Result, executor: Executor) {
        executor.execute {
            try {
                val answer = encode(call)
                main.post { result.success(answer) }
            } catch (error: Throwable) {
                call.argument<String>("output")?.let { File(it).delete() }
                val code = when (error) {
                    is Failure -> error.code
                    is IOException -> "unwritable"
                    is OutOfMemoryError -> "outOfMemory"
                    is Exception -> "failed"
                    else -> throw error
                }
                main.post { result.error(code, error.message ?: "$error", null) }
            }
        }
    }

    private fun encode(call: MethodCall): Map<String, Any?> {
        val rgba: ByteArray = call.need("rgba")
        val width: Int = call.need("width")
        val height: Int = call.need("height")
        val quality = call.need<Int>("quality").coerceIn(0, 100)
        val name: String = call.need("format")
        val format = formatOf(name)
        val alpha = call.need<Boolean>("alpha") && name != "jpeg"
        if (rgba.size != width * height * 4) throw Failure("failed", "not $width x $height pixels")
        // Opaque, the colours, multiplied by the alpha, are already what shows
        // over black; only the alpha itself has to go.
        if (!alpha) for (at in 3 until rgba.size step 4) rgba[at] = -1

        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        try {
            // The config's memory order is red, green, blue, alpha, multiplied.
            bitmap.copyPixelsFromBuffer(ByteBuffer.wrap(rgba))
            bitmap.setHasAlpha(alpha)
            val output = call.argument<String>("output")
            if (output == null) {
                val bytes = ByteArrayOutputStream()
                    .also { compress(bitmap, format, quality, it) }
                    .toByteArray()
                return mapOf("size" to bytes.size, "bytes" to bytes)
            }
            val file = File(output)
            file.delete()
            FileOutputStream(file).use { compress(bitmap, format, quality, it) }
            return mapOf("size" to file.length().toInt())
        } finally {
            bitmap.recycle()
        }
    }

    @Suppress("DEPRECATION")
    private fun formatOf(name: String): Bitmap.CompressFormat = when (name) {
        "jpeg" -> Bitmap.CompressFormat.JPEG
        "png" -> Bitmap.CompressFormat.PNG
        "webp" ->
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                Bitmap.CompressFormat.WEBP_LOSSY
            } else {
                Bitmap.CompressFormat.WEBP
            }
        else -> throw Failure("unsupportedFormat", name)
    }

    private fun compress(
        bitmap: Bitmap,
        format: Bitmap.CompressFormat,
        quality: Int,
        out: OutputStream,
    ) {
        // The platform reports a stream it could not write to as a plain
        // false, so ask the stream itself.
        val watched = WatchedStream(out)
        val done = bitmap.compress(format, quality, watched)
        watched.failure?.let { throw it }
        if (!done) throw Failure("failed", "cannot encode a ${format.name}")
    }

    private fun <T> MethodCall.need(key: String): T =
        argument<T>(key) ?: throw Failure("failed", "$method: missing $key")

    private class WatchedStream(private val out: OutputStream) : OutputStream() {
        var failure: IOException? = null
            private set

        override fun write(byte: Int) = watch { out.write(byte) }

        override fun write(bytes: ByteArray, offset: Int, length: Int) =
            watch { out.write(bytes, offset, length) }

        override fun flush() = watch { out.flush() }

        private inline fun watch(work: () -> Unit) {
            try {
                work()
            } catch (error: IOException) {
                failure = failure ?: error
                throw error
            }
        }
    }
}
