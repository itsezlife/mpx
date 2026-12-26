package dev.mpx.player

import android.os.Looper
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.common.SimpleBasePlayer
import androidx.media3.common.util.UnstableApi
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture

/**
 * What the media session takes for its player: it plays nothing. It shows what
 * it is told and [send]s what a controller asks for to Dart, where the player
 * is; the state that comes of it is told before the answer.
 */
@UnstableApi
internal class NowPlayingPlayer(private val send: (String, Any?) -> ListenableFuture<*>) :
    SimpleBasePlayer(Looper.getMainLooper()) {
    private var shown: NowPlayingShown? = null
    private var artwork: ByteArray? = null
    private var position = PositionSupplier.ZERO

    /** Whether an item of a library may be started, also while nothing is shown. */
    var canStart = false

    fun show(shown: NowPlayingShown?, artwork: ByteArray?) {
        // A cover that comes late does not move it.
        if (shown !== this.shown && shown != null) position = positionOf(shown)
        this.shown = shown
        this.artwork = artwork
        invalidateState()
    }

    private fun positionOf(shown: NowPlayingShown): PositionSupplier {
        if (!shown.isPlaying) return PositionSupplier.getConstant(shown.positionMs)
        val moving = PositionSupplier.getExtrapolating(shown.positionMs, shown.speed)
        val end = shown.durationMs ?: return moving
        return PositionSupplier { minOf(moving.get(), end) }
    }

    override fun getState(): State {
        val shown = shown ?: return State.Builder().setAvailableCommands(commandsOf(emptySet())).build()
        val state =
            State.Builder()
                .setAvailableCommands(commandsOf(shown.controls))
                .setPlayWhenReady(shown.isOn, PLAY_WHEN_READY_CHANGE_REASON_USER_REQUEST)
                .setPlaybackState(if (shown.isLoading) STATE_BUFFERING else STATE_READY)
                .setPlaybackParameters(PlaybackParameters(shown.speed))
                .setRepeatMode(
                    when (shown.repeat) {
                        "one" -> REPEAT_MODE_ONE
                        "all" -> REPEAT_MODE_ALL
                        else -> REPEAT_MODE_OFF
                    },
                )
                .setShuffleModeEnabled(shown.isShuffled)
                .setPlaylist(listOf(itemOf(shown)))
                .setCurrentMediaItemIndex(0)
                .setContentPositionMs(position)
        if (shown.skipByMs > 0) {
            state.setSeekBackIncrementMs(shown.skipByMs).setSeekForwardIncrementMs(shown.skipByMs)
        }
        return state.build()
    }

    private fun itemOf(shown: NowPlayingShown): MediaItemData {
        val metadata =
            MediaMetadata.Builder()
                .setTitle(shown.title)
                .setArtist(shown.performer)
                .setAlbumArtist(shown.performer)
                .setAlbumTitle(shown.album)
                .setArtworkData(artwork, artwork?.let { MediaMetadata.PICTURE_TYPE_FRONT_COVER })
                .build()
        return MediaItemData.Builder(shown.id)
            .setMediaItem(MediaItem.Builder().setMediaMetadata(metadata).build())
            .setMediaMetadata(metadata)
            .setDurationUs(shown.durationMs?.let { it * 1000 } ?: C.TIME_UNSET)
            .setIsSeekable("seek" in shown.controls)
            .build()
    }

    private fun commandsOf(controls: Set<String>): Player.Commands {
        val commands = READING.buildUpon()
        if (canStart) commands.addAll(COMMAND_SET_MEDIA_ITEM, COMMAND_PREPARE)
        for (control in controls) {
            when (control) {
                "playPause" -> commands.add(COMMAND_PLAY_PAUSE)
                "stop" -> commands.add(COMMAND_STOP)
                "previous" -> commands.add(COMMAND_SEEK_TO_PREVIOUS)
                "next" -> commands.add(COMMAND_SEEK_TO_NEXT)
                "seek" -> commands.add(COMMAND_SEEK_IN_CURRENT_MEDIA_ITEM)
                "skip" -> commands.addAll(COMMAND_SEEK_BACK, COMMAND_SEEK_FORWARD)
                "repeat" -> commands.add(COMMAND_SET_REPEAT_MODE)
                "shuffle" -> commands.add(COMMAND_SET_SHUFFLE_MODE)
                "speed" -> commands.add(COMMAND_SET_SPEED_AND_PITCH)
            }
        }
        return commands.build()
    }

    // --- Commands of a controller ------------------------------------------

    // The session asked Dart for the item before (MpxNowPlaying): its state is
    // here already.
    override fun handleSetMediaItems(
        mediaItems: MutableList<MediaItem>,
        startIndex: Int,
        startPositionMs: Long,
    ): ListenableFuture<*> = Futures.immediateVoidFuture()

    override fun handlePrepare(): ListenableFuture<*> = Futures.immediateVoidFuture()

    override fun handleSetPlayWhenReady(playWhenReady: Boolean) =
        send(if (playWhenReady) "play" else "pause", null)

    override fun handleStop() = send("stop", null)

    override fun handleSeek(mediaItemIndex: Int, positionMs: Long, seekCommand: Int) =
        when (seekCommand) {
            COMMAND_SEEK_TO_PREVIOUS -> send("previous", null)
            COMMAND_SEEK_TO_NEXT -> send("next", null)
            COMMAND_SEEK_BACK -> send("skip", -(shown?.skipByMs ?: 0) * 1000)
            COMMAND_SEEK_FORWARD -> send("skip", (shown?.skipByMs ?: 0) * 1000)
            else -> send("seekTo", if (positionMs == C.TIME_UNSET) 0L else positionMs * 1000)
        }

    override fun handleSetRepeatMode(repeatMode: Int) =
        send(
            "setRepeat",
            when (repeatMode) {
                REPEAT_MODE_ONE -> "one"
                REPEAT_MODE_ALL -> "all"
                else -> "off"
            },
        )

    override fun handleSetShuffleModeEnabled(shuffleModeEnabled: Boolean) =
        send("setShuffled", shuffleModeEnabled)

    override fun handleSetPlaybackParameters(playbackParameters: PlaybackParameters) =
        send("setSpeed", playbackParameters.speed.toDouble())

    private companion object {
        val READING: Player.Commands =
            Player.Commands.Builder()
                .addAll(COMMAND_GET_CURRENT_MEDIA_ITEM, COMMAND_GET_TIMELINE, COMMAND_GET_METADATA)
                .build()
    }
}
