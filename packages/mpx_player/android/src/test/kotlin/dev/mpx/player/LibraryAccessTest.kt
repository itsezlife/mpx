package dev.mpx.player

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class LibraryAccessTest {
    private val access = LibraryAccess("the.app")
    private val browsers = setOf("a.car")

    @Test
    fun `lets in the browsers of the host, the app itself and whom the system trusts`() {
        assertTrue(access.lets("a.car", isTrusted = false, browsers))
        assertTrue(access.lets("the.app", isTrusted = false, emptySet()))
        assertTrue(access.lets("a.watch", isTrusted = true, emptySet()))
    }

    @Test
    fun `lets in no other app`() {
        assertFalse(access.lets("a.stranger", isTrusted = false, browsers))
        assertFalse(access.lets("a.car", isTrusted = false, emptySet()))
    }
}
