package dev.mpx.library

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import java.io.File

/**
 * Opens a file with the app the system picks for its type (`ACTION_VIEW`).
 *
 * The file is shown to the other app through the plugin's file provider, so
 * it is first copied under the cache folder the provider serves, named as
 * the user knows it: a cache file has no name of its own and often no
 * extension, and the handler picks by both. A copy of the same source
 * (path, size and time) is reused; copies older than a day go.
 *
 * The type is the extension's, else the one the caller gave, else plain
 * text; a type no app takes is tried once more as plain text before the open
 * reports that no app handles it.
 */
internal class FileOpen(private val context: Context) {
    /** The named copy of the file at [path], or null when it is gone. Off the main thread. */
    fun prepare(path: String, name: String, mimeType: String?): Prepared? {
        val source = File(path)
        if (!source.isFile) return null
        val root = File(context.cacheDir, FOLDER).apply { mkdirs() }
        sweep(root)
        val stamp = "${path.hashCode().toUInt()}-${source.length()}-${source.lastModified()}"
        val folder = File(root, stamp).apply { mkdirs() }
        val target = File(folder, safeName(name, source.name))
        if (!target.isFile || target.length() != source.length()) {
            source.copyTo(target, overwrite = true)
        }
        return Prepared(target, typeOf(target.name, mimeType))
    }

    /** Starts the viewer of [prepared] from [activity]; the answer for the Dart side. */
    fun start(activity: Activity?, prepared: Prepared): String {
        val launcher = activity ?: context
        val uri = FileProvider.getUriForFile(context, "${context.packageName}.mpx_library.files", prepared.file)
        fun view(type: String): Boolean {
            val intent = Intent(Intent.ACTION_VIEW)
                .setDataAndType(uri, type)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            if (activity == null) intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            return try {
                launcher.startActivity(intent)
                true
            } catch (_: ActivityNotFoundException) {
                false
            }
        }
        if (view(prepared.type)) return "opened"
        if (prepared.type != PLAIN && view(PLAIN)) return "opened"
        return "noHandler"
    }

    class Prepared(val file: File, val type: String)

    private fun sweep(root: File) {
        val old = System.currentTimeMillis() - DAY
        root.listFiles()?.forEach { folder ->
            if (folder.lastModified() < old) folder.deleteRecursively()
        }
    }

    companion object {
        private const val FOLDER = "mpx_library/open"
        private const val PLAIN = "text/plain"
        private const val DAY = 24L * 60 * 60 * 1000

        /** [name] without folders; [fallback] when nothing is left. */
        fun safeName(name: String, fallback: String): String {
            val base = name.substringAfterLast('/').substringAfterLast('\\').trim()
            return if (base.isEmpty() || base == "." || base == "..") fallback else base
        }

        /** The type of [name]'s extension, else [given], else plain text. */
        fun typeOf(name: String, given: String?): String {
            val extension = name.substringAfterLast('.', "").lowercase()
            val byExtension = if (extension.isEmpty()) {
                null
            } else {
                MimeTypeMap.getSingleton().getMimeTypeFromExtension(extension)
            }
            return byExtension ?: given?.takeIf { it.isNotBlank() } ?: PLAIN
        }
    }
}
