package dev.mpx.player

/** A volume on its way, evenly over time. The caller brings the clock. */
internal class VolumeRamp(level: Float) {
    private var from = level
    private var to = level
    private var startMs = 0L
    private var overMs = 0L

    /** Sets off from the level reached at [nowMs] to [level]. */
    fun goTo(level: Float, overMs: Long, nowMs: Long) {
        from = at(nowMs)
        to = level
        startMs = nowMs
        this.overMs = overMs
    }

    /** The level at [nowMs]. */
    fun at(nowMs: Long): Float =
        if (isOver(nowMs)) to else from + (to - from) * (nowMs - startMs) / overMs

    /** Whether it stands at its aim at [nowMs]. */
    fun isOver(nowMs: Long): Boolean = nowMs - startMs >= overMs
}
