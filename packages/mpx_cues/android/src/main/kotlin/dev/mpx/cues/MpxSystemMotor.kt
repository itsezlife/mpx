package dev.mpx.cues

import android.annotation.SuppressLint
import android.annotation.TargetApi
import android.content.Context
import android.media.AudioAttributes
import android.os.Build
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings

/** The device's motor, driven as touch feedback. */
// The permission is this plugin's own.
@SuppressLint("MissingPermission")
internal class MpxSystemMotor(private val context: Context) : MpxHapticMotor {
    @Suppress("DEPRECATION")
    private val vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        (context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager).defaultVibrator
    } else {
        context.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
    }
    private val known = HashMap<List<String>, Boolean>()

    // From Android 13 on the system holds touch feedback to the user's setting
    // by itself; before, a vibration of an app's own went past the switch.
    @Suppress("DEPRECATION")
    override val isOn: Boolean
        get() = vibrator.hasVibrator() &&
            (
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU ||
                    Settings.System.getInt(context.contentResolver, Settings.System.HAPTIC_FEEDBACK_ENABLED, 1) != 0
                )

    override fun has(tier: MpxHapticTier): Boolean = when (tier) {
        MpxHapticTier.primitives -> Build.VERSION.SDK_INT >= Build.VERSION_CODES.R
        MpxHapticTier.predefined -> Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q
        MpxHapticTier.waveform ->
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && vibrator.hasAmplitudeControl()
        MpxHapticTier.pulse -> true
    }

    override fun has(primitives: List<String>): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && known.getOrPut(primitives) {
            val ids = primitives.map { PRIMITIVES[it] ?: return@getOrPut false }
            vibrator.areAllPrimitivesSupported(*ids.toIntArray())
        }

    @TargetApi(Build.VERSION_CODES.R)
    override fun touch(primitives: List<MpxHapticTouch>) {
        val composition = VibrationEffect.startComposition()
        for (touch in primitives) {
            composition.addPrimitive(PRIMITIVES.getValue(touch.primitive), touch.scale, touch.after)
        }
        play(composition.compose())
    }

    @TargetApi(Build.VERSION_CODES.Q)
    override fun predefined(effect: String) = play(VibrationEffect.createPredefined(EFFECTS.getValue(effect)))

    @TargetApi(Build.VERSION_CODES.O)
    override fun waveform(timings: LongArray, amplitudes: IntArray) =
        play(VibrationEffect.createWaveform(timings, amplitudes, -1))

    @Suppress("DEPRECATION")
    override fun pattern(timings: LongArray, amplitudes: IntArray) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            // A motor without strengths takes any above 0 for on.
            waveform(timings, amplitudes)
        } else {
            vibrator.vibrate(MpxOnOff.of(timings, amplitudes), -1, TOUCH)
        }
    }

    @Suppress("DEPRECATION")
    override fun pulse(milliseconds: Long) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            play(VibrationEffect.createOneShot(milliseconds, VibrationEffect.DEFAULT_AMPLITUDE))
        } else {
            vibrator.vibrate(milliseconds, TOUCH)
        }
    }

    @Suppress("DEPRECATION")
    @TargetApi(Build.VERSION_CODES.O)
    private fun play(effect: VibrationEffect) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            vibrator.vibrate(effect, VibrationAttributes.createForUsage(VibrationAttributes.USAGE_TOUCH))
        } else {
            vibrator.vibrate(effect, TOUCH)
        }
    }

    private companion object {
        /** What touch feedback was called before it had a name of its own. */
        val TOUCH: AudioAttributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()

        // The numbers are those of Android 11 and 12; an older one never sees
        // them.
        @SuppressLint("InlinedApi")
        val PRIMITIVES = mapOf(
            "click" to VibrationEffect.Composition.PRIMITIVE_CLICK,
            "thud" to VibrationEffect.Composition.PRIMITIVE_THUD,
            "spin" to VibrationEffect.Composition.PRIMITIVE_SPIN,
            "quickRise" to VibrationEffect.Composition.PRIMITIVE_QUICK_RISE,
            "slowRise" to VibrationEffect.Composition.PRIMITIVE_SLOW_RISE,
            "quickFall" to VibrationEffect.Composition.PRIMITIVE_QUICK_FALL,
            "tick" to VibrationEffect.Composition.PRIMITIVE_TICK,
            "lowTick" to VibrationEffect.Composition.PRIMITIVE_LOW_TICK,
        )

        @SuppressLint("InlinedApi")
        val EFFECTS = mapOf(
            "click" to VibrationEffect.EFFECT_CLICK,
            "doubleClick" to VibrationEffect.EFFECT_DOUBLE_CLICK,
            "tick" to VibrationEffect.EFFECT_TICK,
            "heavyClick" to VibrationEffect.EFFECT_HEAVY_CLICK,
        )
    }
}
