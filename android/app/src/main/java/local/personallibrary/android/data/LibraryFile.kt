package local.personallibrary.android.data

import kotlin.math.roundToInt
import kotlin.time.Instant
import kotlinx.serialization.Serializable

@Serializable
data class LibraryFile(
    val id: String,
    val name: String,
    val size: Long,
    val type: String,
    val modified: Instant,
    /** When a picture was chosen for this file, or null when the app picks a frame itself. */
    val thumbnail: Instant? = null,
) {
    val isVideo get() = type.startsWith("video/")
    val isImage get() = type.startsWith("image/")
    val isAudio get() = type.startsWith("audio/")
    val isPlayable get() = isVideo || isAudio
    val format get() = name.substringAfterLast('.', "").uppercase()
    val formattedSize get() = sizeText(size)
    val title get() = if (isVideo) movieTitle(name) else name.stem()

    /** Files Android's own player never opens, so the app doesn't spend a download finding out. */
    val needsMpv get() = format in setOf("WMV", "OGV")

    /** Whether Android can take a still from it. */
    val hasFrame get() = isVideo && format !in setOf("WMV", "OGV", "AVI", "FLV")
    val hasPicture get() = isImage || thumbnail != null || hasFrame
}

private fun String.stem() = substringBeforeLast('.').ifEmpty { this }

private val site = Regex("""^www\.\S+\s*-\s*""", RegexOption.IGNORE_CASE)
private val release = Regex(
    """\b(2160p|1080p|720p|480p|4k|uhd|web[ -]?dl|web[ -]?rip|blu[ -]?ray|b[dr]rip|hdrip|dvdrip|[xh] ?26[45]|hevc)\b""",
    RegexOption.IGNORE_CASE,
)
private val year = Regex("""\b(19|20)\d{2}\b""")

/** "The.Long.Night.2024.1080p.WEB-DL.mkv" reads "The Long Night". A name without release tags keeps every word. */
fun movieTitle(name: String): String {
    val stem = name.stem()
    var words = stem.replace(site, "").replace(Regex("[._]+"), " ")
    release.find(words)?.let { tag ->
        words = words.take(tag.range.first)
        year.findAll(words).lastOrNull()?.takeIf { it.range.first > 0 }?.let { words = words.take(it.range.first) }
    }
    return words.trim(' ', '-', '(', '[', '{').ifEmpty { stem }
}

fun sizeText(bytes: Long): String {
    var value = bytes.toDouble()
    var unit = 0
    while (value >= 999.5 && unit < 4) { value /= 1000; unit++ }
    val tenths = (value * 10).roundToInt()
    val number = if (unit < 2 || value >= 100 || tenths % 10 == 0) "${value.roundToInt()}" else "${tenths / 10}.${tenths % 10}"
    return "$number ${listOf("bytes", "kB", "MB", "GB", "TB")[unit]}"
}
