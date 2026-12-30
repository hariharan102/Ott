package local.personallibrary.android.player

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.view.Surface
import androidx.annotation.OptIn
import androidx.compose.ui.unit.IntSize
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.TrackSelectionOverride
import androidx.media3.common.Tracks
import androidx.media3.common.text.CueGroup
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.okhttp.OkHttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.session.MediaSession
import kotlin.math.roundToInt
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import local.personallibrary.android.MainActivity
import okhttp3.OkHttpClient

/** Android's own decoders, for their battery life. */
@OptIn(UnstableApi::class)
class ExoEngine(private val context: Context, url: String, title: String, network: OkHttpClient, private val sound: Boolean) : PlayerEngine {
    override var report: (PlayerEvent) -> Unit = {}
    override val playsInBackground = sound
    override val drawnSize: IntSize? = null

    private val scope = MainScope()
    private val opening = CompletableDeferred<Boolean>()
    private val player = ExoPlayer.Builder(context)
        .setMediaSourceFactory(DefaultMediaSourceFactory(OkHttpDataSource.Factory(network)))
        .setAudioAttributes(
            AudioAttributes.Builder().setUsage(C.USAGE_MEDIA)
                .setContentType(if (sound) C.AUDIO_CONTENT_TYPE_MUSIC else C.AUDIO_CONTENT_TYPE_MOVIE).build(),
            true,
        )
        .setHandleAudioBecomingNoisy(true)
        .setWakeMode(C.WAKE_MODE_NETWORK)
        .setSeekBackIncrementMs(10_000).setSeekForwardIncrementMs(10_000)
        .build()
    private var session: MediaSession? = null
    private var audio = emptyList<Tracks.Group>()
    private var subtitles = emptyList<Tracks.Group>()

    init {
        player.setMediaItem(
            MediaItem.Builder().setUri(url).setMediaMetadata(MediaMetadata.Builder().setTitle(title).build()).build(),
        )
        player.trackSelectionParameters = player.trackSelectionParameters.buildUpon().setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true).build()
        player.addListener(object : Player.Listener {
            override fun onPlaybackStateChanged(state: Int) {
                if (state == Player.STATE_READY) opening.complete(true)
                // Stays on the last picture, paused, so that Play starts it over.
                if (state == Player.STATE_ENDED) player.pause()
                report(PlayerEvent.Waiting(state == Player.STATE_BUFFERING))
            }
            override fun onPlayWhenReadyChanged(on: Boolean, reason: Int) = report(PlayerEvent.Playing(on))
            override fun onCues(group: CueGroup) = report(PlayerEvent.Lines(group.cues))
            override fun onPlayerError(error: PlaybackException) { if (!opening.complete(false)) report(PlayerEvent.Failed) }
        })
    }

    override suspend fun open(start: Double?): Film? {
        if (start != null) player.seekTo((start * 1000).toLong())
        player.prepare()
        if (!opening.await()) return null
        val groups = player.currentTracks.groups
        val video = groups.filter { it.type == C.TRACK_TYPE_VIDEO }
        audio = groups.filter { it.type == C.TRACK_TYPE_AUDIO }
        // Shown last: these only carry the lines that every viewer needs.
        subtitles = groups.filter { it.type == C.TRACK_TYPE_TEXT }.sortedBy { it.forced }
        // A film without its picture, or with a language missing, is one for mpv.
        if ((video.isNotEmpty() && video.none { it.isSupported }) || audio.any { !it.isSupported } || (video.isEmpty() && audio.isEmpty())) return null

        val sounds = audio.mapIndexed(::track)
        scope.launch {
            while (true) { report(PlayerEvent.Time(player.currentPosition / 1000.0)); delay(200) }
        }
        val intent = Intent(context, MainActivity::class.java)
        session = MediaSession.Builder(context, player).setId(java.util.UUID.randomUUID().toString())
            .setSessionActivity(PendingIntent.getActivity(context, 0, intent, PendingIntent.FLAG_IMMUTABLE)).build()
            .also { if (sound) PlaybackService.show(context, it) }
        return Film(
            duration = player.duration.takeIf { it != C.TIME_UNSET }?.div(1000.0) ?: 0.0,
            audio = sounds,
            subtitles = subtitles.mapIndexed(::track),
            defaultAudio = sounds.getOrNull(audio.indexOfFirst { it.isSelected }) ?: sounds.firstOrNull(),
            picture = video.firstOrNull { it.isSupported }?.getTrackFormat(0)?.let {
                val turned = it.rotationDegrees % 180 != 0
                val across = (it.width * it.pixelWidthHeightRatio).roundToInt()
                if (it.width <= 0 || it.height <= 0) null else if (turned) IntSize(it.height, across) else IntSize(across, it.height)
            },
        )
    }

    private val Tracks.Group.forced get() = getTrackFormat(0).selectionFlags and C.SELECTION_FLAG_FORCED != 0

    private fun track(at: Int, group: Tracks.Group): Track {
        val format = group.getTrackFormat(0)
        val language = languageTag(format.language)
        return Track(at, trackName(format.label, language, at + 1, group.type == C.TRACK_TYPE_TEXT && group.forced), language)
    }

    override fun play() = player.play()
    override fun pause() = player.pause()
    override fun seek(seconds: Double) {
        player.seekTo((seconds * 1000).toLong())
        report(PlayerEvent.Landed(seconds))
    }
    override fun setSpeed(speed: Float) = player.setPlaybackSpeed(speed)
    override fun setMuted(muted: Boolean) { player.volume = if (muted) 0f else 1f }

    override fun chooseAudio(track: Track) = choose(C.TRACK_TYPE_AUDIO, audio.getOrNull(track.id))
    override fun chooseSubtitle(track: Track?) = choose(C.TRACK_TYPE_TEXT, track?.let { subtitles.getOrNull(it.id) })

    private fun choose(type: Int, group: Tracks.Group?) {
        player.trackSelectionParameters = player.trackSelectionParameters.buildUpon()
            .clearOverridesOfType(type).setTrackTypeDisabled(type, group == null)
            .apply { if (group != null) setOverrideForType(TrackSelectionOverride(group.mediaTrackGroup, 0)) }.build()
    }

    override fun attach(surface: Surface) = player.setVideoSurface(surface)
    override fun resized(width: Int, height: Int) {}
    override fun detach(surface: Surface) = player.clearVideoSurface(surface)

    override fun stop() {
        report = {}
        opening.complete(false)
        scope.cancel()
        if (sound) PlaybackService.hide(context)
        session?.release()
        session = null
        player.release()
    }
}
