package local.personallibrary.android.ui

import android.app.Activity
import android.app.PictureInPictureParams
import android.content.pm.PackageManager
import android.util.Rational
import android.view.SurfaceHolder
import android.view.SurfaceView
import android.view.accessibility.AccessibilityManager
import androidx.activity.ComponentActivity
import androidx.activity.compose.LocalActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts.OpenDocument
import androidx.annotation.OptIn
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectTransformGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.FilledIconButton
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.FilledTonalIconButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.LoadingIndicator
import androidx.compose.material3.MaterialShapes
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Slider
import androidx.compose.material3.Text
import androidx.compose.material3.adaptive.currentWindowAdaptiveInfo
import androidx.compose.material3.toShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.app.PictureInPictureModeChangedInfo
import androidx.core.util.Consumer
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.media3.common.util.UnstableApi
import androidx.media3.ui.SubtitleView
import java.io.ByteArrayOutputStream
import java.io.InputStream
import kotlin.math.roundToInt
import kotlinx.coroutines.delay
import local.personallibrary.android.R
import local.personallibrary.android.data.LibraryFile
import local.personallibrary.android.data.Note
import local.personallibrary.android.data.clockText
import local.personallibrary.android.player.PlayerModel

/** What the controls share: when they show, and what holds them there. */
private class Controls {
    var shown by mutableStateOf(true)
    /** A menu is open, or the timeline is held. */
    var held by mutableStateOf(false)
    /** Counts what the person does, so the wait before hiding starts again. */
    var activity by mutableIntStateOf(0)
    var skipped by mutableStateOf<Pair<Boolean, Int>?>(null)

    fun skip(model: PlayerModel, seconds: Double) {
        model.skip(seconds)
        skipped = (seconds > 0) to ++activity
    }
}

@Composable
fun PlayerScreen(file: LibraryFile, model: PlayerModel) {
    val library = LocalLibrary.current
    val context = LocalContext.current
    val controls = remember { Controls() }
    val floating = floating(file, model)
    val reader = remember { context.getSystemService(AccessibilityManager::class.java).isTouchExplorationEnabled }
    val showing = controls.shown || !model.playing || controls.held || file.isAudio || reader

    fun record() { if (file.isVideo) library.record(file, model.time, model.duration) }
    LaunchedEffect(Unit) { while (true) { delay(5_000); record() } }
    DisposableEffect(Unit) { onDispose { record() } }
    LifecycleEventEffect(Lifecycle.Event.ON_PAUSE) { record() }
    // Out of sight, songs go on and films wait. A floating film is not out of sight.
    LifecycleEventEffect(Lifecycle.Event.ON_STOP) { if (!model.engine.playsInBackground) model.pause() }
    LaunchedEffect(controls.activity, model.playing, controls.held) {
        delay(3_000)
        if (model.playing && !controls.held) controls.shown = false
    }
    LaunchedEffect(controls.skipped) { delay(600); controls.skipped = null }
    Awake(model.playing && file.isVideo)

    val fold = currentWindowAdaptiveInfo().windowPosture.takeIf { it.isTabletop }?.hingeList?.firstOrNull { !it.isVertical }?.bounds
    if (floating) {
        Picture(model, Modifier.fillMaxSize())
    } else if (fold != null && file.isVideo) {
        // Half folded on a table: the film stands up, and the controls lie flat in front of it.
        SystemBars(hidden = true)
        Column(Modifier.fillMaxSize()) {
            Box(Modifier.fillMaxWidth().height(with(LocalDensity.current) { fold.top.toDp() })) { Stage(file, model, controls, lift = 24.dp) }
            Spacer(Modifier.height(with(LocalDensity.current) { fold.height.toDp() }))
            Column(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.surface).safeDrawingPadding().padding(24.dp), Arrangement.SpaceEvenly, Alignment.CenterHorizontally) {
                TopRow(file, model, controls)
                Transport(model, controls)
                Column(Modifier.widthIn(max = 720.dp)) { BottomRow(file, model, controls); Timeline(model, controls) }
            }
        }
    } else {
        SystemBars(hidden = !showing)
        Stage(file, model, controls, lift = if (showing) 112.dp else 24.dp)
        AnimatedVisibility(showing, enter = fadeIn(), exit = fadeOut()) {
            Box(
                Modifier.fillMaxSize().background(
                    if (file.isAudio) Brush.verticalGradient(listOf(Color.Transparent, Color.Transparent))
                    else Brush.verticalGradient(0f to Color.Black.copy(alpha = 0.6f), 0.3f to Color.Black.copy(alpha = 0.2f), 0.6f to Color.Black.copy(alpha = 0.2f), 1f to Color.Black.copy(alpha = 0.75f)),
                ).safeDrawingPadding().padding(horizontal = 16.dp, vertical = 8.dp),
            ) {
                TopRow(file, model, controls)
                if (!file.isAudio) Transport(model, controls, Modifier.align(Alignment.Center))
                Column(Modifier.align(Alignment.BottomCenter).widthIn(max = 1000.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    BottomRow(file, model, controls)
                    Timeline(model, controls)
                    if (file.isAudio) Transport(model, controls, Modifier.padding(vertical = 24.dp))
                }
            }
        }
    }
}

// MARK: The picture

/** The film with its subtitles, and the touches it answers to. */
@Composable
private fun Stage(file: LibraryFile, model: PlayerModel, controls: Controls, lift: Dp) {
    Box(
        Modifier.fillMaxSize()
            .pointerInput(model) {
                detectTapGestures(
                    onTap = { controls.shown = !(controls.shown || !model.playing); controls.activity++ },
                    // Left third back, right third forward, middle to fill the screen.
                    onDoubleTap = {
                        val across = it.x / size.width
                        when {
                            across < 1f / 3 -> controls.skip(model, -10.0)
                            across > 2f / 3 -> controls.skip(model, 10.0)
                            model.zoom > 1f -> model.zoomTo(1f)
                            else -> model.fills = !model.fills
                        }
                    },
                )
            }
            .pointerInput(model) {
                detectTransformGestures { _, pan, zoom, _ ->
                    if (zoom != 1f) model.zoomTo(model.zoom * zoom)
                    if (model.zoom > 1f) model.move(pan)
                }
            },
    ) {
        if (file.isAudio) Song(model) else Picture(model, Modifier.fillMaxSize(), lift - 24.dp)
        model.addedLine?.let { line ->
            Text(
                line, Modifier.align(Alignment.BottomCenter).safeDrawingPadding().padding(start = 40.dp, end = 40.dp, bottom = lift), Color.White,
                style = MaterialTheme.typography.titleLarge.copy(shadow = Shadow(Color.Black, blurRadius = 8f)), textAlign = TextAlign.Center,
            )
        }
        controls.skipped?.let { (forward, _) ->
            Box(
                Modifier.align(if (forward) Alignment.CenterEnd else Alignment.CenterStart).padding(horizontal = 48.dp).size(80.dp)
                    .background(MaterialTheme.colorScheme.secondaryContainer, MaterialShapes.Cookie9Sided.toShape()),
                Alignment.Center,
            ) { Symbol(if (forward) R.drawable.ic_forward_10 else R.drawable.ic_replay_10, null, Modifier.size(32.dp), MaterialTheme.colorScheme.onSecondaryContainer) }
        }
    }
}

@Composable
private fun BoxScope.Song(model: PlayerModel) {
    val colors = MaterialTheme.colorScheme
    val turn = if (!model.playing) 0f else rememberInfiniteTransition(label = "song").animateFloat(0f, 360f, infiniteRepeatable(tween(24_000, easing = LinearEasing)), label = "turn").value
    BoxWithConstraints(Modifier.align(Alignment.TopCenter).safeDrawingPadding().padding(top = 72.dp)) {
        val size = minOf(maxWidth * 0.7f, maxHeight * 0.45f, 320.dp)
        Emblem(R.drawable.ic_graphic_eq, size, MaterialShapes.Cookie12Sided.toShape(), colors.primaryContainer, colors.onPrimaryContainer, turn)
    }
}

/** The surface is laid out at the size of the picture, so the engine never has to know about the window. */
@OptIn(UnstableApi::class)
@Composable
private fun Picture(model: PlayerModel, modifier: Modifier, lift: Dp = 0.dp) {
    BoxWithConstraints(modifier.clipToBounds(), Alignment.Center) {
        val room = Size(constraints.maxWidth.toFloat(), constraints.maxHeight.toFloat())
        SideEffect { if (model.room != room) model.room = room }
        val shape = model.picture ?: return@BoxWithConstraints
        val across = room.width / shape.width
        val down = room.height / shape.height
        val scale = (if (model.fills) maxOf(across, down) else minOf(across, down)) * model.zoom
        val raised = with(LocalDensity.current) { lift.toPx() }
        val below = (room.height - shape.height * scale) / 2
        LaunchedEffect(raised, below) { model.engine.liftSubtitles(((raised - below) / (shape.height * scale)).coerceIn(0f, 0.8f)) }
        val size = with(LocalDensity.current) { androidx.compose.ui.unit.DpSize((shape.width * scale).toDp(), (shape.height * scale).toDp()) }
        AndroidView(
            { context ->
                SurfaceView(context).apply {
                    model.engine.drawnSize?.let { holder.setFixedSize(it.width, it.height) }
                    holder.addCallback(object : SurfaceHolder.Callback {
                        override fun surfaceCreated(holder: SurfaceHolder) = model.engine.attach(holder.surface)
                        override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) = model.engine.resized(width, height)
                        override fun surfaceDestroyed(holder: SurfaceHolder) = model.engine.detach(holder.surface)
                    })
                }
            },
            Modifier.offset { IntOffset(model.pan.x.roundToInt(), model.pan.y.roundToInt()) }.requiredSize(size),
        )
        // The film's own subtitles, in the style chosen in the phone's settings. mpv draws them itself.
        AndroidView({ SubtitleView(it).apply { setUserDefaultStyle(); setUserDefaultTextSize() } }, Modifier.fillMaxSize().offset(y = -lift)) { it.setCues(model.cues) }
    }
}

/** Lets a film float over other apps, and says whether it does. Leaving the app while one plays starts it. */
@Composable
private fun floating(file: LibraryFile, model: PlayerModel): Boolean {
    val activity = LocalActivity.current as? ComponentActivity ?: return false
    var floating by remember { mutableStateOf(activity.isInPictureInPictureMode) }
    val shape = model.picture
    DisposableEffect(activity) {
        val listener = Consumer<PictureInPictureModeChangedInfo> { floating = it.isInPictureInPictureMode }
        activity.addOnPictureInPictureModeChangedListener(listener)
        onDispose { activity.removeOnPictureInPictureModeChangedListener(listener) }
    }
    if (file.isVideo && shape != null && activity.canFloat) DisposableEffect(shape, model.playing) {
        activity.setPictureInPictureParams(floatingShape(shape.width, shape.height).setAutoEnterEnabled(model.playing).build())
        onDispose { activity.setPictureInPictureParams(PictureInPictureParams.Builder().setAutoEnterEnabled(false).build()) }
    }
    return floating
}

private val Activity.canFloat get() = packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)

/** Android refuses anything narrower or wider than this. */
private fun floatingShape(width: Int, height: Int): PictureInPictureParams.Builder =
    PictureInPictureParams.Builder().setAspectRatio(Rational((width * 1000f / height).roundToInt().coerceIn(420, 2380), 1000))

// MARK: Controls

@Composable
private fun TopRow(file: LibraryFile, model: PlayerModel, controls: Controls) {
    val library = LocalLibrary.current
    val activity = LocalActivity.current
    val shape = model.picture
    Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
        Tool(R.drawable.ic_close, "Close") { library.open = null }
        Spacer(Modifier.weight(1f))
        if (model.zoom > 1f) FilledTonalButton({ model.zoomTo(1f) }, Modifier.semantics { contentDescription = "Back to normal size" }) { Text("%.1f×".format(model.zoom)) }
        if (file.isVideo && shape != null) {
            if (activity?.canFloat == true) Tool(R.drawable.ic_picture_in_picture_alt, "Picture in picture") { activity.enterPictureInPictureMode(floatingShape(shape.width, shape.height).build()) }
            Tool(if (model.fills) R.drawable.ic_fullscreen_exit else R.drawable.ic_fullscreen, if (model.fills) "Show the whole picture" else "Fill the screen") { model.fills = !model.fills; controls.activity++ }
        }
        Tool(if (model.muted) R.drawable.ic_volume_off else R.drawable.ic_volume_up, if (model.muted) "Unmute" else "Mute") { model.toggleMuted(); controls.activity++ }
    }
}

@Composable
private fun Tool(icon: Int, label: String, action: () -> Unit) {
    FilledTonalIconButton(action, shapes = IconButtonDefaults.shapes()) { Symbol(icon, label) }
}

@Composable
private fun Transport(model: PlayerModel, controls: Controls, modifier: Modifier = Modifier) {
    Row(modifier, Arrangement.spacedBy(24.dp), Alignment.CenterVertically) {
        FilledTonalIconButton({ controls.skip(model, -10.0) }, modifier = Modifier.size(64.dp), shapes = IconButtonDefaults.shapes()) { Symbol(R.drawable.ic_replay_10, "Skip back ten seconds", Modifier.size(28.dp)) }
        Box(Modifier.size(96.dp), Alignment.Center) {
            if (model.waiting && model.playing) LoadingIndicator(Modifier.size(72.dp).semantics { contentDescription = "Loading" })
            // Round while it waits, square while it plays, as in the Pixel's own media controls.
            else FilledIconButton(
                { model.togglePlay(); controls.activity++ }, modifier = Modifier.fillMaxSize(),
                shapes = IconButtonDefaults.shapes(shape = if (model.playing) MaterialTheme.shapes.extraLarge else CircleShape),
            ) { Symbol(if (model.playing) R.drawable.ic_pause_filled else R.drawable.ic_play_arrow_filled, if (model.playing) "Pause" else "Play", Modifier.size(44.dp)) }
        }
        FilledTonalIconButton({ controls.skip(model, 10.0) }, modifier = Modifier.size(64.dp), shapes = IconButtonDefaults.shapes()) { Symbol(R.drawable.ic_forward_10, "Skip forward ten seconds", Modifier.size(28.dp)) }
    }
}

@Composable
private fun BottomRow(file: LibraryFile, model: PlayerModel, controls: Controls) {
    val library = LocalLibrary.current
    val resolver = LocalContext.current.contentResolver
    val chooser = rememberLauncherForActivityResult(OpenDocument()) { uri ->
        if (uri == null) return@rememberLauncherForActivityResult
        val data = runCatching { resolver.openInputStream(uri)!!.use { it.upTo(5_000_000) } }.getOrNull()
        if (data == null || !model.add(data)) library.note = Note("No subtitles were found in that file. Choose an SRT or VTT file.")
    }
    Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
        Text(file.title, Modifier.weight(1f), style = MaterialTheme.typography.titleLargeEmphasized, maxLines = 2, overflow = TextOverflow.Ellipsis)
        if (file.isVideo) ToolMenu(R.drawable.ic_closed_caption, "Subtitles", controls) { close ->
            Choice("Off", model.chosenSubtitle == null && !model.showsAdded) { close(); model.chooseSubtitle(null) }
            model.subtitles.forEach { Choice(it.name, model.chosenSubtitle == it) { close(); model.chooseSubtitle(it) } }
            if (model.added != null) Choice("Added file", model.showsAdded) { close(); model.showAdded() }
            HorizontalDivider(Modifier.padding(vertical = 4.dp))
            // Few file apps know what an .srt is, so any file may be tried.
            DropdownMenuItem({ Text("Add subtitle file") }, { close(); chooser.launch(arrayOf("*/*")) }, leadingIcon = { Symbol(R.drawable.ic_add, null) })
        }
        if (model.audio.size > 1) ToolMenu(R.drawable.ic_translate, "Language", controls) { close ->
            model.audio.forEach { Choice(it.name, model.chosenAudio == it) { close(); model.chooseAudio(it) } }
        }
        ToolMenu(R.drawable.ic_speed, "Speed", controls) { close ->
            listOf(0.5f, 0.75f, 1f, 1.25f, 1.5f, 2f).forEach { speed ->
                Choice(if (speed == 1f) "Normal" else "${speed.toString().removeSuffix(".0")}×", model.speed == speed) { close(); model.chooseSpeed(speed) }
            }
        }
    }
}

/** What a file holds, as far as this many bytes. */
private fun InputStream.upTo(limit: Int): ByteArray {
    val found = ByteArrayOutputStream()
    val part = ByteArray(65_536)
    while (found.size() < limit) {
        val count = read(part)
        if (count < 0) break
        found.write(part, 0, count)
    }
    return found.toByteArray()
}

@Composable
private fun ToolMenu(icon: Int, label: String, controls: Controls, content: @Composable (close: () -> Unit) -> Unit) {
    var open by remember { mutableStateOf(false) }
    fun close() { open = false; controls.held = false; controls.activity++ }
    Box {
        Tool(icon, label) { open = true; controls.held = true }
        DropdownMenu(open, ::close, shape = MaterialTheme.shapes.large) { content(::close) }
    }
}

@Composable
private fun Choice(label: String, chosen: Boolean, action: () -> Unit) {
    DropdownMenuItem(
        { Text(label) }, action, Modifier.semantics { stateDescription = if (chosen) "Chosen" else "" },
        leadingIcon = { if (chosen) Symbol(R.drawable.ic_check, null) else Spacer(Modifier.size(24.dp)) },
    )
}

/** The film moves when the finger lifts, so a long drag doesn't fetch every place it passes. */
@Composable
private fun Timeline(model: PlayerModel, controls: Controls) {
    var dragged by remember { mutableStateOf<Float?>(null) }
    val at = dragged?.times(model.duration) ?: model.time
    Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Text(clockText(at), style = MaterialTheme.typography.labelLarge)
        Slider(
            dragged ?: if (model.duration > 0) (model.time / model.duration).toFloat().coerceIn(0f, 1f) else 0f,
            { dragged = it; controls.held = true },
            Modifier.weight(1f).semantics { contentDescription = "Position"; stateDescription = clockText(at) },
            onValueChangeFinished = { dragged?.let { model.seek(it * model.duration) }; dragged = null; controls.held = false; controls.activity++ },
        )
        Text("-" + clockText(model.duration - at), style = MaterialTheme.typography.labelLarge)
    }
}
