package dev.mpx

import android.app.ActivityManager
import android.content.Context
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Answers `read` on `dev.mpx.device_memory` with the device's memory facts:
 * the memory class (the heap the system grants one ordinary app), the total
 * memory and the low-RAM flag, sizes in bytes.
 */
internal class DeviceMemoryReader(private val context: Context) : MethodChannel.MethodCallHandler {
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "read") {
            result.notImplemented()
            return
        }
        val activity = context.getSystemService(ActivityManager::class.java)
        val info = ActivityManager.MemoryInfo().also(activity::getMemoryInfo)
        result.success(
            mapOf(
                "memoryClass" to activity.memoryClass.toLong() * 1024 * 1024,
                "physical" to info.totalMem,
                "lowRam" to activity.isLowRamDevice,
            ),
        )
    }
}
