package local.personallibrary.android.player

import android.view.Surface
import androidx.compose.ui.unit.IntSize
import androidx.media3.common.text.Cue
import java.util.Locale

/** One audio or subtitle track, whichever engine found it. */
data class Track(
    val id: Int,
    val name: String,
    /** A short tag such as "en" or "ta", the same for every engine, so a choice carries over between films. */
    val language: String?,
)

class Film(
    val duration: Double,
    val audio: List<Track>,
    val subtitles: List<Track>,
    val defaultAudio: Track?,
    /** The picture with square pixels, or null for sound alone. */
    val picture: IntSize?,
)

sealed interface PlayerEvent {
    data class Time(val seconds: Double) : PlayerEvent
    data class Duration(val seconds: Double) : PlayerEvent
    data class Playing(val on: Boolean) : PlayerEvent
    data class Waiting(val on: Boolean) : PlayerEvent
    data class Landed(val seconds: Double) : PlayerEvent
    data class Lines(val cues: List<Cue>) : PlayerEvent
    data object Failed : PlayerEvent
}

/** What plays a film. Android's own decoders are used wherever they can, and mpv for the rest. Called on the main thread. */
interface PlayerEngine {
    var report: (PlayerEvent) -> Unit

    /** Whether sound may go on with the app out of sight. */
    val playsInBackground: Boolean

    /** The size to draw at, or null when the engine sees to that itself. */
    val drawnSize: IntSize?

    /** Opens the film, paused. Null means this engine cannot play it. */
    suspend fun open(start: Double?): Film?
    fun play()
    fun pause()
    fun seek(seconds: Double)
    fun setSpeed(speed: Float)
    fun setMuted(muted: Boolean)
    fun chooseAudio(track: Track)
    fun chooseSubtitle(track: Track?)

    /** Keeps the subtitles this engine draws itself clear of the controls, by this part of the picture's height. */
    fun liftSubtitles(part: Float) {}
    fun attach(surface: Surface)
    fun resized(width: Int, height: Int)
    fun detach(surface: Surface)
    fun stop()
}

// The older three-letter codes MKV files still use, which Java does not know.
private val oldCodes = mapOf(
    "alb" to "sq", "arm" to "hy", "baq" to "eu", "bur" to "my", "chi" to "zh", "cze" to "cs", "dut" to "nl", "fre" to "fr", "geo" to "ka",
    "ger" to "de", "gre" to "el", "ice" to "is", "mac" to "mk", "mao" to "mi", "may" to "ms", "per" to "fa", "rum" to "ro", "slo" to "sk",
    "tib" to "bo", "wel" to "cy",
)
private val shortCodes by lazy {
    Locale.getISOLanguages().mapNotNull { short -> runCatching { Locale(short).isO3Language to short }.getOrNull() }.toMap()
}

/** "eng", "fre" and "ta-IN" become "en", "fr" and "ta". */
fun languageTag(code: String?): String? {
    if (code.isNullOrEmpty() || code == "und") return null
    val base = code.split('-', '_').first().lowercase()
    return oldCodes[base] ?: shortCodes[base] ?: base
}

fun trackName(title: String?, language: String?, number: Int, forced: Boolean): String {
    val spoken = language?.let { Locale.forLanguageTag(it).getDisplayLanguage(Locale.getDefault()) }?.ifEmpty { null }
    var name = title?.ifEmpty { null } ?: spoken ?: "Track $number"
    if (spoken != null && !name.contains(spoken, ignoreCase = true)) name = "$spoken ($name)"
    if (forced && !name.contains("forced", ignoreCase = true)) name += " (forced)"
    return name
}
