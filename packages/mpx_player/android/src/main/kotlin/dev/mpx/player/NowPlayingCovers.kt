package dev.mpx.player

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DataSourceUtil
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.DefaultDataSource
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.Executors

/** A cover as the entry has it: a picture, and the same encoded for a controller. */
internal class NowPlayingCover(val picture: Bitmap, val encoded: ByteArray)

/**
 * Reads the cover of what is shown, off the main thread, and makes it no larger
 * than it needs to be: it goes to every controller in one message, which has a
 * limit. [onArrived] is told on the main thread, of the last one asked for only.
 */
@UnstableApi
internal class NowPlayingCovers(private val context: Context, private val onArrived: () -> Unit) {
    private val main = Handler(Looper.getMainLooper())
    private val reading = Executors.newSingleThreadExecutor()
    private var asked = 0

    var cover: NowPlayingCover? = null
        private set

    /** Asks for the cover [source] names; null for none. */
    fun ask(source: Map<*, *>?) {
        asked += 1
        cover = null
        if (source == null) return
        val mine = asked
        reading.execute {
            val read = read(source)
            main.post {
                if (mine != asked || read == null) return@post
                cover = read
                onArrived()
            }
        }
    }

    // A picture that cannot be read is none: the system has a stand-in.
    private fun read(source: Map<*, *>): NowPlayingCover? =
        try {
            val file = bytesOf(source)
            decode(file)?.let { picture ->
                val encoded = ByteArrayOutputStream()
                picture.compress(Bitmap.CompressFormat.JPEG, QUALITY, encoded)
                NowPlayingCover(picture, encoded.toByteArray())
            }
        } catch (error: Exception) {
            Log.w(TAG, "a cover could not be read", error)
            null
        }

    private fun bytesOf(source: Map<*, *>): ByteArray {
        (source["bytes"] as ByteArray?)?.let { return it }
        (source["path"] as String?)?.let { return File(it).readBytes() }
        val data = DefaultDataSource.Factory(context).createDataSource()
        try {
            data.open(DataSpec(Uri.parse(source["uri"] as String)))
            return DataSourceUtil.readToEnd(data)
        } finally {
            data.close()
        }
    }

    private fun decode(file: ByteArray): Bitmap? {
        val size = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(file, 0, file.size, size)
        val side = maxOf(size.outWidth, size.outHeight)
        val options = BitmapFactory.Options().apply { inSampleSize = maxOf(1, side / SIDE) }
        val picture = BitmapFactory.decodeByteArray(file, 0, file.size, options) ?: return null
        val scale = SIDE.toFloat() / maxOf(picture.width, picture.height)
        if (scale >= 1) return picture
        return Bitmap.createScaledBitmap(
            picture,
            maxOf(1, (picture.width * scale).toInt()),
            maxOf(1, (picture.height * scale).toInt()),
            /* filter= */ true,
        )
    }

    private companion object {
        const val TAG = "mpx_now_playing"
        const val SIDE = 640
        const val QUALITY = 90
    }
}
