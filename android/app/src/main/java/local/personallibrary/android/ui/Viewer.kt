package local.personallibrary.android.ui

import android.content.pm.ActivityInfo
import androidx.activity.compose.BackHandler
import androidx.activity.compose.LocalActivity
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.FilledTonalIconButton
import androidx.compose.material3.LoadingIndicator
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import java.io.IOException
import local.personallibrary.android.R
import local.personallibrary.android.data.LibraryFile
import local.personallibrary.android.data.LibraryProblem
import local.personallibrary.android.player.ExoEngine
import local.personallibrary.android.player.MpvEngine
import local.personallibrary.android.player.PlayerModel

/** Covers the screen with one film, sound or photo. */
@Composable
fun Viewer(file: LibraryFile) {
    val library = LocalLibrary.current
    BackHandler(library.open != null) { library.open = null }
    CompositionLocalProvider(LocalContentColor provides Color.White) {
        Box(Modifier.fillMaxSize().background(Color.Black)) {
            if (file.isImage) PhotoPages(file) else PlayerPages(file)
            Messages(Modifier.align(Alignment.BottomCenter).safeDrawingPadding())
        }
    }
}

@Composable
private fun PlayerPages(file: LibraryFile) {
    val library = LocalLibrary.current
    val context = LocalContext.current.applicationContext
    var player by remember { mutableStateOf<PlayerModel?>(null) }
    var trouble by remember { mutableStateOf<String?>(null) }

    LaunchedEffect(file.id) {
        // Android's own player first, for its battery life. mpv takes what that cannot open.
        for (mpv in if (file.needsMpv) listOf(true) else listOf(false, true)) {
            val url = try { library.api.source(file) } catch (problem: LibraryProblem) {
                trouble = problem.message
                return@LaunchedEffect
            } catch (_: IOException) {
                trouble = "Check your internet connection, then try again."
                return@LaunchedEffect
            }
            val engine = if (mpv) MpvEngine(context, url, file.title) else ExoEngine(context, url, file.title, library.api.network, file.isAudio)
            val next = PlayerModel(context, engine, file.id)
            var kept = false
            try {
                next.load(library.positions[file.id]?.seconds)
                kept = !next.failed
            } finally {
                if (!kept) next.stop()
            }
            if (kept) { player = next; next.play(); return@LaunchedEffect }
        }
        trouble = if (library.manages) "Save a copy and open it in a player such as VLC." else "This phone has no decoder for it."
    }
    DisposableEffect(Unit) { onDispose { player?.stop() } }
    if (file.isVideo) LieDown()

    val model = player
    when {
        trouble != null || model?.failed == true -> {
            Empty(R.drawable.ic_movie, "This ${file.format} file can't be played", trouble ?: "The connection was lost, or the file is damaged.", Modifier.safeDrawingPadding()) {
                if (library.manages) Button({ library.open = null; library.save(file) }, shapes = ButtonDefaults.shapes()) { Text("Save a copy") }
            }
            CloseButton()
        }
        model != null -> PlayerScreen(file, model)
        else -> {
            Box(Modifier.fillMaxSize(), Alignment.Center) { LoadingIndicator(Modifier.padding(16.dp)) }
            CloseButton()
        }
    }
}

@Composable
fun CloseButton() {
    val library = LocalLibrary.current
    FilledTonalIconButton({ library.open = null }, Modifier.safeDrawingPadding().padding(12.dp)) { Symbol(R.drawable.ic_close, "Close") }
}

/** Films lie down on a narrow screen. An open Fold is wide enough as it is held. */
@Composable
private fun LieDown() {
    val activity = LocalActivity.current ?: return
    val narrow = LocalConfiguration.current.smallestScreenWidthDp < 600
    DisposableEffect(narrow) {
        activity.requestedOrientation = if (narrow) ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE else ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
        onDispose { activity.requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED }
    }
}

/** Hides the clock and the navigation bar while [hidden]. A swipe from the edge brings them back for a moment. */
@Composable
fun SystemBars(hidden: Boolean) {
    val window = LocalActivity.current?.window ?: return
    DisposableEffect(hidden) {
        val bars = WindowCompat.getInsetsController(window, window.decorView)
        bars.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        if (hidden) bars.hide(WindowInsetsCompat.Type.systemBars()) else bars.show(WindowInsetsCompat.Type.systemBars())
        onDispose { bars.show(WindowInsetsCompat.Type.systemBars()) }
    }
}
