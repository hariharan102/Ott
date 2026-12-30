package local.personallibrary.android.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.carousel.HorizontalMultiBrowseCarousel
import androidx.compose.material3.carousel.rememberCarouselState
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import kotlin.time.Clock
import kotlin.time.Duration.Companion.days
import local.personallibrary.android.R
import local.personallibrary.android.data.Library
import local.personallibrary.android.data.LibraryFile
import local.personallibrary.android.data.lengthText

/** What was left unfinished comes first, then the newest films. */
private fun featured(library: Library): List<LibraryFile> {
    val films = library.inProgress.filter { it.isVideo }.take(1) + library.movies.filter { it.id !in library.positions }
    return films.filter { it.hasPicture }.ifEmpty { films }.take(8)
}

val Library.emptyDetail get() = if (manages) "Films and photos you upload will appear here." else "Movies will appear here when they are added."

@Composable
fun HomePage() {
    val library = LocalLibrary.current
    val go = LocalGo.current
    Page("Home", actions = { AccountButton() }) { padding ->
        if (library.movies.isEmpty() && library.photos.isEmpty()) {
            if (library.files.isEmpty()) Empty(R.drawable.ic_video_library, "Your library is empty", library.emptyDetail)
            else Empty(R.drawable.ic_movie, "No movies or photos", "Your other uploads are in Library, under Files.")
            return@Page
        }
        val edges = padding.inset()
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(top = edges.calculateTopPadding(), bottom = edges.calculateBottomPadding()), verticalArrangement = Arrangement.spacedBy(24.dp)) {
            val featured = featured(library)
            if (featured.isNotEmpty()) item("hero") { Hero(featured) }
            shelf("Continue watching", library.inProgress, { go.kind(Kind.WATCHING) }) { FilmCard(it, Modifier.width(260.dp), resumes = true) }
            shelf("Recently added", library.movies.take(12), { go.kind(Kind.RECENT) }) { FilmCard(it, Modifier.width(220.dp)) }
            shelf("Photos", library.photos.take(16), { go.kind(Kind.PHOTOS) }) { PhotoTile(it, Modifier.width(148.dp)) }
        }
    }
}

/** A heading, and a row that runs off the edge of the screen. */
fun LazyListScope.shelf(title: String, files: List<LibraryFile>, open: () -> Unit, gutter: Dp = Gutter, card: @Composable (LibraryFile) -> Unit) {
    if (files.isEmpty()) return
    item(title) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Heading(title, Modifier.padding(horizontal = gutter), open)
            LazyRow(contentPadding = PaddingValues(horizontal = gutter), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                items(files, key = { it.id }) { card(it) }
            }
        }
    }
}

/** Films to pick up now. A folded phone shows one and the edge of the next; an open one shows several. */
@Composable
private fun Hero(files: List<LibraryFile>) {
    val library = LocalLibrary.current
    val go = LocalGo.current
    val window = LocalWindowInfo.current.containerSize
    val height = with(LocalDensity.current) { (window.height.toDp() * 0.44f).coerceIn(200.dp, 420.dp) }
    HorizontalMultiBrowseCarousel(
        rememberCarouselState { files.size }, preferredItemWidth = 320.dp, Modifier.fillMaxWidth().height(height),
        itemSpacing = 8.dp, contentPadding = PaddingValues(horizontal = Gutter),
    ) { at ->
        val file = files.getOrNull(at) ?: return@HorizontalMultiBrowseCarousel
        val position = library.positions[file.id]
        val length = rememberLength(file)
        val info = carouselItemDrawInfo
        Box(Modifier.fillMaxSize().maskClip(MaterialTheme.shapes.extraLarge).clickable(onClickLabel = "Open") { go.film(file) }) {
            ArtworkImage(file, Modifier.fillMaxSize())
            Column(
                Modifier.align(Alignment.BottomStart).fillMaxWidth()
                    .background(Brush.verticalGradient(listOf(Color.Transparent, Color.Black.copy(alpha = 0.75f))))
                    // The words belong to the film in front. They fade as it shrinks to the side.
                    .graphicsLayer { alpha = ((info.size / info.maxSize.coerceAtLeast(1f) - 0.6f) / 0.4f).coerceIn(0f, 1f) }
                    .padding(start = 20.dp, end = 20.dp, top = 56.dp, bottom = 20.dp),
                Arrangement.spacedBy(4.dp),
            ) {
                val note = when {
                    position != null -> "Continue watching"
                    file.modified > Clock.System.now() - 14.days -> "Recently added"
                    else -> null
                }
                Text(file.title, color = Color.White, style = MaterialTheme.typography.headlineMediumEmphasized, maxLines = 2, overflow = TextOverflow.Ellipsis)
                Text(
                    listOfNotNull(note, length?.let(::lengthText), file.format).joinToString(" · "),
                    color = Color.White.copy(alpha = 0.8f), style = MaterialTheme.typography.bodyMedium, maxLines = 1, overflow = TextOverflow.Ellipsis,
                )
                Button({ library.open = file }, modifier = Modifier.padding(top = 8.dp), shapes = ButtonDefaults.shapes(), contentPadding = ButtonDefaults.ButtonWithIconContentPadding) {
                    Symbol(R.drawable.ic_play_arrow_filled, null, Modifier.size(20.dp))
                    Text(position?.timeLeft ?: "Play", Modifier.padding(start = 8.dp), maxLines = 1)
                }
            }
        }
    }
}
