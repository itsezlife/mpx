package dev.mpx.capture

import org.junit.Assert.assertEquals
import org.junit.Test

class HdrToSdrTest {
    @Test
    fun takesWhatTheDeviceHas() {
        for ((api, readsYuv, expected) in listOf(
            Triple(24, true, HdrToSdr.NONE),
            Triple(28, true, HdrToSdr.NONE),
            Triple(29, true, HdrToSdr.SHADER),
            Triple(29, false, HdrToSdr.NONE),
            Triple(30, false, HdrToSdr.NONE),
            Triple(31, true, HdrToSdr.SHADER),
            Triple(31, false, HdrToSdr.DECODER),
            Triple(36, true, HdrToSdr.SHADER),
            Triple(36, false, HdrToSdr.DECODER),
        )) {
            assertEquals("$api, $readsYuv", expected, HdrToSdr.of(api) { readsYuv })
        }
    }
}
