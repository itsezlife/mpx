package dev.mpx.player

import androidx.annotation.OptIn
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.CommandButton

/**
 * One button of the entry: [control] is what it belongs to, [command] with
 * [value] what a press asks for.
 */
internal data class NowPlayingButton(
    val control: String,
    val key: String,
    val title: String,
    val icon: Int,
    val command: String,
    val value: Any? = null,
) {
    /** Whether the system draws it by itself, from what the session can do. */
    val isStandard get() = control == "playPause" || control == "previous" || control == "next"

    companion object {
        /** The buttons of [look] that [shown] offers, in their order. */
        @OptIn(UnstableApi::class)
        fun of(shown: NowPlayingShown, look: NowPlayingLook): List<NowPlayingButton> =
            look.buttons.filter { it in shown.controls }.flatMap { control ->
                fun button(word: String, icon: Int, command: String, value: Any? = null) =
                    NowPlayingButton(
                        control = control,
                        key = if (control == "skip") word else control,
                        title = look.words[word] ?: word,
                        icon = icon,
                        command = command,
                        value = value,
                    )
                when (control) {
                    "playPause" ->
                        listOf(
                            if (shown.isOn) button("pause", CommandButton.ICON_PAUSE, "pause")
                            else button("play", CommandButton.ICON_PLAY, "play"),
                        )
                    "stop" -> listOf(button("stop", CommandButton.ICON_STOP, "stop"))
                    "previous" -> listOf(button("previous", CommandButton.ICON_PREVIOUS, "previous"))
                    "next" -> listOf(button("next", CommandButton.ICON_NEXT, "next"))
                    "skip" ->
                        listOf(
                            button("back", CommandButton.ICON_SKIP_BACK, "skip", -shown.skipByMs * 1000),
                            button("forward", CommandButton.ICON_SKIP_FORWARD, "skip", shown.skipByMs * 1000),
                        )
                    "shuffle" ->
                        listOf(
                            button(
                                "shuffle",
                                if (shown.isShuffled) CommandButton.ICON_SHUFFLE_ON
                                else CommandButton.ICON_SHUFFLE_OFF,
                                "setShuffled",
                                !shown.isShuffled,
                            ),
                        )
                    "repeat" -> {
                        val (icon, next) =
                            when (shown.repeat) {
                                "all" -> CommandButton.ICON_REPEAT_ALL to "one"
                                "one" -> CommandButton.ICON_REPEAT_ONE to "off"
                                else -> CommandButton.ICON_REPEAT_OFF to "all"
                            }
                        listOf(button("repeat", icon, "setRepeat", next))
                    }
                    else -> emptyList()
                }
            }
    }
}
