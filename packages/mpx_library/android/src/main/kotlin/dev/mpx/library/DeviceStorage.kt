package dev.mpx.library

import android.Manifest
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.Build
import android.os.Environment
import android.os.storage.StorageManager
import android.os.storage.StorageVolume
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.EventChannel

/**
 * The mounted storage volumes and what the app may read of them, for the
 * Dart side's file source (the wire of `AndroidStorageCodec`), and an event
 * whenever a volume is mounted or removed.
 *
 * Only facts: which root is walked is decided in Dart, and the levels are
 * listed there too. The read permission is the one [MediaStoreLibrary]
 * asks for on API 32 and below, so both share whether it was asked.
 */
internal class DeviceStorage(
    private val context: Context,
    private val library: MediaStoreLibrary,
) : EventChannel.StreamHandler {
    private var receiver: BroadcastReceiver? = null

    fun facts(): Map<String, Any?> = mapOf(
        "sdk" to Build.VERSION.SDK_INT,
        "allFiles" to
            (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && Environment.isExternalStorageManager()),
        "legacy" to when {
            Build.VERSION.SDK_INT < Build.VERSION_CODES.Q -> true
            Build.VERSION.SDK_INT == Build.VERSION_CODES.Q -> Environment.isExternalStorageLegacy()
            else -> false
        },
        "read" to readAccess(),
        "volumes" to volumes(),
        "downloads" to downloads(),
    )

    private fun readAccess(): String = when {
        ContextCompat.checkSelfPermission(context, READ) == PackageManager.PERMISSION_GRANTED -> "granted"
        !declared() -> "undeclared"
        library.asked -> "denied"
        else -> "notAsked"
    }

    private fun declared(): Boolean = context.packageManager
        .getPackageInfo(context.packageName, PackageManager.GET_PERMISSIONS)
        .requestedPermissions?.contains(READ) == true

    private fun volumes(): List<Map<String, Any?>> {
        val manager = context.getSystemService(Context.STORAGE_SERVICE) as StorageManager
        return manager.storageVolumes.filter { it.state in MOUNTED }.mapNotNull { volume ->
            val path = pathOf(volume) ?: return@mapNotNull null
            mapOf(
                "path" to path,
                "primary" to volume.isPrimary,
                "uuid" to volume.uuid,
                "label" to volume.getDescription(context),
            )
        }
    }

    // Before API 30 a volume does not tell its folder; the system mounts the
    // removable ones under /storage by their id.
    @Suppress("DEPRECATION")
    private fun pathOf(volume: StorageVolume): String? = when {
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.R -> volume.directory?.path
        volume.isPrimary -> Environment.getExternalStorageDirectory().path
        else -> volume.uuid?.let { "/storage/$it" }
    }

    @Suppress("DEPRECATION")
    private fun downloads(): String =
        Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS).path

    // --- Events ---

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        onCancel(null)
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_MEDIA_MOUNTED)
            addAction(Intent.ACTION_MEDIA_UNMOUNTED)
            addAction(Intent.ACTION_MEDIA_EJECT)
            addAction(Intent.ACTION_MEDIA_REMOVED)
            addAction(Intent.ACTION_MEDIA_BAD_REMOVAL)
            addDataScheme("file")
        }
        receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) = events.success(null)
        }.also {
            // Only the system sends these.
            ContextCompat.registerReceiver(context, it, filter, ContextCompat.RECEIVER_NOT_EXPORTED)
        }
    }

    override fun onCancel(arguments: Any?) {
        receiver?.let(context::unregisterReceiver)
        receiver = null
    }

    private companion object {
        const val READ = Manifest.permission.READ_EXTERNAL_STORAGE
        val MOUNTED = setOf(Environment.MEDIA_MOUNTED, Environment.MEDIA_MOUNTED_READ_ONLY)
    }
}
