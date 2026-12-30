package local.personallibrary.android.ui

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animate
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.Image
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Brush
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculatePan
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.material3.FilledTonalIconButton
import androidx.compose.material3.LoadingIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChanged
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import java.io.IOException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import local.personallibrary.android.R
import local.personallibrary.android.data.ArtworkStore
import local.personallibrary.android.data.LibraryFile
import local.personallibrary.android.data.LibraryProblem

/** The library's photos, turned by swiping and enlarged by pinching. */
@Composable
fun PhotoPages(first: LibraryFile) {
    val library = LocalLibrary.current
    // Fixed while it is open, so a refresh doesn't turn the page.
    val photos = remember { library.photos.ifEmpty { listOf(first) } }
    val pages = rememberPagerState(photos.indexOfFirst { it.id == first.id }.coerceAtLeast(0)) { photos.size }
    var bare by remember { mutableStateOf(false) }
    SystemBars(hidden = bare)
    HorizontalPager(pages, Modifier.fillMaxSize(), beyondViewportPageCount = 1, pageSpacing = 16.dp, key = { photos[it].id }) { at ->
        PhotoPage(photos[at], pages.settledPage == at) { bare = !bare }
    }
    AnimatedVisibility(!bare, enter = fadeIn(), exit = fadeOut()) {
        // Dark behind the title, which would be lost on a bright photo.
        Row(Modifier.fillMaxWidth().background(Brush.verticalGradient(listOf(Color.Black.copy(alpha = 0.7f), Color.Transparent))).safeDrawingPadding().padding(12.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            val shown = photos[pages.currentPage]
            FilledTonalIconButton({ library.open = null }) { Symbol(R.drawable.ic_close, "Close") }
            Text(shown.title, Modifier.weight(1f), style = MaterialTheme.typography.titleMedium, maxLines = 1, overflow = TextOverflow.Ellipsis)
            FilledTonalIconButton({ library.save(shown) }) { Symbol(R.drawable.ic_download, "Save a copy") }
        }
    }
}

private sealed interface Photo {
    data object Loading : Photo
    data object Failed : Photo
    class Shown(val image: ImageBitmap) : Photo
}

@Composable
private fun PhotoPage(file: LibraryFile, front: Boolean, tap: () -> Unit) {
    val library = LocalLibrary.current
    val photo by produceState<Photo>(Photo.Loading, file.id) {
        value = try {
            val data = library.api.data(file)
            withContext(Dispatchers.Default) { ArtworkStore.decode(data, 3000) }?.let { Photo.Shown(it.asImageBitmap()) } ?: Photo.Failed
        } catch (_: IOException) { Photo.Failed } catch (_: LibraryProblem) { Photo.Failed }
    }
    when (val now = photo) {
        Photo.Loading -> Box(Modifier.fillMaxSize(), Alignment.Center) { LoadingIndicator() }
        Photo.Failed -> Box(Modifier.fillMaxSize(), Alignment.Center) { Text("This photo can't be shown") }
        is Photo.Shown -> ZoomingImage(now.image, file.title, front, tap)
    }
}

@Composable
private fun ZoomingImage(image: ImageBitmap, label: String, front: Boolean, tap: () -> Unit) {
    val scope = rememberCoroutineScope()
    val motion = MaterialTheme.motionScheme.defaultSpatialSpec<Float>()
    var zoom by remember { mutableStateOf(1f) }
    var pan by remember { mutableStateOf(Offset.Zero) }
    fun set(size: IntSize, newZoom: Float, newPan: Offset) {
        zoom = newZoom.coerceIn(1f, 5f)
        // Only as far as the picture goes, not the black around it.
        val fit = minOf(size.width.toFloat() / image.width, size.height.toFloat() / image.height)
        val across = ((image.width * fit * zoom - size.width) / 2).coerceAtLeast(0f)
        val down = ((image.height * fit * zoom - size.height) / 2).coerceAtLeast(0f)
        pan = Offset(newPan.x.coerceIn(-across, across), newPan.y.coerceIn(-down, down))
    }
    LaunchedEffect(front) { if (!front) { zoom = 1f; pan = Offset.Zero } }
    Image(
        image, label,
        Modifier.fillMaxSize()
            .pointerInput(image) {
                detectTapGestures(
                    onTap = { tap() },
                    onDoubleTap = { at ->
                        val from = zoom
                        val start = pan
                        val to = if (zoom > 1f) 1f else 2.5f
                        val centre = Offset(size.width / 2f, size.height / 2f)
                        val end = if (to == 1f) Offset.Zero else (centre - at) * (to - 1)
                        scope.launch { animate(0f, 1f, animationSpec = motion) { step, _ -> set(size, from + (to - from) * step, start + (end - start) * step) } }
                    },
                )
            }
            .pointerInput(image) {
                awaitEachGesture {
                    awaitFirstDown(requireUnconsumed = false)
                    do {
                        val event = awaitPointerEvent()
                        // One finger on a whole picture is left for turning the page.
                        if (zoom > 1f || event.changes.count { it.pressed } > 1) {
                            set(size, zoom * event.calculateZoom(), pan + event.calculatePan())
                            event.changes.forEach { if (it.positionChanged()) it.consume() }
                        }
                    } while (event.changes.any { it.pressed })
                }
            }
            .graphicsLayer { scaleX = zoom; scaleY = zoom; translationX = pan.x; translationY = pan.y },
        contentScale = ContentScale.Fit,
    )
}
