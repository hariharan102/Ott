package local.personallibrary.android.ui

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyGridScope
import androidx.compose.foundation.lazy.grid.LazyGridState
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.grid.itemsIndexed
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialShapes
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextField
import androidx.compose.material3.TextFieldDefaults
import androidx.compose.material3.adaptive.currentWindowAdaptiveInfo
import androidx.compose.material3.toShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInWindow
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import local.personallibrary.android.R
import local.personallibrary.android.data.LibraryFile

private val FilmWidth = 156.dp
private val PhotoWidth = 112.dp

private fun LazyGridScope.wide(key: String, content: @Composable () -> Unit) = item(key, { GridItemSpan(maxLineSpan) }) { content() }

/** Photos, or any other one kind, with selecting and deleting. */
@Composable
fun KindPage(kind: Kind, back: (() -> Unit)? = null) {
    val library = LocalLibrary.current
    val files = kind.files(library)
    Page(kind.label, back, selectable = files) { padding ->
        if (files.isEmpty()) {
            Empty(kind.icon, "Nothing here yet", if (kind == Kind.WATCHING) "Films you start will wait for you here." else if (library.manages) "What you upload will appear here." else "They will appear here when they are added.")
            return@Page
        }
        val listed = kind == Kind.FILES || kind == Kind.AUDIO
        val gap = if (listed) 2.dp else if (kind == Kind.PHOTOS) 4.dp else 12.dp
        BoxWithConstraints {
            // Lists run in two columns on an open phone, so no row is stretched across the fold.
            val columns = ((maxWidth - Gutter * 2 + 12.dp) / 352.dp).toInt().coerceAtLeast(1)
            LazyVerticalGrid(
                if (listed) GridCells.Fixed(columns) else GridCells.Adaptive(if (kind == Kind.PHOTOS) PhotoWidth else FilmWidth),
                Modifier.fillMaxSize(), contentPadding = padding.inset(),
                verticalArrangement = Arrangement.spacedBy(gap), horizontalArrangement = Arrangement.spacedBy(if (listed) 12.dp else gap),
            ) {
                if (listed) itemsIndexed(files, { _, file -> file.id }) { at, file -> FileRow(file, groupShape(at, files.size, columns), Modifier.animateItem(), selectable = true) }
                else items(files, { it.id }) {
                    if (it.isImage) PhotoTile(it, Modifier.animateItem(), selectable = true) else FilmCard(it, Modifier.animateItem(), selectable = true)
                }
            }
        }
    }
}

/** The films, and beside them on an open phone, the one that was chosen. Folding and unfolding keep your place. */
@Composable
fun MoviesPage() {
    val library = LocalLibrary.current
    val films = library.movies
    if (films.isEmpty()) return KindPage(Kind.MOVIES)
    var chosenId by rememberSaveable { mutableStateOf<String?>(null) }
    val chosen = films.firstOrNull { it.id == chosenId }
    val grid = rememberLazyGridState()
    val crease = currentWindowAdaptiveInfo().windowPosture.hingeList.firstOrNull { it.isVertical }?.bounds
    var left by remember { mutableFloatStateOf(0f) }

    BoxWithConstraints(Modifier.fillMaxSize().onGloballyPositioned { left = it.positionInWindow().x }) {
        val room = maxWidth
        if (room >= 580.dp) {
            // The panes meet at the crease where the phone has one.
            val half = crease?.let { with(LocalDensity.current) { (it.center.x - left).toDp() } } ?: (room * 0.44f)
            Row(Modifier.fillMaxSize()) {
                Box(Modifier.width(half.coerceIn(240.dp, room - 320.dp))) { Films(films, grid, beside = chosen ?: films.first()) { chosenId = it.id } }
                Box(Modifier.weight(1f)) { FilmPage(chosen ?: films.first(), back = null) }
            }
        } else {
            BackHandler(chosen != null) { chosenId = null }
            val motion = MaterialTheme.motionScheme
            AnimatedContent(
                chosen, contentKey = { it?.id }, label = "film",
                transitionSpec = {
                    if (targetState != null) slideInHorizontally(motion.defaultSpatialSpec()) { it / 4 } + fadeIn(motion.defaultEffectsSpec()) togetherWith fadeOut(motion.fastEffectsSpec())
                    else fadeIn(motion.defaultEffectsSpec()) togetherWith slideOutHorizontally(motion.defaultSpatialSpec()) { it / 4 } + fadeOut(motion.fastEffectsSpec())
                },
            ) { film ->
                if (film == null) Films(films, grid, beside = null) { chosenId = it.id } else FilmPage(film, back = { chosenId = null })
            }
        }
    }
}

/** The list of films. [beside] is the one shown next to it, if there is room for one. */
@Composable
private fun Films(films: List<LibraryFile>, grid: LazyGridState, beside: LibraryFile?, open: (LibraryFile) -> Unit) {
    Page("Movies", selectable = films) { padding ->
        LazyVerticalGrid(
            GridCells.Adaptive(FilmWidth - 12.dp), Modifier.fillMaxSize(), grid, padding.inset(),
            verticalArrangement = Arrangement.spacedBy(12.dp), horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            items(films, { it.id }) { FilmCard(it, Modifier.animateItem(), selectable = true, showsMenu = beside == null, current = it.id == beside?.id, open = open) }
        }
    }
}

@Composable
fun LibraryPage() {
    val library = LocalLibrary.current
    val go = LocalGo.current
    val shown = Kind.entries.filter { it.files(library).isNotEmpty() }
    Page("Library", actions = { AccountButton() }) { padding ->
        if (shown.isEmpty()) {
            Empty(R.drawable.ic_video_library, "Your library is empty", library.emptyDetail)
            return@Page
        }
        LazyVerticalGrid(
            GridCells.Adaptive(FilmWidth), Modifier.fillMaxSize(), contentPadding = padding.inset(),
            verticalArrangement = Arrangement.spacedBy(12.dp), horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            wide("kinds") {
                Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    shown.forEachIndexed { at, kind -> KindRow(kind, at, shown.size) { go.kind(kind) } }
                }
            }
            val recent = library.movies.take(10)
            if (recent.isNotEmpty()) {
                wide("recent") { Heading("Recently added", Modifier.padding(top = 12.dp)) { go.kind(Kind.RECENT) } }
                items(recent, { it.id }) { FilmCard(it) }
            }
        }
    }
}

@Composable
private fun KindRow(kind: Kind, at: Int, count: Int, open: () -> Unit) {
    val library = LocalLibrary.current
    val colors = MaterialTheme.colorScheme
    Row(
        Modifier.fillMaxWidth().clip(groupShape(at, count)).background(colors.surfaceContainer).clickable(onClick = open).padding(16.dp),
        Arrangement.spacedBy(16.dp), Alignment.CenterVertically,
    ) {
        Box(Modifier.size(40.dp).background(colors.primaryContainer, CircleShape), Alignment.Center) { Symbol(kind.icon, null, tint = colors.onPrimaryContainer) }
        Text(kind.label, Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
        Text("${kind.files(library).size}", color = colors.onSurfaceVariant, style = MaterialTheme.typography.bodyLarge)
        Symbol(R.drawable.ic_chevron_right, null, tint = colors.onSurfaceVariant)
    }
}

@Composable
fun SearchPage() {
    val library = LocalLibrary.current
    var query by rememberSaveable { mutableStateOf("") }
    Scaffold(
        topBar = {
            TextField(
                query, { query = it }, Modifier.fillMaxWidth().statusBarsPadding().padding(horizontal = Gutter, vertical = 8.dp),
                placeholder = { Text(if (library.manages) "Search movies, photos and files" else "Search movies") }, singleLine = true, shape = CircleShape,
                leadingIcon = { Symbol(R.drawable.ic_search, null, Modifier.padding(start = 8.dp)) },
                trailingIcon = { if (query.isNotEmpty()) IconButton({ query = "" }) { Symbol(R.drawable.ic_close, "Clear") } },
                colors = TextFieldDefaults.colors(
                    focusedContainerColor = MaterialTheme.colorScheme.surfaceContainerHigh, unfocusedContainerColor = MaterialTheme.colorScheme.surfaceContainerHigh,
                    focusedIndicatorColor = Color.Transparent, unfocusedIndicatorColor = Color.Transparent,
                ),
                keyboardOptions = KeyboardOptions(autoCorrectEnabled = false, imeAction = ImeAction.Search),
            )
        },
    ) { padding ->
        if (query.isBlank()) {
            LazyVerticalGrid(
                GridCells.Adaptive(FilmWidth), Modifier.fillMaxSize(), contentPadding = padding.inset(24),
                verticalArrangement = Arrangement.spacedBy(12.dp), horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) { items(Kind.entries.filter { it.files(library).isNotEmpty() }) { KindTile(it) } }
        } else Results(library.search(query), query, padding)
    }
}

@Composable
private fun Results(found: List<LibraryFile>, query: String, padding: PaddingValues) {
    if (found.isEmpty()) return Empty(R.drawable.ic_search, "No results for “${query.trim()}”", "Check the spelling or try another word.")
    LazyVerticalGrid(
        GridCells.Adaptive(FilmWidth), Modifier.fillMaxSize(), contentPadding = padding.inset(24),
        verticalArrangement = Arrangement.spacedBy(12.dp), horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        val films = found.filter { it.isVideo }
        val photos = found.filter { it.isImage }
        val rest = found.filter { !it.isVideo && !it.isImage }
        if (films.isNotEmpty()) { wide("movies") { Heading("Movies") }; items(films, { it.id }) { FilmCard(it) } }
        if (photos.isNotEmpty()) { wide("photos") { Heading("Photos") }; items(photos, { it.id }) { PhotoTile(it) } }
        if (rest.isNotEmpty()) wide("files") {
            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Heading("Files", Modifier.padding(bottom = 6.dp))
                rest.forEachIndexed { at, file -> FileRow(file, groupShape(at, rest.size)) }
            }
        }
    }
}

/** A way into one kind, in one of the phone's own colours. */
@Composable
private fun KindTile(kind: Kind) {
    val go = LocalGo.current
    val colors = MaterialTheme.colorScheme
    val (ground, ink) = when (kind.ordinal % 3) {
        0 -> colors.primaryContainer to colors.onPrimaryContainer
        1 -> colors.tertiaryContainer to colors.onTertiaryContainer
        else -> colors.secondaryContainer to colors.onSecondaryContainer
    }
    Box(Modifier.fillMaxWidth().height(112.dp).clip(MaterialTheme.shapes.extraLarge).background(ground).clickable { go.kind(kind) }.padding(16.dp)) {
        Text(kind.label, Modifier.align(Alignment.BottomStart), ink, style = MaterialTheme.typography.titleMediumEmphasized)
        Emblem(kind.icon, 48.dp, MaterialShapes.Cookie7Sided.toShape(), ink.copy(alpha = 0.14f), ink, 0f, Modifier.align(Alignment.TopEnd))
    }
}
