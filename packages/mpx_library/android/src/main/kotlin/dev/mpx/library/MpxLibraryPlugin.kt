package dev.mpx.library

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.database.ContentObserver
import android.net.Uri
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.Settings
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * Native side of mpx_library on Android: the MediaStore library, the save
 * access, the saver ([NativeSaver]), the file opener ([FileOpen]), the system camera ([SystemCameraIntake]) and the
 * document pick ([DocumentPickIntake]) on one method channel, the library's events (access,
 * changes) on one event channel, the mounted volumes ([DeviceStorage]) on another.
 * Queries run on a small pool; answers go back on the main thread.
 *
 * The plugin declares no permission: the host's manifest does (README). A
 * permission the host did not declare is answered as not granted.
 */
class MpxLibraryPlugin :
    FlutterPlugin,
    ActivityAware,
    MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler,
    PluginRegistry.RequestPermissionsResultListener {
    private lateinit var context: Context
    private lateinit var library: MediaStoreLibrary
    private lateinit var save: SaveAccess
    private lateinit var saver: NativeSaver
    private lateinit var opener: FileOpen
    private lateinit var methods: MethodChannel
    private lateinit var events: EventChannel
    private lateinit var storage: DeviceStorage
    private lateinit var storageEvents: EventChannel
    private var sink: EventChannel.EventSink? = null
    private var activity: ActivityPluginBinding? = null
    private val main = Handler(Looper.getMainLooper())
    private val pool: ExecutorService = Executors.newFixedThreadPool(3)
    private val accessReplies = mutableListOf<MethodChannel.Result>()
    private val saveReplies = mutableListOf<Pair<String, MethodChannel.Result>>()
    private val cancels = ConcurrentHashMap<Int, CancellationSignal>()
    internal var intake: SystemCameraIntake? = null
    private var documents: DocumentPickIntake? = null

    // MediaStore tells no detail and fires in bursts; the Dart side
    // debounces them into one reload.
    private val observer = object : ContentObserver(main) {
        override fun onChange(selfChange: Boolean, uri: Uri?) {
            sink?.success(mapOf("type" to "changed"))
        }
    }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        library = MediaStoreLibrary(context)
        save = SaveAccess(context)
        saver = NativeSaver(context)
        opener = FileOpen(context)
        methods = MethodChannel(binding.binaryMessenger, "dev.mpx.library/methods")
        methods.setMethodCallHandler(this)
        events = EventChannel(binding.binaryMessenger, "dev.mpx.library/events")
        events.setStreamHandler(this)
        storage = DeviceStorage(context, library)
        storageEvents = EventChannel(binding.binaryMessenger, "dev.mpx.library/files")
        storageEvents.setStreamHandler(storage)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        methods.setMethodCallHandler(null)
        events.setStreamHandler(null)
        storageEvents.setStreamHandler(null)
        storage.onCancel(null)
        onCancel(null)
        pool.shutdown()
        saver.dispose()
    }

    // --- Activity and permissions ---

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding
        binding.addRequestPermissionsResultListener(this)
        saver.attach(binding)
        intake = SystemCameraIntake(binding).also { binding.addActivityResultListener(it) }
        documents = DocumentPickIntake(binding, pool, main).also { binding.addActivityResultListener(it) }
    }

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        onAttachedToActivity(binding)

    override fun onDetachedFromActivity() {
        activity?.removeRequestPermissionsResultListener(this)
        intake?.let { activity?.removeActivityResultListener(it); it.abandon() }
        intake = null
        documents?.let { activity?.removeActivityResultListener(it); it.abandon() }
        documents = null
        saver.detach()
        activity = null
        answerAccess()
        answerSaveAccess()
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ): Boolean {
        when (requestCode) {
            ACCESS_REQUEST -> answerAccess()
            SAVE_ACCESS_REQUEST -> answerSaveAccess()
            else -> return false
        }
        return true
    }

    private fun requestAccess(result: MethodChannel.Result) {
        val host: Activity = activity?.activity ?: return result.success(access())
        accessReplies += result
        if (accessReplies.size > 1) return
        library.asked = true
        host.requestPermissions(library.permissions(), ACCESS_REQUEST)
    }

    // Once the user denied a permission for good, the system asks no more and
    // no permission has a rationale left.
    private fun access(): Map<String, Any?> = library.access(
        rationale = activity?.activity?.let { host ->
            library.permissions().any { host.shouldShowRequestPermissionRationale(it) }
        } ?: false,
    )

    private fun answerAccess() {
        val current = access()
        accessReplies.forEach { it.success(current) }
        accessReplies.clear()
        sink?.success(current + ("type" to "access"))
    }

    // The legacy write permission saving needs on API 28 and below; one
    // system prompt answers every request made while it shows.
    private fun requestSaveAccess(destination: String, result: MethodChannel.Result) {
        val now = save.answer(destination)
        val host: Activity? = activity?.activity
        if (now["status"] != "notDetermined" || host == null) return result.success(now)
        saveReplies += destination to result
        if (saveReplies.size > 1) return
        save.asked = true
        host.requestPermissions(arrayOf(SaveAccess.PERMISSION), SAVE_ACCESS_REQUEST)
    }

    private fun answerSaveAccess() {
        saveReplies.forEach { (destination, reply) -> reply.success(save.answer(destination)) }
        saveReplies.clear()
    }

    private fun openSettings() {
        val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
            .setData(Uri.fromParts("package", context.packageName, null))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        (activity?.activity ?: context).startActivity(intent)
    }

    // --- Events ---

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink = events
        val resolver = context.contentResolver
        for (uri in listOf(
            MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
            MediaStore.Video.Media.EXTERNAL_CONTENT_URI,
            MediaStore.Images.Media.INTERNAL_CONTENT_URI,
            MediaStore.Video.Media.INTERNAL_CONTENT_URI,
        )) {
            resolver.registerContentObserver(uri, true, observer)
        }
    }

    override fun onCancel(arguments: Any?) {
        sink = null
        context.contentResolver.unregisterContentObserver(observer)
    }

    // --- Methods ---

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "access" -> result.success(access())
            "requestAccess" -> requestAccess(result)
            // Asking again makes Android 14 show its choice of items again.
            "manageSelected" -> requestAccess(result)
            "saveAccess" -> result.success(save.answer(call.argument<String>("destination") ?: ""))
            "requestSaveAccess" ->
                requestSaveAccess(call.argument<String>("destination") ?: "", result)
            "saveBegin" -> saver.begin(call.arguments as? Map<*, *> ?: emptyMap<Any, Any>(), result)
            "saveStep" -> saver.step(call.argument<Int>("write") ?: 0, result)
            "saveAbort" -> saver.abort(call.argument<Int>("write") ?: 0, result)
            "openFile" -> openFile(call, result)
            "openSettings" -> {
                openSettings()
                result.success(null)
            }
            // The volumes and rights the file source decides its roots by.
            "storage" -> background(result) { storage.facts() }
            "albums" -> background(result) { library.albums() }
            "page" -> background(result) {
                library.page(
                    call.argument<String>("album") ?: "all",
                    call.argument<Int>("offset") ?: 0,
                    call.argument<Int>("limit") ?: 0,
                )
            }
            "thumbnail" -> background(result) {
                library.thumbnail(
                    call.argument<String>("id") ?: "",
                    call.argument<Int>("pixels") ?: 256,
                    CancellationSignal(),
                )
            }
            // A video's content URI, which a player reads in place; null
            // for a photo.
            // The ids of the given ones the library still holds.
            "present" -> background(result) {
                library.present(call.argument<List<String>>("ids") ?: emptyList())
            }
            "playable" -> background(result) {
                library.playable(call.argument<String>("id") ?: "")
            }
            "original" -> {
                val request = call.argument<Int>("request") ?: 0
                val cancel = CancellationSignal().also { cancels[request] = it }
                background(result, after = { cancels.remove(request) }) {
                    library.original(call.argument<String>("id") ?: "", cancel)
                }
            }
            "cancelOriginal" -> {
                cancels.remove(call.argument<Int>("request"))?.cancel()
                result.success(null)
            }
            "releaseOriginal" -> {
                call.argument<String>("path")?.let { path -> pool.execute { library.release(path) } }
                result.success(null)
            }
            "systemCamera" -> {
                val camera = intake ?: return result.error("unavailable", "no activity", null)
                camera.capture(call.argument<String>("kind") ?: "photo", result)
            }
            // Picked documents come back as copies in the cache, never as
            // bytes over the channel.
            "pickDocuments" -> {
                val pick = documents ?: return result.error("unavailable", "no activity", null)
                pick.pick(
                    call.argument<Boolean>("multiple") ?: true,
                    call.argument<List<String>>("mimeTypes") ?: emptyList(),
                    result,
                )
            }
            else -> result.notImplemented()
        }
    }

    // The named copy is made on the pool; the viewer starts on the main thread.
    private fun openFile(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path") ?: ""
        val name = call.argument<String>("name") ?: ""
        val mimeType = call.argument<String>("mimeType")
        pool.execute {
            val prepared = try {
                opener.prepare(path, name, mimeType)
            } catch (error: Exception) {
                main.post { result.error("failed", error.javaClass.simpleName, null) }
                return@execute
            }
            main.post {
                if (prepared == null) return@post result.success("missing")
                try {
                    result.success(opener.start(activity?.activity, prepared))
                } catch (error: Exception) {
                    result.error("failed", error.javaClass.simpleName, null)
                }
            }
        }
    }

    private fun background(
        result: MethodChannel.Result,
        after: () -> Unit = {},
        work: () -> Any?,
    ) {
        pool.execute {
            try {
                val value = work()
                main.post { result.success(value) }
            } catch (error: LibraryError) {
                main.post { result.error(error.code, error.message, null) }
            } catch (error: SecurityException) {
                main.post { result.error("unavailable", error.message, null) }
            } catch (error: Exception) {
                main.post { result.error("failed", error.message ?: "$error", null) }
            } finally {
                after()
            }
        }
    }
}

private const val ACCESS_REQUEST = 0x6d6c
private const val SAVE_ACCESS_REQUEST = 0x6d73
