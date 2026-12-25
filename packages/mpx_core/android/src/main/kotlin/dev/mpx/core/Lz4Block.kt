package dev.mpx.core

/** The lz4 block format, which Android has no public decoder of. */
internal object Lz4Block {
    /**
     * Unpacks the first [length] bytes of [source] into [target] and returns
     * how many bytes it wrote; -1 for a block that is damaged or has more
     * than [target] holds. It reads and writes nowhere else.
     */
    fun unpack(source: ByteArray, length: Int, target: ByteArray): Int {
        var from = 0
        var to = 0
        while (from < length) {
            val token = source[from++].toInt() and 0xFF

            var literals = token ushr 4
            if (literals == 15) {
                while (true) {
                    if (from == length || literals > target.size) return -1
                    val more = source[from++].toInt() and 0xFF
                    literals += more
                    if (more != 255) break
                }
            }
            if (literals > length - from || literals > target.size - to) return -1
            System.arraycopy(source, from, target, to, literals)
            from += literals
            to += literals
            // The last sequence has literals alone.
            if (from == length) return to

            if (length - from < 2) return -1
            val back = (source[from].toInt() and 0xFF) or
                ((source[from + 1].toInt() and 0xFF) shl 8)
            from += 2
            if (back == 0 || back > to) return -1
            var match = token and 15
            if (match == 15) {
                while (true) {
                    if (from == length || match > target.size) return -1
                    val more = source[from++].toInt() and 0xFF
                    match += more
                    if (more != 255) break
                }
            }
            match += 4
            if (match > target.size - to) return -1
            // A match may reach into itself, to repeat what it begins with:
            // copied in pieces that each double what is there.
            val start = to - back
            val end = to + match
            while (to < end) {
                val piece = minOf(to - start, end - to)
                System.arraycopy(target, start, target, to, piece)
                to += piece
            }
        }
        // A block ends in literals, so not here.
        return -1
    }
}
