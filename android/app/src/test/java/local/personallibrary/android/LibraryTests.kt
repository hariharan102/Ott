package local.personallibrary.android

import java.util.Locale
import local.personallibrary.android.data.CloudApi
import local.personallibrary.android.data.LibraryFile
import local.personallibrary.android.data.Subtitles
import local.personallibrary.android.data.WatchPosition
import local.personallibrary.android.data.clockText
import local.personallibrary.android.data.lengthText
import local.personallibrary.android.data.libraryJson
import local.personallibrary.android.data.movieTitle
import local.personallibrary.android.data.sizeText
import local.personallibrary.android.player.languageTag
import local.personallibrary.android.player.trackName
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Before
import org.junit.Test

/** The same rules as in shared/Tests, so every app names and shows a film alike. */
class LibraryTests {
    @Before fun english() = Locale.setDefault(Locale.ENGLISH)

    @Test fun movieTitles() {
        assertEquals("The Long Night", movieTitle("The.Long.Night.2024.1080p.WEB-DL.x264.mkv"))
        assertEquals("Blade Runner 2049", movieTitle("Blade_Runner_2049_(2017)_2160p.mp4"))
        assertEquals("2012", movieTitle("2012 1080p.mp4"))
        assertEquals("Beach 2024 with family", movieTitle("Beach 2024 with family.mov"))
        assertEquals("IMG 4021", movieTitle("IMG_4021.MOV"))
        assertEquals("1080p", movieTitle("1080p.mp4"))
        assertEquals("Night Train", movieTitle("www.example.com - Night.Train.2023.720p.mkv"))
    }

    @Test fun subtitleFiles() {
        val srt = Subtitles.parse("\uFEFF1\r\n00:00:01,000 --> 00:00:02,500\r\n<i>First</i> line\r\nand second\r\n\r\n2\r\n01:00:00,000 --> 01:00:01,000\r\nLater\r\n".toByteArray())!!
        assertEquals("First line\nand second", srt.textAt(1.5))
        assertNull(srt.textAt(2.5))
        assertEquals("Later", srt.textAt(3600.5))
        assertEquals("Tom & Ann", Subtitles.parse("WEBVTT\n\nintro\n00:01.000 --> 00:02.000 align:start\nTom &amp; Ann\n")!!.textAt(1.0))
        val cafe = "1\n00:00:01,000 --> 00:00:02,000\nCafé\n"
        assertEquals("Café", Subtitles.parse(cafe.toByteArray(charset("windows-1252")))!!.textAt(1.0))
        assertEquals("Café", Subtitles.parse(cafe.toByteArray(Charsets.UTF_16))!!.textAt(1.0))
        assertNull(Subtitles.parse("not subtitles"))
        assertNull(Subtitles.parse(ByteArray(0)))
    }

    @Test fun trackNames() {
        assertEquals(listOf("en", "fr", "ta", null, null), listOf("eng", "fre", "ta-IN", "und", null).map(::languageTag))
        assertEquals("Tamil", trackName(null, "ta", 2, false))
        assertEquals("English (Dolby 5.1)", trackName("Dolby 5.1", "en", 1, false))
        assertEquals("English SDH (forced)", trackName("English SDH", "en", 1, true))
        assertEquals("Track 3", trackName(null, null, 3, false))
    }

    /** The sign-in is only ever sent over a secure connection. */
    @Test fun cloudAddress() {
        assertNotNull(CloudApi.project("https://project.supabase.co"))
        assertNotNull(CloudApi.project("http://127.0.0.1:8792"))
        assertNull(CloudApi.project("http://project.supabase.co"))
        assertNull(CloudApi.project("http://127.0.0.1.example.com"))
        assertNull(CloudApi.project(""))
    }

    @Test fun times() {
        assertEquals(listOf("30s", "52m", "1h", "1h 52m", "1h"), listOf(30.9, 3120.0, 3600.0, 6720.0, 3599.0).map(::lengthText))
        assertEquals(listOf("00:00", "04:09", "1:04:09", "00:00"), listOf(-3.0, 249.9, 3849.0, Double.NaN).map(::clockText))
        assertEquals("32m left", WatchPosition(1800.0, 3720.0, 0).timeLeft)
        assertEquals(0f, WatchPosition(5.0, 0.0, 0).fraction)
    }

    @Test fun sizes() =
        assertEquals(listOf("5 bytes", "34 kB", "16.7 MB", "5.5 GB", "1 GB"), listOf(5L, 34_100, 16_679_071, 5_480_000_000, 999_900_000).map(::sizeText))

    /** As the cloud function writes them. */
    @Test fun files() {
        val file = libraryJson.decodeFromString<LibraryFile>(
            """{"id":"a","name":"Tom & Ann.mkv","size":5,"modified":"2026-12-01T10:00:00.000Z","type":"video/x-matroska","thumbnail":null,"new":1}""",
        )
        assertEquals("Tom & Ann", file.title)
        assertEquals("MKV", file.format)
        assertNull(file.thumbnail)
        assertEquals(1_796_119_200_000, file.modified.toEpochMilliseconds())
    }
}
