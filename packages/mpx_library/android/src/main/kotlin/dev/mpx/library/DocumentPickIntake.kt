package dev.mpx.library

import android.app.Activity
import android.content.ContentResolver
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.ParcelFileDescriptor
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import android.system.Os
import android.util.Log
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import java.io.File
import java.io.InputStream
import java.util.UUID
import java.util.concurrent.ExecutorService

/**
 * The system document pick: `ACTION_GET_CONTENT` over openable documents,
 * one or several. Each picked document is copied into a folder of the
 * plugin's cache as a stream on the plugin's pool, never read whole and
 * never sent over the channel; the answer is each copy's facts (path,
 * name, size, MIME type, modification time), in the order picked, empty
 * when the user dismissed the dialog.
 *
 * A document that cannot be read, or that resolves to a file of the app's
 * own data folder (a provider handing back the app's private files), is
 * left out of the answer.
 */
class DocumentPickIntake(
    private val binding: ActivityPluginBinding,
    private val pool: ExecutorService,
    private val main: Handler,
) : PluginRegistry.ActivityResultListener {
    private var pending: MethodChannel.Result? = null
    private val resolver: ContentResolver = binding.activity.applicationContext.contentResolver
    private val dataDir: File = binding.activity.applicationContext.dataDir
    private val picks = File(binding.activity.cacheDir, "mpx_library/picks")

    fun pick(multiple: Boolean, mimeTypes: List<String>, result: MethodChannel.Result) {
        if (pending != null) return result.error("failed", "a pick is already open", null)
        val intent = Intent(Intent.ACTION_GET_CONTENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType(mimeTypes.singleOrNull() ?: "*/*")
            .putExtra(Intent.EXTRA_ALLOW_MULTIPLE, multiple)
        if (mimeTypes.size > 1) intent.putExtra(Intent.EXTRA_MIME_TYPES, mimeTypes.toTypedArray())
        pending = result
        try {
            binding.activity.startActivityForResult(intent, PICK_REQUEST)
        } catch (error: Exception) {
            pending = null
            result.error("unavailable", error.message ?: "no document picker", null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != PICK_REQUEST) return false
        val result = pending ?: return true
        pending = null
        val uris = if (resultCode == Activity.RESULT_OK) urisOf(data) else emptyList()
        if (uris.isEmpty()) {
            result.success(emptyList<Map<String, Any?>>())
            return true
        }
        // The copies can take long (several large documents); the main
        // thread only hands them to the pool.
        pool.execute {
            val folder = File(picks, UUID.randomUUID().toString())
            val answers = uris.mapNotNull { uri -> copy(uri, folder) }
            main.post { result.success(answers) }
        }
        return true
    }

    /** Answers what is open and forgets it: the activity went away. */
    fun abandon() {
        pending?.success(emptyList<Map<String, Any?>>())
        pending = null
    }

    private fun urisOf(data: Intent?): List<Uri> {
        val clip = data?.clipData
        if (clip != null) return (0 until clip.itemCount).mapNotNull { clip.getItemAt(it).uri }
        return listOfNotNull(data?.data)
    }

    private fun copy(uri: Uri, folder: File): Map<String, Any?>? {
        try {
            val facts = facts(uri)
            val descriptor = resolver.openFileDescriptor(uri, "r") ?: return null
            // The stream owns the descriptor: closing it closes the
            // descriptor once (a second close trips fdsan).
            val input = ParcelFileDescriptor.AutoCloseInputStream(descriptor)
            if (insideData(Os.readlink("/proc/self/fd/${descriptor.fd}"))) {
                input.close()
                return null
            }
            val target = DocumentCopy.target(folder, DocumentCopy.safeName(facts.name))
            DocumentCopy.copy(input, target)
            return mapOf(
                "path" to target.path,
                "name" to target.name,
                "size" to target.length(),
                "mime" to resolver.getType(uri),
                "modifiedMs" to (facts.modifiedMs ?: target.lastModified()),
            )
        } catch (error: Exception) {
            // One unreadable document leaves the others in the answer.
            Log.w(TAG, "a picked document could not be copied: ${error.javaClass.simpleName}")
            return null
        }
    }

    private class Facts(val name: String?, val modifiedMs: Long?)

    private fun facts(uri: Uri): Facts {
        resolver.query(uri, null, null, null, null)?.use { cursor ->
            if (cursor.moveToFirst()) {
                val name = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                val modified = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_LAST_MODIFIED)
                return Facts(
                    name = if (name >= 0 && !cursor.isNull(name)) cursor.getString(name) else null,
                    modifiedMs =
                        if (modified >= 0 && !cursor.isNull(modified)) cursor.getLong(modified) else null,
                )
            }
        }
        return Facts(uri.lastPathSegment, null)
    }

    private fun insideData(path: String): Boolean {
        val data = dataDir.canonicalPath + File.separator
        return File(path).canonicalPath.startsWith(data)
    }
}

/** Copies a document as a stream into a folder, under a free name. */
internal object DocumentCopy {
    /** [name] with path separators and control characters replaced; a fallback when empty. */
    fun safeName(name: String?): String {
        val cleaned = name.orEmpty()
            .map { if (it == '/' || it == '\\' || it.code < 0x20) '_' else it }
            .joinToString("")
            .trim()
        return if (cleaned.isEmpty() || cleaned == "." || cleaned == "..") "document" else cleaned
    }

    /** A file named [name] in [folder] that does not exist yet: `name (1).ext`, … after the first. */
    fun target(folder: File, name: String): File {
        folder.mkdirs()
        val dot = name.lastIndexOf('.')
        var count = 0
        while (true) {
            val candidate = when {
                count == 0 -> name
                dot > 0 -> "${name.substring(0, dot)} ($count)${name.substring(dot)}"
                else -> "$name ($count)"
            }
            val file = File(folder, candidate)
            if (!file.exists()) return file
            count++
        }
    }

    /**
     * Copies [source] into [target] through a [buffer]-byte chunk, so no
     * more than one chunk of the document is in memory; [source] is closed.
     * A failed copy deletes the partial file and throws.
     */
    fun copy(source: InputStream, target: File, buffer: Int = 64 * 1024) {
        try {
            source.use { input ->
                target.outputStream().use { output ->
                    val chunk = ByteArray(buffer)
                    while (true) {
                        val read = input.read(chunk)
                        if (read < 0) break
                        output.write(chunk, 0, read)
                    }
                }
            }
        } catch (error: Throwable) {
            target.delete()
            throw error
        }
    }
}

private const val TAG = "mpx_library"
private const val PICK_REQUEST = 0x6d70
