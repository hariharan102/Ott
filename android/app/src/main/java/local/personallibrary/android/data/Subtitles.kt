package local.personallibrary.android.data

import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.Charset

/** The lines of an .srt or .vtt file. */
class Subtitles private constructor(private val cues: List<Cue>) {
    private data class Cue(val start: Double, val end: Double, val text: String)

    fun textAt(time: Double): String? =
        cues.filter { it.start <= time && time < it.end }.joinToString("\n") { it.text }.ifEmpty { null }

    companion object {
        private val markup = Regex("""<[^>]*>|\{\\[^}]*\}""")

        fun parse(data: ByteArray) = parse(decode(data))

        /** Null when there are no subtitles in it. */
        fun parse(text: String): Subtitles? {
            val lines = text.removePrefix("\uFEFF").replace("\r\n", "\n").replace('\r', '\n').split('\n')
            val found = mutableListOf<Cue>()
            var at = 0
            while (at < lines.size) {
                val times = lines[at++].split("-->")
                if (times.size != 2) continue
                val start = seconds(times[0]) ?: continue
                val end = seconds(times[1]) ?: continue
                val words = mutableListOf<String>()
                while (at < lines.size && lines[at].isNotBlank()) words += lines[at++]
                val body = words.joinToString("\n").replace(markup, "")
                    .replace("&lt;", "<").replace("&gt;", ">").replace("&amp;", "&").trim()
                if (body.isNotEmpty() && end > start) found += Cue(start, end, body)
            }
            return if (found.isEmpty()) null else Subtitles(found.sortedBy { it.start })
        }

        /** "01:02:03,450", "02:03.450", with anything a VTT puts after it. */
        private fun seconds(text: String): Double? {
            val parts = text.trim().split(Regex("\\s+")).first().replace(',', '.').split(':').map { it.toDoubleOrNull() ?: return null }
            return if (parts.size in 2..3) parts.fold(0.0) { all, part -> all * 60 + part } else null
        }

        /** UTF-8 or UTF-16 where the file says so, and otherwise the old Windows letters. */
        private fun decode(data: ByteArray): String {
            if (data.size >= 2 && data[0] == 0xFF.toByte() && data[1] == 0xFE.toByte()) return String(data, Charsets.UTF_16)
            if (data.size >= 2 && data[0] == 0xFE.toByte() && data[1] == 0xFF.toByte()) return String(data, Charsets.UTF_16)
            return try {
                Charsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(data)).toString()
            } catch (_: CharacterCodingException) {
                String(data, Charset.forName("windows-1252"))
            }
        }
    }
}
