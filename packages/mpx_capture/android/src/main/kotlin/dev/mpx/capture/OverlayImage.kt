package dev.mpx.capture

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ColorSpace
import android.os.Build
import dev.mpx.core.LayerProgram
import java.io.File

/**
 * An edit's overlay as Media3 mixes it: straight alpha, at the size of the
 * frame it covers.
 *
 * Straight, because the overlay shader multiplies by the alpha itself; a
 * bitmap decoded the usual way has that done already and its half-transparent
 * parts come out too dark. At the frame's size, because straight alpha cannot
 * be sampled between pixels: the empty ones next to an edge are black and
 * would draw a dark rim. Scaling is done before, while alpha is premultiplied.
 */
internal object OverlayImage {
    fun load(path: String, width: Int, height: Int): Bitmap {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        if (bounds.outWidth == width && bounds.outHeight == height) {
            return decode(path, premultiplied = false)
        }
        var bitmap = decode(path, premultiplied = true)
        for ((w, h) in scalings(bitmap.width, bitmap.height, width, height)) {
            val scaled = Bitmap.createScaledBitmap(bitmap, w, h, true)
            if (scaled !== bitmap) bitmap.recycle()
            bitmap = scaled
        }
        return straight(bitmap).also { bitmap.recycle() }
    }

    /** The image at [path] at its own size, as [LayerProgram] blends it. */
    fun loadPremultiplied(path: String): Bitmap = decode(path, premultiplied = true)

    /**
     * The sizes to scale an image through to reach [toWidth] by [toHeight]:
     * no step below half, past which bilinear scaling skips pixels.
     */
    fun scalings(width: Int, height: Int, toWidth: Int, toHeight: Int): List<Pair<Int, Int>> {
        val steps = mutableListOf<Pair<Int, Int>>()
        var w = width
        var h = height
        while (w != toWidth || h != toHeight) {
            w = maxOf(toWidth, (w + 1) / 2)
            h = maxOf(toHeight, (h + 1) / 2)
            steps += w to h
        }
        return steps
    }

    private fun decode(path: String, premultiplied: Boolean): Bitmap {
        val options = BitmapFactory.Options().apply {
            inPremultiplied = premultiplied
            inScaled = false
            inPreferredConfig = Bitmap.Config.ARGB_8888
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                inPreferredColorSpace = ColorSpace.get(ColorSpace.Named.SRGB)
            }
        }
        return BitmapFactory.decodeFile(path, options) ?: throw CaptureException.failed(
            if (File(path).exists()) "cannot read the overlay" else "the overlay is gone",
        )
    }

    // `getPixels` divides by the alpha; a bitmap that says it is not
    // premultiplied takes the values as they are.
    private fun straight(source: Bitmap): Bitmap {
        val width = source.width
        val result = Bitmap.createBitmap(width, source.height, Bitmap.Config.ARGB_8888)
        result.isPremultiplied = false
        val rows = IntArray(width * ROWS)
        for (top in 0 until source.height step ROWS) {
            val count = minOf(ROWS, source.height - top)
            source.getPixels(rows, 0, width, 0, top, width, count)
            result.setPixels(rows, 0, width, 0, top, width, count)
        }
        return result
    }

    private const val ROWS = 64
}
