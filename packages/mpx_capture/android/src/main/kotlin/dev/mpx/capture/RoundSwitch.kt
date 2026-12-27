package dev.mpx.capture

import kotlin.math.ln
import kotlin.math.roundToInt
import kotlin.math.sqrt

/** How the file goes from one camera to the other, as the Dart side set it. */
internal class RoundChangeLook(
    /** Whether both cameras are kept open where the device can. */
    val keepsBothOpen: Boolean = true,
    /** The blur the last picture grows to while the other camera opens, as a share of the side. */
    val blur: Float = 4f / 48f * 1.15f,
    /** The new picture comes in at least this long, after a long wait. */
    val shortestRevealMs: Int = 210,
    /** And at most this long. */
    val longestRevealMs: Int = 300,
    /** How much of that time the two pictures are mixed; the new one clears up in the rest. */
    val mixShare: Float = .45f,
)

/** What one frame between two cameras shows. */
internal data class RoundSwitchFrame(
    /** The blur of the old picture, in pixels. */
    val oldBlur: Float,
    /** How much of the new picture is its blurred form, 0 to 1. */
    val newBlur: Float,
    /** How much of the new picture there is, 0 to 1. */
    val mix: Float,
    val isOver: Boolean = false,
)

/**
 * The time between two cameras of a recording: the last picture of the old one
 * blurs until the new one gives frames, then the new one comes over it blurred
 * and clears up. Times are nanoseconds of one clock.
 */
internal class RoundSwitch(
    private val look: RoundChangeLook,
    side: Int,
    expectedWaitMs: Int,
    private val startNs: Long,
) {
    private val largestBlur = look.blur * side
    private val expectedNs = maxOf(FRAME_MS, expectedWaitMs) * 1_000_000L
    private val revealMs = (look.longestRevealMs - maxOf(0, expectedWaitMs - 400) * 3 / 20)
        .coerceIn(minOf(look.shortestRevealMs, look.longestRevealMs), look.longestRevealMs)
    private val mixNs = (revealMs * look.mixShare).toLong() * 1_000_000L
    private val clearNs = revealMs * 1_000_000L - mixNs
    private var seenNs = -1L

    /** The old picture stops blurring where the new one comes. */
    private var blurAtSeen = 0f

    val hasNewFrame get() = seenNs >= 0

    /** The new camera's first frame is there at [nowNs]; how long it was waited for, in ms. */
    fun see(nowNs: Long): Int {
        if (!hasNewFrame) {
            seenNs = nowNs
            blurAtSeen = oldBlurAt(nowNs)
        }
        return ((seenNs - startNs) / 1e6f).roundToInt()
    }

    fun at(nowNs: Long): RoundSwitchFrame {
        if (!hasNewFrame) return RoundSwitchFrame(oldBlurAt(nowNs), newBlur = 1f, mix = 0f)
        val since = nowNs - seenNs
        if (since < mixNs) return RoundSwitchFrame(blurAtSeen, 1f, smoothStep(since / mixNs.toFloat()))
        val cleared = if (clearNs <= 0) 1f else smoothStep((since - mixNs) / clearNs.toFloat())
        return RoundSwitchFrame(blurAtSeen, 1 - cleared, 1f, isOver = since >= mixNs + clearNs)
    }

    /** When to draw again without a frame of a camera, in ms after [nowNs]. */
    fun nextInMs(nowNs: Long): Long {
        if (!hasNewFrame) return FRAME_MS.toLong()
        val left = mixNs + clearNs - (nowNs - seenNs)
        return minOf(LIVE_FRAME_MS, maxOf(1, (left + 999_999) / 1_000_000))
    }

    private fun oldBlurAt(nowNs: Long): Float {
        val elapsed = maxOf(0, nowNs - startNs)
        if (elapsed <= expectedNs) return largestBlur * easeOutQuart(elapsed / expectedNs.toFloat())
        val overdue = (elapsed - expectedNs) / expectedNs.toFloat()
        return largestBlur * sqrt(1 + OVERDUE_GROWTH * ln(1 + overdue))
    }

    private companion object {
        const val FRAME_MS = 33
        const val LIVE_FRAME_MS = 70L
        const val OVERDUE_GROWTH = .35f

        fun smoothStep(value: Float): Float {
            val t = value.coerceIn(0f, 1f)
            return t * t * (3 - 2 * t)
        }

        fun easeOutQuart(value: Float): Float {
            val left = 1 - value.coerceIn(0f, 1f)
            return 1 - left * left * left * left
        }
    }
}

/**
 * How long the cameras took to change lately, by direction: what the blur of
 * the next change is paced by. [read] and [write] keep it between runs.
 */
internal class RoundSwitchTimes(
    private val read: (key: String) -> String?,
    private val write: (key: String, value: String) -> Unit,
) {
    fun expectedMs(to: String): Int {
        val taken = taken(to)
        return when {
            taken.isNotEmpty() -> (taken.sum() / taken.size.toFloat()).roundToInt()
            to == "front" -> 680
            else -> 630
        }
    }

    fun add(to: String, ms: Int) = write(key(to), (taken(to) + ms.coerceIn(RANGE)).takeLast(KEPT).joinToString(","))

    private fun taken(to: String): List<Int> =
        read(key(to)).orEmpty().split(",").mapNotNull { it.toIntOrNull()?.coerceIn(RANGE) }.takeLast(KEPT)

    private fun key(to: String) = "round_switch_to_$to"

    private companion object {
        const val KEPT = 8
        val RANGE = 200..2000
    }
}

/**
 * The timestamps of the file: every camera's frames and the frames drawn
 * between two cameras on one line that only goes forward, without the pauses.
 */
internal class RoundTimeline {
    var originNs = -1L
        private set
    private var lastNs = -1L

    /** The longest time between two frames since [watch], in ns. */
    var longestGapNs = 0L
        private set

    val hasStarted get() = originNs >= 0

    fun start(nowNs: Long) {
        originNs = nowNs
    }

    fun watch() {
        longestGapNs = 0
    }

    /** Where a frame of [timeNs] goes, [cutNs] of pauses before it; null before the start. */
    fun place(timeNs: Long, cutNs: Long): Long? {
        val at = timeNs - originNs - cutNs
        if (at < 0) return null
        val placed = if (lastNs < 0) at else maxOf(at, lastNs + STEP_NS)
        if (lastNs >= 0) longestGapNs = maxOf(longestGapNs, placed - lastNs)
        lastNs = placed
        return placed
    }

    private companion object {
        // Two frames never share a timestamp of the file.
        const val STEP_NS = 1_000_000L
    }
}
