package dev.mpx.player

/** What the app's entry shows, as Dart told it. */
internal data class NowPlayingShown(
    val id: String,
    val title: String,
    val performer: String?,
    val album: String?,
    val isPlaying: Boolean,
    val isLoading: Boolean,
    val positionMs: Long,
    val durationMs: Long?,
    val speed: Float,
    val controls: Set<String>,
    val skipByMs: Long,
    val repeat: String,
    val isShuffled: Boolean,
) {
    /** Whether it plays or is about to: what a button shows as "pause". */
    val isOn get() = isPlaying || isLoading

    companion object {
        fun of(values: Map<*, *>) =
            NowPlayingShown(
                id = values["id"] as String,
                title = values["title"] as String,
                performer = values["performer"] as String?,
                album = values["album"] as String?,
                isPlaying = values["isPlaying"] as Boolean,
                isLoading = values["isLoading"] as Boolean,
                positionMs = msOf(values["position"]),
                durationMs = values["duration"]?.let(::msOf),
                speed = (values["speed"] as Number).toFloat(),
                controls = (values["controls"] as List<*>).map { it as String }.toSet(),
                skipByMs = msOf(values["skipBy"]),
                repeat = values["repeat"] as String,
                isShuffled = values["isShuffled"] as Boolean,
            )
    }
}

/** How the entry looks: `AndroidNowPlayingLook` in Dart. */
internal data class NowPlayingLook(
    val channelId: String,
    val icon: String?,
    val buttons: List<String>,
    val compactButtons: Set<String>,
    val words: Map<String, String>,
    val staysForMs: Long,
) {
    companion object {
        fun of(values: Map<*, *>) =
            NowPlayingLook(
                channelId = values["channelId"] as String,
                icon = values["icon"] as String?,
                buttons = (values["buttons"] as List<*>).map { it as String },
                compactButtons = (values["compactButtons"] as List<*>).map { it as String }.toSet(),
                words = (values["words"] as Map<*, *>).entries.associate { "${it.key}" to "${it.value}" },
                staysForMs = msOf(values["staysFor"]),
            )
    }
}

/** Dart tells times in microseconds. */
private fun msOf(us: Any?) = (us as Number).toLong() / 1000
