package dev.mpx.mpx_player_example

import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioFocusRequest
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTimestamp
import android.media.AudioTrack
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import androidx.annotation.RequiresApi
import dev.mpx.core.MpxSoundOutputs
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlin.math.PI
import kotlin.math.sin

/**
 * The native side of `SoundProbe` (`package:mpx_core/testing.dart`), in this
 * example alone: what an arbiter's hand does, bare, with a clock on it.
 *
 * An interruption is a real one: a second focus request of this app takes the
 * focus from the first. A pulled headset is made up, since only the system may
 * tell of it; by hand it is real. Every track plays at volume 0, so the whole
 * output runs and nothing is heard. The app asks for no permission: a call
 * that wants one says so in the facts.
 */
internal class SoundProbe(private val activity: Activity, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(messenger, "dev.mpx.sound_probe")
    private val audio = activity.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val main = Handler(Looper.getMainLooper())

    /** The platform's calls run on the first, what it tells comes on the second. */
    private val calls = handler("dev.mpx.sound_probe.calls")
    private val events = handler("dev.mpx.sound_probe.events")

    private val tone = ProbeTone()
    private val focusHeard = ArrayList<Int>()

    @Volatile private var trip: Trip? = null

    private class Trip(val event: String, val natively: Boolean) {
        @Volatile var eventAt = 0L

        @Volatile var pausedAt = 0L

        @Volatile var silentAt = 0L
    }

    private val focusListener =
        AudioManager.OnAudioFocusChangeListener { change ->
            synchronized(focusHeard) { focusHeard.add(change) }
            if (change == AudioManager.AUDIOFOCUS_LOSS_TRANSIENT ||
                change == AudioManager.AUDIOFOCUS_LOSS
            ) {
                heard("interruption")
            }
        }

    private val noisy =
        object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                if (intent.action == AudioManager.ACTION_AUDIO_BECOMING_NOISY) heard("outputGone")
            }
        }

    init {
        channel.setMethodCallHandler(this)
        val filter = IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            activity.registerReceiver(noisy, filter, null, events, Context.RECEIVER_NOT_EXPORTED)
        } else {
            activity.registerReceiver(noisy, filter, null, events)
        }
    }

    fun close() {
        channel.setMethodCallHandler(null)
        activity.unregisterReceiver(noisy)
        output?.let(MpxSoundOutputs::remove)
        tone.stop()
        calls.looper.quitSafely()
        events.looper.quitSafely()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method == "now") return result.success(now())
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return result.notImplemented()
        when (call.method) {
            "apply" -> answer(result) {
                val start = now()
                val given = apply(call.argument<String>("rest") == null)
                mapOf(
                    "given" to given,
                    "took" to now() - start,
                    "onMain" to (Looper.myLooper() == Looper.getMainLooper()),
                )
            }
            "play" -> answer(result) {
                tone.play()
                null
            }
            "pause" -> {
                pause()
                result.success(null)
            }
            "provoke" -> provoke(call, result)
            "sample" -> {
                val askedAt = (call.arguments as Number).toLong()
                answer(result) { firstFrameOfSample() - askedAt }
            }
            "platform" -> answer(result) { platform() }
            "background" -> background(result)
            "post" -> answer(result) {
                // Into a main thread that is blocked for so many milliseconds.
                val stall = call.argument<Int>("stall") ?: 0
                if (stall > 0) {
                    main.post { Thread.sleep(stall.toLong()) }
                    Thread.sleep(50)
                }
                post(call.argument<String>("event")!!, call.argument<Boolean>("began") != false)
                null
            }
            "output" -> result.success(makeOutput())
            "outputPaused" -> result.success(outputPausedAt != 0L)
            "outputUsage" -> result.success(outputUsage)
            "talksThrough" -> result.success(
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) audio.communicationDevice?.type else null,
            )
            "stalledTrip" -> answer(result) { stalledTrip() }
            "dispose" -> answer(result) {
                tone.stop()
                apply(false)
                null
            }
            else -> result.notImplemented()
        }
    }

    /** Runs [work] on the queue and answers with what it gives. */
    private fun answer(result: MethodChannel.Result, work: () -> Any?) {
        calls.post {
            val outcome = runCatching(work)
            main.post {
                outcome.fold(result::success) { result.error("probe", it.toString(), null) }
            }
        }
    }

    // Events

    @RequiresApi(Build.VERSION_CODES.O)
    private fun provoke(call: MethodCall, result: MethodChannel.Result) {
        val event = call.argument<String>("event")!!
        val trip = Trip(event, call.argument<Boolean>("natively") == true)
        this.trip = trip
        val waits = call.argument<Number>("waits")?.toLong()
        val rival = focusRequest(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT, AudioAttributes.USAGE_ALARM) {}
        if (waits == null) {
            val after = (call.argument<Number>("after") ?: 0).toLong() / 1000
            // Not from the queue the listener is told on.
            calls.postDelayed({
                if (event == "interruption") {
                    audio.requestAudioFocus(rival)
                } else {
                    events.post { heard(event) }
                }
            }, after)
        }
        val limit = now() + (waits ?: 5_000_000)
        Thread {
            while (trip.silentAt == 0L && (trip.eventAt != 0L || now() < limit)) Thread.sleep(2)
            Thread.sleep(50)
            this.trip = null
            audio.abandonAudioFocusRequest(rival)
            main.post {
                if (trip.silentAt == 0L) {
                    result.success(null)
                } else {
                    if (!trip.natively && event == "interruption") {
                        channel.invokeMethod("ended", event)
                    }
                    result.success(
                        mapOf(
                            "event" to event,
                            "paused" to trip.pausedAt - trip.eventAt,
                            "silent" to trip.silentAt - trip.eventAt,
                        ),
                    )
                }
            }
        }.start()
    }

    private fun heard(event: String) {
        val trip = trip ?: return
        if (trip.event != event || trip.eventAt != 0L) return
        trip.eventAt = now()
        if (trip.natively) pause() else main.post { channel.invokeMethod("began", event) }
    }

    private fun pause() {
        val at = now()
        val silentAt = tone.pause()
        trip?.let {
            it.pausedAt = at
            it.silentAt = silentAt
        }
    }

    // The hand itself, from outside: another request of this app takes the
    // focus from it, as another app's would.

    private var output: Long? = null

    @Volatile private var outputPausedAt = 0L

    @Volatile private var outputUsage = ""
    private val rivals = HashMap<String, AudioFocusRequest>()

    private fun makeOutput(): Long {
        output?.let(MpxSoundOutputs::remove)
        outputPausedAt = 0L
        return MpxSoundOutputs.add(pause = { outputPausedAt = now() }, attributes = { outputUsage = it.usage })
            .also { output = it }
    }

    @RequiresApi(Build.VERSION_CODES.O)
    private fun post(event: String, began: Boolean) {
        if (!began) {
            rivals.remove(event)?.let(audio::abandonAudioFocusRequest)
            return
        }
        val gain = when (event) {
            "lostForGood" -> AudioManager.AUDIOFOCUS_GAIN
            "lostBriefly" -> AudioManager.AUDIOFOCUS_GAIN_TRANSIENT
            "duckRequest" -> AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK
            else -> error("only the system can tell of $event")
        }
        val rival = rivals.getOrPut(event) { focusRequest(gain, AudioAttributes.USAGE_MEDIA) {} }
        audio.requestAudioFocus(rival)
    }

    /** From a short loss to the armed pause while the main thread is blocked. */
    @RequiresApi(Build.VERSION_CODES.O)
    private fun stalledTrip(): Long? {
        outputPausedAt = 0L
        main.post { Thread.sleep(300) }
        Thread.sleep(50)
        val start = now()
        post("lostBriefly", began = true)
        waitFor(200) { outputPausedAt != 0L }
        val took = if (outputPausedAt == 0L) null else outputPausedAt - start
        post("lostBriefly", began = false)
        Thread.sleep(400)
        return took
    }

    // Focus

    private val shared by lazy { focusRequest(AudioManager.AUDIOFOCUS_GAIN, AudioAttributes.USAGE_MEDIA, focusListener::onAudioFocusChange) }

    @RequiresApi(Build.VERSION_CODES.O)
    private fun focusRequest(gain: Int, usage: Int, told: (Int) -> Unit): AudioFocusRequest =
        AudioFocusRequest.Builder(gain)
            .setAudioAttributes(attributes(usage))
            .setOnAudioFocusChangeListener({ told(it) }, events)
            .build()

    @RequiresApi(Build.VERSION_CODES.O)
    private fun apply(hold: Boolean): Boolean =
        if (hold) {
            audio.requestAudioFocus(shared) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        } else {
            audio.abandonAudioFocusRequest(shared)
            true
        }

    // The platform's own calls

    private val facts = LinkedHashMap<String, String>()
    private val figures = LinkedHashMap<String, MutableList<Long>>()

    private fun figure(name: String, value: Long) {
        figures.getOrPut(name) { ArrayList() }.add(value)
    }

    @RequiresApi(Build.VERSION_CODES.O)
    private fun platform(): Map<String, Any> {
        facts.clear()
        figures.clear()
        facts["device"] = "${Build.MANUFACTURER} ${Build.MODEL}"
        facts["system"] = "Android ${Build.VERSION.RELEASE}, API ${Build.VERSION.SDK_INT}"
        measureFocus()
        measureSharedFocus()
        for ((name, usage) in USAGES) {
            facts["volume slider of $name"] =
                STREAMS[attributes(usage).volumeControlStream] ?: "another"
        }
        measureEarpiece()
        return mapOf("facts" to facts, "figures" to figures)
    }

    @RequiresApi(Build.VERSION_CODES.O)
    private fun measureFocus() {
        repeat(20) {
            val start = now()
            apply(true)
            val held = now()
            apply(false)
            figure("focus: request", held - start)
            figure("focus: abandon", now() - held)
        }
        repeat(10) {
            var toldAt = 0L
            val holder = focusRequest(AudioManager.AUDIOFOCUS_GAIN, AudioAttributes.USAGE_MEDIA) {
                if (toldAt == 0L) toldAt = now()
            }
            val rival = focusRequest(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT, AudioAttributes.USAGE_ALARM) {}
            audio.requestAudioFocus(holder)
            val start = now()
            audio.requestAudioFocus(rival)
            waitFor(1000) { toldAt != 0L }
            if (toldAt != 0L) figure("focus: taken to told", toldAt - start)
            audio.abandonAudioFocusRequest(rival)
            audio.abandonAudioFocusRequest(holder)
        }
    }

    /** One listener, asked for music, then for speech while it still holds. */
    @RequiresApi(Build.VERSION_CODES.O)
    private fun measureSharedFocus() {
        val told = ArrayList<Int>()
        val music = focusRequest(AudioManager.AUDIOFOCUS_GAIN, AudioAttributes.USAGE_MEDIA) {
            synchronized(told) { told.add(it) }
        }
        val speech = AudioFocusRequest.Builder(music)
            .setAudioAttributes(attributes(AudioAttributes.USAGE_VOICE_COMMUNICATION))
            .build()
        val first = audio.requestAudioFocus(music)
        Thread.sleep(200)
        synchronized(told) { told.clear() }
        val second = audio.requestAudioFocus(speech)
        Thread.sleep(500)
        facts["one focus, a second kind asked with the same listener"] =
            "answers $first and $second, the listener told ${synchronized(told) { told.toList() }}"
        audio.abandonAudioFocusRequest(speech)
        val left = audio.abandonAudioFocusRequest(music)
        facts["one focus, given back twice"] = "the second answer is $left"
    }

    /** Where a voice is heard by its usage alone, by the mode, by the device. */
    private fun measureEarpiece() {
        val speaker = AudioDeviceInfo.TYPE_BUILTIN_SPEAKER
        val earpiece = AudioDeviceInfo.TYPE_BUILTIN_EARPIECE
        if (audio.getDevices(AudioManager.GET_DEVICES_OUTPUTS).none { it.type == earpiece }) {
            facts["earpiece"] = "this device has none"
            return
        }
        for ((name, usage) in listOf(
            "media" to AudioAttributes.USAGE_MEDIA,
            "voice communication" to AudioAttributes.USAGE_VOICE_COMMUNICATION,
        )) {
            for (way in listOf("alone", "mode", "device")) {
                if (way == "device" && Build.VERSION.SDK_INT < Build.VERSION_CODES.S) continue
                val track = ProbeTone(usage)
                try {
                    track.play()
                    Thread.sleep(300)
                    val before = track.routedTo
                    val start = now()
                    val answer = when (way) {
                        "mode" -> {
                            audio.mode = AudioManager.MODE_IN_COMMUNICATION
                            "mode ${audio.mode}"
                        }
                        "device" -> "answered ${useEarpiece()}"
                        else -> "nothing asked"
                    }
                    val arrived = waitFor(1500) { track.routedTo == earpiece }
                    if (arrived && way != "alone") {
                        figure("earpiece, $name, $way: routed", now() - start)
                    }
                    facts["earpiece, $name, $way"] =
                        "$answer, device type $before then ${track.routedTo}"
                    val back = now()
                    release(way)
                    if (arrived && waitFor(1500) { track.routedTo == speaker }) {
                        figure("earpiece, $name, $way: back at the speaker", now() - back)
                    }
                } catch (error: RuntimeException) {
                    facts["earpiece, $name, $way"] = error.toString()
                    release(way)
                } finally {
                    track.stop()
                }
            }
        }
        facts["device types"] = "1 is the earpiece, 2 the speaker"
    }

    @RequiresApi(Build.VERSION_CODES.S)
    private fun useEarpiece(): Boolean =
        audio.availableCommunicationDevices
            .firstOrNull { it.type == AudioDeviceInfo.TYPE_BUILTIN_EARPIECE }
            ?.let(audio::setCommunicationDevice) ?: false

    private fun release(way: String) {
        if (way == "mode") audio.mode = AudioManager.MODE_NORMAL
        if (way == "device" && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            audio.clearCommunicationDevice()
        }
    }

    /** Waits for the app to leave the screen, then asks for the focus there. */
    @RequiresApi(Build.VERSION_CODES.O)
    private fun background(result: MethodChannel.Result) {
        Thread {
            val left = waitFor(60_000) { !activity.hasWindowFocus() }
            Thread.sleep(3000)
            val answers = listOf("silent", "with sound going on").map { how ->
                if (how != "silent") tone.play()
                val request = focusRequest(AudioManager.AUDIOFOCUS_GAIN, AudioAttributes.USAGE_MEDIA) {}
                val answer = audio.requestAudioFocus(request)
                audio.abandonAudioFocusRequest(request)
                "$how: $answer"
            }
            tone.pause()
            main.post {
                result.success(
                    if (left) {
                        "API ${Build.VERSION.SDK_INT}, target " +
                            "${activity.applicationInfo.targetSdkVersion}, " +
                            "${answers.joinToString()} (1 is granted, 0 refused)"
                    } else {
                        null
                    },
                )
            }
        }.start()
    }

    // The sample

    /** Plays 50 ms and gives when its first frame left. */
    private fun firstFrameOfSample(): Long {
        val samples = sine(RATE / 20)
        val track = AudioTrack.Builder()
            .setAudioAttributes(attributes(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION))
            .setAudioFormat(FORMAT)
            .setTransferMode(AudioTrack.MODE_STATIC)
            .setBufferSizeInBytes(samples.size * 2)
            .apply {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    setPerformanceMode(AudioTrack.PERFORMANCE_MODE_LOW_LATENCY)
                }
            }
            .build()
        track.setVolume(0f)
        track.write(samples, 0, samples.size)
        val stamp = AudioTimestamp()
        track.play()
        var leftAt = 0L
        waitFor(1000) {
            if (track.getTimestamp(stamp) && stamp.framePosition > 0) {
                leftAt = stamp.nanoTime / 1000 - stamp.framePosition * 1_000_000 / RATE
            }
            leftAt != 0L
        }
        track.release()
        check(leftAt != 0L) { "the sample gave no time stamp" }
        return leftAt
    }

    private companion object {
        const val RATE = 48000

        val FORMAT: AudioFormat = AudioFormat.Builder()
            .setSampleRate(RATE)
            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
            .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
            .build()

        val USAGES = listOf(
            "media" to AudioAttributes.USAGE_MEDIA,
            "a short sound (sonification)" to AudioAttributes.USAGE_ASSISTANCE_SONIFICATION,
            "a notification" to AudioAttributes.USAGE_NOTIFICATION,
            "voice communication" to AudioAttributes.USAGE_VOICE_COMMUNICATION,
        )

        val STREAMS = mapOf(
            AudioManager.STREAM_VOICE_CALL to "call",
            AudioManager.STREAM_SYSTEM to "system",
            AudioManager.STREAM_RING to "ring",
            AudioManager.STREAM_MUSIC to "media",
            AudioManager.STREAM_ALARM to "alarm",
            AudioManager.STREAM_NOTIFICATION to "notification",
            AudioManager.USE_DEFAULT_STREAM_TYPE to "whichever is active",
        )

        fun now(): Long = System.nanoTime() / 1000

        fun attributes(usage: Int): AudioAttributes = AudioAttributes.Builder().setUsage(usage).build()

        fun handler(name: String): Handler = Handler(HandlerThread(name).apply { start() }.looper)

        fun sine(frames: Int): ShortArray =
            ShortArray(frames) { (sin(it * 440 * 2 * PI / RATE) * 6000).toInt().toShort() }

        /** Whether [done] came true within [limit] milliseconds. */
        fun waitFor(limit: Long, done: () -> Boolean): Boolean {
            val end = now() + limit * 1000
            while (!done()) {
                if (now() > end) return false
                Thread.sleep(1)
            }
            return true
        }
    }

    /**
     * A tone fed by a thread of its own, on a new track each time: the time
     * stamps of one that was paused before are not to be told from new ones.
     */
    private class ProbeTone(private val usage: Int = AudioAttributes.USAGE_MEDIA) {
        private val size =
            AudioTrack.getMinBufferSize(
                RATE,
                AudioFormat.CHANNEL_OUT_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
            )

        @Volatile private var track: AudioTrack? = null

        private fun newTrack(): AudioTrack =
            AudioTrack.Builder()
                .setAudioAttributes(attributes(usage))
                .setAudioFormat(FORMAT)
                .setBufferSizeInBytes(size)
                .build()
                .apply { setVolume(0f) }

        @Volatile private var feeds = false
        private var feeder: Thread? = null

        val routedTo: Int? get() = track?.routedDevice?.type

        /** Starts it and waits until it is out. */
        fun play() {
            if (feeds) return
            feeds = true
            val track = newTrack().also { this.track = it }
            track.play()
            feeder = Thread {
                // A second of whole periods, so it repeats without a step.
                val second = sine(RATE)
                var at = 0
                while (feeds) {
                    val written = track.write(second, at, minOf(480, RATE - at))
                    if (written < 0) break
                    at = (at + written) % RATE
                }
            }.apply { start() }
            val stamp = AudioTimestamp()
            waitFor(2000) { track.getTimestamp(stamp) && stamp.framePosition > 0 }
        }

        /** Pauses it and gives when the last frame the mixer took left. */
        fun pause(): Long {
            val track = track
            if (!feeds || track == null) return now()
            feeds = false
            val stamp = AudioTimestamp()
            val told = track.getTimestamp(stamp)
            track.pause()
            val paused = now()
            feeder?.join(500)
            val head = track.playbackHeadPosition.toLong()
            track.release()
            this.track = null
            if (!told) return paused
            return stamp.nanoTime / 1000 + (head - stamp.framePosition) * 1_000_000 / RATE
        }

        fun stop() {
            pause()
        }
    }
}
