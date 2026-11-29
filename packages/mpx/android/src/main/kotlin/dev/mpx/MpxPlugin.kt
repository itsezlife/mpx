package dev.mpx

import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * Registers the native side of mpx: the device signals event channel and the
 * device memory method channel.
 */
class MpxPlugin : FlutterPlugin {
    private var deviceSignals: EventChannel? = null
    private var deviceMemory: MethodChannel? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        deviceSignals = EventChannel(binding.binaryMessenger, "dev.mpx.device_signals").apply {
            setStreamHandler(DeviceSignalsStream(binding.applicationContext))
        }
        deviceMemory = MethodChannel(binding.binaryMessenger, "dev.mpx.device_memory").apply {
            setMethodCallHandler(DeviceMemoryReader(binding.applicationContext))
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        deviceSignals?.setStreamHandler(null)
        deviceSignals = null
        deviceMemory?.setMethodCallHandler(null)
        deviceMemory = null
    }
}
