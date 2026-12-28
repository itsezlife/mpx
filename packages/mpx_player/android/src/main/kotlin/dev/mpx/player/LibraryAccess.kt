package dev.mpx.player

/**
 * Who may look into the app's library. The service is open to every app of the
 * device, and the titles are its user's own.
 */
internal class LibraryAccess(private val own: String) {
    /**
     * Whether the app [name] may, where the host lets in [browsers]. The system
     * [isTrusted] says so of those it gave every app's media.
     */
    fun lets(name: String, isTrusted: Boolean, browsers: Set<String>): Boolean =
        isTrusted || name == own || name in browsers
}
