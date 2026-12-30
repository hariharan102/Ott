package local.personallibrary.android.player

import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.unit.IntSize
import androidx.core.content.edit
import androidx.media3.common.text.Cue
import java.io.File
import kotlin.math.abs
import local.personallibrary.android.data.Subtitles

class PlayerModel(context: Context, val engine: PlayerEngine, id: String) {
    private val settings = context.getSharedPreferences("player", Context.MODE_PRIVATE)
    /** One added file per film, kept on this phone. */
    private val stored = File(context.filesDir, "Subtitles/$id.txt")

    var time by mutableStateOf(0.0); private set
    var duration by mutableStateOf(0.0); private set
    var playing by mutableStateOf(false); private set
    var waiting by mutableStateOf(false); private set
    var failed by mutableStateOf(false); private set
    var audio by mutableStateOf(emptyList<Track>()); private set
    var subtitles by mutableStateOf(emptyList<Track>()); private set
    var chosenAudio by mutableStateOf<Track?>(null); private set
    var chosenSubtitle by mutableStateOf<Track?>(null); private set
    var added by mutableStateOf<Subtitles?>(null); private set
    var showsAdded by mutableStateOf(false); private set
    var cues by mutableStateOf(emptyList<Cue>()); private set
    var speed by mutableStateOf(1f); private set
    var muted by mutableStateOf(false); private set

    /** The picture: whole, or filling the window, and then zoomed and moved by hand. */
    var picture by mutableStateOf<IntSize?>(null); private set
    var fills by mutableStateOf(false)
    var zoom by mutableStateOf(1f); private set
    var pan by mutableStateOf(Offset.Zero); private set
    var room = Size.Zero
        set(value) { field = value; move(Offset.Zero) }

    private var target: Double? = null

    init { engine.report = ::receive }

    private fun receive(event: PlayerEvent) {
        when (event) {
            is PlayerEvent.Time -> if (target == null) time = event.seconds
            is PlayerEvent.Duration -> duration = event.seconds
            is PlayerEvent.Playing -> playing = event.on
            is PlayerEvent.Waiting -> waiting = event.on
            is PlayerEvent.Lines -> cues = event.cues
            is PlayerEvent.Landed -> target?.let { if (abs(event.seconds - it) < 1.5) target = null }
            PlayerEvent.Failed -> failed = true
        }
    }

    suspend fun load(start: Double?) {
        val film = engine.open(start)
        if (film == null) { failed = true; return }
        duration = film.duration
        audio = film.audio
        subtitles = film.subtitles
        picture = film.picture
        // The languages picked last time are picked again wherever a film has them.
        (remembered(AUDIO, audio) ?: film.defaultAudio)?.let { chooseAudio(it, remember = false) }
        chooseSubtitle(remembered(SUBTITLES, subtitles), remember = false)
        added = if (stored.exists()) Subtitles.parse(stored.readBytes()) else null
        if (added != null && chosenSubtitle == null) showsAdded = true
        if (start != null) time = start
        waiting = false
    }

    // MARK: Playing

    fun play() = engine.play()
    fun pause() = engine.pause()
    fun stop() = engine.stop()

    fun togglePlay() {
        if (playing) return pause()
        if (duration > 0 && time >= duration - 0.5) seek(0.0)
        play()
    }

    /** Skips add up, so three quick taps move thirty seconds. */
    fun skip(seconds: Double) = seek((target ?: time) + seconds)

    fun seek(seconds: Double) {
        val new = (if (duration > 0) minOf(seconds, duration - 0.1) else seconds).coerceAtLeast(0.0)
        target = new
        time = new
        engine.seek(new)
    }

    fun chooseSpeed(new: Float) { speed = new; engine.setSpeed(new) }
    fun toggleMuted() { muted = !muted; engine.setMuted(muted) }

    // MARK: Languages

    fun chooseAudio(track: Track, remember: Boolean = true) {
        engine.chooseAudio(track)
        chosenAudio = track
        if (remember) settings.edit { putString(AUDIO, track.language) }
    }

    fun chooseSubtitle(track: Track?, remember: Boolean = true) {
        engine.chooseSubtitle(track)
        chosenSubtitle = track
        showsAdded = false
        cues = emptyList()
        if (remember) settings.edit { putString(SUBTITLES, track?.language) }
    }

    fun showAdded() { chooseSubtitle(null, remember = false); showsAdded = true }

    /** False when there are no subtitles in it. */
    fun add(data: ByteArray): Boolean {
        val parsed = Subtitles.parse(data) ?: return false
        stored.parentFile?.mkdirs()
        stored.writeBytes(data)
        added = parsed
        showAdded()
        return true
    }

    val addedLine get() = if (showsAdded) added?.textAt(time) else null

    private fun remembered(key: String, tracks: List<Track>) = settings.getString(key, null)?.let { tag -> tracks.firstOrNull { it.language == tag } }

    // MARK: Picture

    fun zoomTo(value: Float) {
        zoom = value.coerceIn(1f, 5f).let { if (it < 1.02f) 1f else it }
        move(Offset.Zero)
    }

    /** Moves a zoomed picture, never past its own edge. */
    fun move(by: Offset) {
        val across = room.width * (zoom - 1) / 2
        val down = room.height * (zoom - 1) / 2
        pan = Offset((pan.x + by.x).coerceIn(-across, across), (pan.y + by.y).coerceIn(-down, down))
    }

    private companion object {
        const val AUDIO = "audio-language"
        const val SUBTITLES = "subtitle-language"
    }
}
