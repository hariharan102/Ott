package local.personallibrary.android.player

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Base64
import android.view.Surface
import androidx.compose.ui.unit.IntSize
import androidx.core.content.ContextCompat
import dev.jdtech.mpv.MPVLib
import java.io.File
import java.security.KeyStore
import javax.net.ssl.TrustManagerFactory
import javax.net.ssl.X509TrustManager
import kotlin.concurrent.thread
import kotlin.math.roundToInt
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Plays the films and sounds Android's own decoders cannot: DTS, WMV and the like. */
class MpvEngine(private val context: Context, private val url: String, title: String) : PlayerEngine, MPVLib.EventObserver {
    override var report: (PlayerEvent) -> Unit = {}
    override val playsInBackground = false
    override var drawnSize: IntSize? = null; private set

    private val main = Handler(Looper.getMainLooper())
    private val opening = CompletableDeferred<Film?>()
    private var mpv: MPVLib? = null
    private var shown: Surface? = null
    /** The film's picture. It stays off without a surface, because the phone's video decoder can't start without one. */
    @Volatile private var video: Int? = null
    private var playing = false
    private var time = 0.0

    // What Android asks of every player: give way to a call, stop when the headphones come out, answer their buttons.
    private val sounds = context.getSystemService(AudioManager::class.java)
    private val focus = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
        .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_MOVIE).build())
        .setOnAudioFocusChangeListener({ if (it < 0) pause() }, main).build()
    private val unplugged = object : BroadcastReceiver() { override fun onReceive(context: Context, intent: Intent) = pause() }
    private val session = MediaSession(context, "Personal Library").apply {
        setMetadata(MediaMetadata.Builder().putString(MediaMetadata.METADATA_KEY_TITLE, title).build())
        setCallback(object : MediaSession.Callback() {
            override fun onPlay() = this@MpvEngine.play()
            override fun onPause() = this@MpvEngine.pause()
            override fun onSeekTo(position: Long) = this@MpvEngine.seek(position / 1000.0)
        }, main)
        isActive = true
    }

    init {
        ContextCompat.registerReceiver(context, unplugged, IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY), ContextCompat.RECEIVER_NOT_EXPORTED)
    }

    override suspend fun open(start: Double?): Film? {
        val certificates = withContext(Dispatchers.IO) { certificates(context) }
        val mpv = MPVLib.create(context) ?: return null
        this.mpv = mpv
        // The profile comes first, so the settings after it win.
        listOf(
            "profile" to "fast", "vo" to "null", "gpu-context" to "android", "opengl-es" to "yes", "force-window" to "no",
            // The emulator's own video decoder never hands mpv a picture, so there mpv decodes by itself.
            "hwdec" to if (Build.HARDWARE == "ranchu") "no" else "mediacodec,mediacodec-copy", "ao" to "audiotrack,opensles",
            // Read ahead enough for a slow moment on the network, and no more than a phone can spare.
            "demuxer-max-bytes" to "64MiB", "demuxer-max-back-bytes" to "16MiB",
            "pause" to "yes", "keep-open" to "yes", "vid" to "no", "sid" to "no",
            // The app has its own controls and settings, and a film may not open other files or addresses.
            "config" to "no", "osc" to "no", "load-scripts" to "no", "ytdl" to "no", "input-default-bindings" to "no",
            "access-references" to "no", "sub-auto" to "no", "audio-file-auto" to "no", "cover-art-auto" to "no", "stream-lavf-o" to "max_redirects=0",
            "tls-verify" to "yes", "tls-ca-file" to certificates.path,
        ).forEach { (name, value) -> mpv.setOptionString(name, value) }
        mpv.init()
        mpv.addObserver(this)
        mpv.observeProperty("time-pos", MPVLib.MpvFormat.MPV_FORMAT_DOUBLE)
        mpv.observeProperty("duration", MPVLib.MpvFormat.MPV_FORMAT_DOUBLE)
        mpv.observeProperty("pause", MPVLib.MpvFormat.MPV_FORMAT_FLAG)
        mpv.observeProperty("paused-for-cache", MPVLib.MpvFormat.MPV_FORMAT_FLAG)
        mpv.command(arrayOf("loadfile", url, "replace", "-1", "start=${start ?: 0.0}"))
        return opening.await()?.also { drawnSize = it.picture?.let(::drawing) }
    }

    /** Sharp enough for the screen and for subtitles, and never larger than either needs. */
    private fun drawing(picture: IntSize): IntSize {
        val screen = context.resources.displayMetrics.let { maxOf(it.widthPixels, it.heightPixels) }
        val scale = minOf(maxOf(1f, 1920f / picture.width), screen.toFloat() / maxOf(picture.width, picture.height))
        return IntSize((picture.width * scale).roundToInt(), (picture.height * scale).roundToInt())
    }

    // MARK: Events, which arrive on mpv's own thread

    override fun event(eventId: Int) {
        when (eventId) {
            MPVLib.MpvEvent.MPV_EVENT_FILE_LOADED -> mpv?.let { opening.complete(film(it)) }
            MPVLib.MpvEvent.MPV_EVENT_PLAYBACK_RESTART -> (mpv?.getPropertyDouble("time-pos") ?: 0.0).let { say(PlayerEvent.Landed(it)) }
        }
    }

    override fun eventEndFile(reason: Int, error: Int) {
        if (reason == MPVLib.MpvEndFileReason.MPV_END_FILE_REASON_ERROR && !opening.complete(null)) say(PlayerEvent.Failed)
    }

    override fun eventProperty(property: String, value: Double) {
        when (property) {
            "time-pos" -> { time = value; say(PlayerEvent.Time(value)) }
            "duration" -> say(PlayerEvent.Duration(value))
        }
    }

    override fun eventProperty(property: String, value: Boolean) {
        when (property) {
            "pause" -> main.post { playing = !value; tellPhone(); report(PlayerEvent.Playing(!value)) }
            "paused-for-cache" -> say(PlayerEvent.Waiting(value))
        }
    }

    private fun say(event: PlayerEvent) { main.post { report(event) } }

    private fun tellPhone() {
        if (mpv == null) return
        session.setPlaybackState(
            PlaybackState.Builder().setActions(PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or PlaybackState.ACTION_PLAY_PAUSE or PlaybackState.ACTION_SEEK_TO)
                .setState(if (playing) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED, (time * 1000).toLong(), if (playing) 1f else 0f).build(),
        )
    }

    private fun film(mpv: MPVLib): Film {
        val audio = mutableListOf<Track>()
        val subtitles = mutableListOf<Track>()
        val forced = mutableListOf<Track>()
        var picture: IntSize? = null
        var first: Track? = null
        for (at in 0 until (mpv.getPropertyInt("track-list/count") ?: 0)) {
            fun text(key: String) = mpv.getPropertyString("track-list/$at/$key")
            fun number(key: String) = mpv.getPropertyDouble("track-list/$at/demux-$key") ?: 0.0
            val id = text("id")?.toIntOrNull() ?: continue
            val language = languageTag(text("lang"))
            val only = text("forced") == "yes"
            val track = Track(id, trackName(text("title"), language, id, only), language)
            when (text("type")) {
                "audio" -> { audio += track; if (text("selected") == "yes") first = track }
                "sub" -> if (only) forced += track else subtitles += track
                "video" -> if (picture == null) {
                    val across = (number("w") * number("par").let { if (it > 0) it else 1.0 }).roundToInt()
                    val down = number("h").roundToInt()
                    if (across > 0 && down > 0) {
                        video = id
                        picture = if (number("rotation").toInt() % 180 != 0) IntSize(down, across) else IntSize(across, down)
                    }
                }
            }
        }
        return Film(mpv.getPropertyDouble("duration") ?: 0.0, audio, subtitles + forced, first ?: audio.firstOrNull(), picture)
    }

    // MARK: Playing

    override fun play() {
        if (sounds.requestAudioFocus(focus) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED) mpv?.setPropertyBoolean("pause", false)
    }
    override fun pause() { mpv?.setPropertyBoolean("pause", true) }
    override fun seek(seconds: Double) { mpv?.command(arrayOf("seek", seconds.toString(), "absolute+exact")) }
    override fun setSpeed(speed: Float) { mpv?.setPropertyDouble("speed", speed.toDouble()) }
    override fun setMuted(muted: Boolean) { mpv?.setPropertyBoolean("mute", muted) }
    override fun chooseAudio(track: Track) { mpv?.setPropertyInt("aid", track.id) }
    override fun chooseSubtitle(track: Track?) { mpv?.setPropertyString("sid", track?.id?.toString() ?: "no") }

    override fun liftSubtitles(part: Float) { mpv?.setPropertyDouble("sub-pos", 100.0 * (1 - part)) }

    override fun attach(surface: Surface) {
        val mpv = mpv ?: return
        shown = surface
        mpv.attachSurface(surface)
        mpv.setPropertyString("force-window", "yes")
        mpv.setPropertyString("vo", "gpu")
        video?.let { mpv.setPropertyInt("vid", it) }
    }

    override fun resized(width: Int, height: Int) { mpv?.setPropertyString("android-surface-size", "${width}x$height") }

    /** Must be done with the surface before this returns, because Android then takes it away. */
    override fun detach(surface: Surface) {
        if (shown !== surface) return
        shown = null
        val mpv = mpv ?: return
        mpv.setPropertyString("vid", "no")
        mpv.setPropertyString("vo", "null")
        mpv.setPropertyString("force-window", "no")
        mpv.detachSurface()
    }

    override fun stop() {
        report = {}
        shown?.let(::detach)
        val ending = mpv
        mpv = null
        opening.complete(null)
        sounds.abandonAudioFocusRequest(focus)
        context.unregisterReceiver(unplugged)
        session.release()
        ending?.removeObserver(this)
        // mpv may need a moment to let go of the network.
        if (ending != null) thread(name = "mpv-end") { ending.destroy() }
    }

    private companion object {
        /** mpv can't use Android's list of trusted certificates as it is, so it gets a copy. */
        fun certificates(context: Context): File {
            val file = File(context.noBackupFilesDir, "certificates.pem")
            if (System.currentTimeMillis() - file.lastModified() < 7 * 86_400_000L && file.length() > 0) return file
            val factory = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm()).apply { init(null as KeyStore?) }
            val fresh = File(context.noBackupFilesDir, "certificates.new")
            fresh.writeText(factory.trustManagers.filterIsInstance<X509TrustManager>().flatMap { it.acceptedIssuers.asList() }.joinToString("") {
                "-----BEGIN CERTIFICATE-----\n${Base64.encodeToString(it.encoded, Base64.DEFAULT)}-----END CERTIFICATE-----\n"
            })
            fresh.renameTo(file)
            return file
        }
    }
}
