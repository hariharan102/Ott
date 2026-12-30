package local.personallibrary.android.ui

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.MenuDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import kotlin.time.Instant
import kotlin.time.toJavaInstant
import local.personallibrary.android.R
import local.personallibrary.android.data.Artwork
import local.personallibrary.android.data.LibraryFile
import local.personallibrary.android.data.lengthText

fun Instant.dateText(style: FormatStyle = FormatStyle.MEDIUM): String =
    DateTimeFormatter.ofLocalizedDate(style).format(toJavaInstant().atZone(ZoneId.systemDefault()))

val LibraryFile.icon get() = when {
    isVideo -> R.drawable.ic_movie
    isImage -> R.drawable.ic_photo_library
    isAudio -> R.drawable.ic_graphic_eq
    else -> R.drawable.ic_draft
}

/** The picture, and whether there is known to be none. */
@Composable
fun rememberArtwork(file: LibraryFile): Pair<Artwork?, Boolean> {
    val store = LocalLibrary.current.artwork
    var artwork by remember(file.id, file.thumbnail) { mutableStateOf(store.ready(file)) }
    var missing by remember(file.id, file.thumbnail) { mutableStateOf(false) }
    LaunchedEffect(file.id, file.thumbnail) {
        if (artwork == null) { artwork = store.artwork(file); missing = artwork == null }
    }
    return artwork to missing
}

/** How long a film is, once its picture or an earlier viewing has told. */
@Composable
fun rememberLength(file: LibraryFile): Double? =
    rememberArtwork(file).first?.duration ?: LocalLibrary.current.positions[file.id]?.duration

@Composable
fun ArtworkImage(file: LibraryFile, modifier: Modifier = Modifier) {
    val (artwork, missing) = rememberArtwork(file)
    val shown by animateFloatAsState(if (artwork != null) 1f else 0f, MaterialTheme.motionScheme.defaultEffectsSpec(), label = "artwork")
    Box(modifier.background(MaterialTheme.colorScheme.surfaceContainerHighest), Alignment.Center) {
        if (artwork != null) Image(artwork.image, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop, alpha = shown)
        else if (missing) Symbol(file.icon, null, Modifier.size(32.dp), MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

/** Everything that can be done with one file. */
@Composable
fun MoreButton(file: LibraryFile, modifier: Modifier = Modifier, tint: Color = LocalContentColor.current) {
    var open by remember { mutableStateOf(false) }
    Box(modifier) {
        IconButton({ open = true }) { Symbol(R.drawable.ic_more_vert, "More for ${file.title}", tint = tint) }
        FileMenu(file, open) { open = false }
    }
}

@Composable
fun FileMenu(file: LibraryFile, open: Boolean, close: () -> Unit) {
    val library = LocalLibrary.current
    val desk = LocalDesk.current
    @Composable
    fun item(label: String, icon: Int, danger: Boolean = false, action: () -> Unit) {
        val color = if (danger) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurface
        DropdownMenuItem(
            { Text(label) }, { close(); action() }, leadingIcon = { Symbol(icon, null) },
            colors = MenuDefaults.itemColors(textColor = color, leadingIconColor = if (danger) color else MaterialTheme.colorScheme.onSurfaceVariant),
        )
    }
    DropdownMenu(open, close, shape = MaterialTheme.shapes.large) {
        if (file.isPlayable) item("Play", R.drawable.ic_play_circle) { library.open = file }
        if (file.isImage) item("Open", R.drawable.ic_photo_library) { library.open = file }
        if (library.manages) item("Save a copy", R.drawable.ic_download) { library.save(file) }
        if (file.isVideo && library.manages) {
            item(if (file.thumbnail == null) "Add thumbnail" else "Change thumbnail", R.drawable.ic_add_photo_alternate) { desk.chooseThumbnail(ThumbnailTarget.Stored(file)) }
            if (file.thumbnail != null) item("Remove thumbnail", R.drawable.ic_hide_image) { library.setThumbnail(null, file) }
        }
        if (file.id in library.positions) item("Forget position", R.drawable.ic_history) { library.forgetPosition(file) }
        if (library.manages) {
            HorizontalDivider(Modifier.padding(vertical = 4.dp))
            item("Delete", R.drawable.ic_delete, danger = true) { library.deleting = listOf(file) }
        }
    }
}

/**
 * A press opens the file, or marks it while files are being selected. A long press starts selecting where that is allowed,
 * and opens the menu anywhere else.
 */
@Composable
private fun Pressable(file: LibraryFile, mayBeSelected: Boolean, label: String, shape: Shape, modifier: Modifier, open: () -> Unit, content: @Composable BoxScope.(chosen: Boolean) -> Unit) {
    val library = LocalLibrary.current
    val selectable = mayBeSelected && library.manages
    val selection = library.selection
    val chosen = selection != null && file.id in selection
    var menu by remember { mutableStateOf(false) }
    val size by animateFloatAsState(if (chosen) 0.92f else 1f, MaterialTheme.motionScheme.fastSpatialSpec(), label = "chosen")
    Box(
        modifier.scale(size).clip(shape)
            .combinedClickable(
                onClickLabel = label,
                onLongClickLabel = if (selectable) "Select" else "More",
                onLongClick = { if (selectable) library.toggle(file) else menu = true },
            ) { if (selection != null) library.toggle(file) else open() }
            .semantics { if (selection != null) selected = chosen },
    ) {
        content(chosen)
        FileMenu(file, menu) { menu = false }
    }
}

/** Marks a card or a photo while things are being selected. */
@Composable
private fun SelectionMark(chosen: Boolean, modifier: Modifier = Modifier) {
    val colors = MaterialTheme.colorScheme
    if (chosen) Box(modifier.padding(8.dp).size(24.dp).background(colors.onPrimary, CircleShape)) { Symbol(R.drawable.ic_check_circle_filled, null, tint = colors.primary) }
    else Symbol(R.drawable.ic_radio_button_unchecked, null, modifier.padding(8.dp), Color.White)
}

/** A film that is under way plays on. Any other opens its own page first. */
@Composable
fun FilmCard(file: LibraryFile, modifier: Modifier = Modifier, resumes: Boolean = false, selectable: Boolean = false, showsMenu: Boolean = true, current: Boolean = false, open: ((LibraryFile) -> Unit)? = null) {
    val library = LocalLibrary.current
    val go = LocalGo.current
    val position = library.positions[file.id]
    val length = rememberLength(file)
    Pressable(
        file, selectable, if (resumes) "Resume" else "Open", MaterialTheme.shapes.large, modifier,
        open = { if (resumes || !file.isVideo) library.open = file else open?.invoke(file) ?: go.film(file) },
    ) { chosen ->
        // [current] marks the film whose page is open beside the list.
        Column(if (current) Modifier.background(MaterialTheme.colorScheme.secondaryContainer) else Modifier) {
            Box(Modifier.clip(MaterialTheme.shapes.large)) {
                ArtworkImage(file, Modifier.fillMaxWidth().aspectRatio(16f / 9))
                if (position != null) LinearProgressIndicator(
                    { position.fraction }, Modifier.align(Alignment.BottomCenter).fillMaxWidth().padding(10.dp).semantics { contentDescription = "Watched" },
                    trackColor = Color.White.copy(alpha = 0.4f), drawStopIndicator = {},
                )
                if (library.selection != null) SelectionMark(chosen, Modifier.align(Alignment.TopEnd))
            }
            Row(Modifier.padding(start = if (current) 12.dp else 4.dp), verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f).padding(vertical = 8.dp)) {
                    Text(file.title, style = MaterialTheme.typography.titleSmall, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text(
                        position?.timeLeft ?: length?.let(::lengthText) ?: file.formattedSize,
                        color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodySmall, maxLines = 1,
                    )
                }
                if (showsMenu && library.selection == null) MoreButton(file, tint = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}

@Composable
fun PhotoTile(file: LibraryFile, modifier: Modifier = Modifier, selectable: Boolean = false) {
    val library = LocalLibrary.current
    Pressable(file, selectable, "Open", MaterialTheme.shapes.medium, modifier.semantics { contentDescription = file.title }, open = { library.open = file }) { chosen ->
        ArtworkImage(file, Modifier.fillMaxWidth().aspectRatio(1f))
        if (library.selection != null) SelectionMark(chosen, Modifier.align(Alignment.TopEnd))
    }
}

/** One of the files in a list, in the [shape] of its place there. */
@Composable
fun FileRow(file: LibraryFile, shape: Shape, modifier: Modifier = Modifier, selectable: Boolean = false) {
    val library = LocalLibrary.current
    val opens = file.isPlayable || file.isImage
    Pressable(file, selectable, if (opens) "Open" else "Save a copy", shape, modifier, open = { if (opens) library.open = file else library.save(file) }) { chosen ->
        val colors = MaterialTheme.colorScheme
        Row(
            Modifier.fillMaxWidth().background(if (chosen) colors.secondaryContainer else colors.surfaceContainer).padding(start = 16.dp, end = 4.dp, top = 12.dp, bottom = 12.dp),
            Arrangement.spacedBy(16.dp), Alignment.CenterVertically,
        ) {
            if (file.isVideo || file.isImage) ArtworkImage(file, Modifier.size(56.dp, 40.dp).clip(MaterialTheme.shapes.small))
            else Box(Modifier.size(56.dp, 40.dp).background(colors.secondaryContainer, MaterialTheme.shapes.small), Alignment.Center) { Symbol(file.icon, null, tint = colors.onSecondaryContainer) }
            Column(Modifier.weight(1f)) {
                Text(file.name, style = MaterialTheme.typography.titleMedium, maxLines = 1, overflow = TextOverflow.MiddleEllipsis)
                Text("${file.formattedSize} · ${file.modified.dateText()}", color = colors.onSurfaceVariant, style = MaterialTheme.typography.bodyMedium)
            }
            if (library.selection == null) MoreButton(file, tint = colors.onSurfaceVariant)
            else Box(Modifier.size(48.dp), Alignment.Center) { Symbol(if (chosen) R.drawable.ic_check_circle_filled else R.drawable.ic_radio_button_unchecked, null, tint = if (chosen) colors.primary else colors.onSurfaceVariant) }
        }
    }
}
