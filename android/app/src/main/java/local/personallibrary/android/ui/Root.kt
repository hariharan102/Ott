package local.personallibrary.android.ui

import android.content.Intent
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.material3.ContainedLoadingIndicator
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import kotlinx.coroutines.launch
import local.personallibrary.android.data.Library
import local.personallibrary.android.data.Library.Phase
import local.personallibrary.android.data.LibraryFile

val LocalLibrary = staticCompositionLocalOf<Library> { error("No library") }

@Composable
fun Root(library: Library) {
    val scope = rememberCoroutineScope()
    LaunchedEffect(Unit) { if (library.phase == Phase.OPENING) library.connect() }
    LifecycleEventEffect(Lifecycle.Event.ON_START) {
        scope.launch { if (library.phase == Phase.OFFLINE) library.connect() else library.refresh() }
    }
    CompositionLocalProvider(LocalLibrary provides library, LocalContentColor provides MaterialTheme.colorScheme.onSurface) {
        Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.surface)) {
            AnimatedContent(library.phase, label = "phase") { phase ->
                when (phase) {
                    Phase.OPENING -> Box(Modifier.fillMaxSize(), Alignment.Center) { ContainedLoadingIndicator() }
                    Phase.OFFLINE -> OfflineScreen()
                    Phase.SIGNED_OUT -> SignInScreen()
                    Phase.READY -> Shell()
                }
            }
            if (library.phase != Phase.READY) Messages(Modifier.align(Alignment.BottomCenter).safeDrawingPadding())

            // Kept while it fades, after the library has let go of it.
            var last by remember { mutableStateOf<LibraryFile?>(null) }
            library.open?.let { last = it }
            AnimatedVisibility(
                library.open != null,
                enter = fadeIn(MaterialTheme.motionScheme.defaultEffectsSpec()) + scaleIn(MaterialTheme.motionScheme.defaultSpatialSpec(), 0.92f),
                exit = fadeOut(MaterialTheme.motionScheme.fastEffectsSpec()) + scaleOut(MaterialTheme.motionScheme.fastSpatialSpec(), 0.92f),
            ) { last?.let { LibraryTheme(dark = true) { Viewer(it) } } }
        }
    }
}

/** Says what happened, and offers a saved copy to other apps. */
@Composable
fun Messages(modifier: Modifier = Modifier) {
    val library = LocalLibrary.current
    val context = LocalContext.current
    val host = remember { SnackbarHostState() }
    val note = library.note
    LaunchedEffect(note) {
        if (note == null) return@LaunchedEffect
        val length = if (note.saved != null || note.text.length > 60) SnackbarDuration.Long else SnackbarDuration.Short
        val answer = host.showSnackbar(note.text, actionLabel = if (note.saved != null) "Share" else null, duration = length)
        if (library.note === note) library.note = null
        if (answer == SnackbarResult.ActionPerformed && note.saved != null) {
            val send = Intent(Intent.ACTION_SEND).setType(note.type).putExtra(Intent.EXTRA_STREAM, note.saved).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            context.startActivity(Intent.createChooser(send, null))
        }
    }
    SnackbarHost(host, modifier)
}
