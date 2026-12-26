package dev.mpx.player

/** What the app's entry shows, as Dart told it. */
internal data class NowPlayingShown(
    val id: String,
    val title: String,
    val performer: String?,
    val album: String?,
    val status: String,
    val positionMs: Long,
    val durationMs: Long?,
    val speed: Float,
    val controls: Set<String>,
    val skipByMs: Long,
    val repeat: String,
    val isShuffled: Boolean,
) {
    val isPlaying get() = status == "playing"

    /** Whether it plays or is about to: what a button shows as "pause". */
    val isOn get() = status != "paused"

    companion object {
        fun of(values: Map<*, *>) =
            NowPlayingShown(
                id = values["id"] as String,
                title = values["title"] as String,
                performer = values["performer"] as String?,
                album = values["album"] as String?,
                status = values["status"] as String,
                positionMs = (values["position"] as Number).toLong(),
                durationMs = (values["duration"] as Number?)?.toLong(),
                speed = (values["speed"] as Number).toFloat(),
                controls = (values["controls"] as List<*>).map { it as String }.toSet(),
                skipByMs = (values["skipBy"] as Number).toLong(),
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
                staysForMs = (values["staysFor"] as Number).toLong(),
            )
    }
}
