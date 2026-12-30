package local.personallibrary.android.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import java.time.format.FormatStyle
import local.personallibrary.android.R
import local.personallibrary.android.data.LibraryFile
import local.personallibrary.android.data.lengthText

/** A film's own page. Without [back] it is the second pane, beside the list. */
@Composable
fun FilmPage(file: LibraryFile, back: (() -> Unit)?) {
    val library = LocalLibrary.current
    val go = LocalGo.current
    Scaffold(
        topBar = {
            TopAppBar(
                title = {},
                navigationIcon = { if (back != null) IconButton(back) { Symbol(R.drawable.ic_arrow_back, "Back") } },
                actions = {
                    if (library.manages) IconButton({ library.save(file) }) { Symbol(R.drawable.ic_download, "Save a copy") }
                    MoreButton(file)
                },
            )
        },
    ) { padding ->
        BoxWithConstraints(Modifier.fillMaxSize().padding(padding)) {
            val others = library.movies.filter { it.id != file.id }.take(12)
            if (maxWidth >= 640.dp) {
                // Open: the film on one side of the fold, everything about it on the other.
                Row(Modifier.fillMaxSize().padding(horizontal = 24.dp), Arrangement.spacedBy(24.dp)) {
                    Column(Modifier.weight(1f).fillMaxHeight().verticalScroll(rememberScrollState()).padding(bottom = 24.dp), Arrangement.spacedBy(20.dp)) {
                        ArtworkImage(file, Modifier.fillMaxWidth().aspectRatio(16f / 10).clip(MaterialTheme.shapes.extraLarge))
                        Headline(file)
                    }
                    LazyColumn(Modifier.weight(1f).fillMaxHeight(), contentPadding = PaddingValues(bottom = 24.dp), verticalArrangement = Arrangement.spacedBy(24.dp)) {
                        item { Facts(file) }
                        shelf("More movies", others, { go.kind(Kind.MOVIES) }, gutter = 0.dp) { FilmCard(it, Modifier.width(200.dp)) }
                    }
                }
            } else {
                LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 24.dp), verticalArrangement = Arrangement.spacedBy(24.dp)) {
                    item {
                        Column(Modifier.padding(horizontal = Gutter), Arrangement.spacedBy(20.dp)) {
                            ArtworkImage(file, Modifier.fillMaxWidth().aspectRatio(16f / 10).clip(MaterialTheme.shapes.extraLarge))
                            Headline(file)
                        }
                    }
                    // Beside the list there is no need for a second one.
                    if (back != null) shelf("More movies", others, { go.kind(Kind.MOVIES) }) { FilmCard(it, Modifier.width(200.dp)) }
                    item { Facts(file, Modifier.padding(horizontal = Gutter)) }
                }
            }
        }
    }
}

/** The title, what it is, and the button to watch it. */
@Composable
private fun Headline(file: LibraryFile) {
    val library = LocalLibrary.current
    val position = library.positions[file.id]
    val length = rememberLength(file)
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(file.title, Modifier.semantics { heading() }, style = MaterialTheme.typography.headlineLargeEmphasized)
        Text(
            listOfNotNull("Movie", length?.let(::lengthText), file.format, file.formattedSize).joinToString(" · "),
            color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodyLarge,
        )
        if (position != null) LinearProgressIndicator(
            { position.fraction }, Modifier.fillMaxWidth().padding(top = 8.dp).semantics { contentDescription = "Watched" }, drawStopIndicator = {},
        )
        val size = ButtonDefaults.MediumContainerHeight
        Button(
            { library.open = file }, modifier = Modifier.fillMaxWidth().padding(top = 8.dp).heightIn(min = size),
            shapes = ButtonDefaults.shapesFor(size), contentPadding = ButtonDefaults.contentPaddingFor(size),
        ) {
            Symbol(R.drawable.ic_play_arrow_filled, null, Modifier.size(ButtonDefaults.iconSizeFor(size)))
            Text(if (position != null) "Resume · ${position.timeLeft}" else "Play", Modifier.padding(start = ButtonDefaults.iconSpacingFor(size)), style = ButtonDefaults.textStyleFor(size))
        }
    }
}

@Composable
private fun Facts(file: LibraryFile, modifier: Modifier = Modifier) {
    val length = rememberLength(file)
    val facts = listOfNotNull(
        "File" to file.name, "Size" to file.formattedSize, length?.let { "Length" to lengthText(it) }, "Added" to file.modified.dateText(FormatStyle.LONG),
    )
    Column(modifier, Arrangement.spacedBy(2.dp)) {
        Heading("Information", Modifier.padding(bottom = 6.dp))
        facts.forEachIndexed { at, (name, value) ->
            Column(Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.surfaceContainer, groupShape(at, facts.size)).padding(horizontal = 16.dp, vertical = 12.dp).semantics(mergeDescendants = true) {}) {
                Text(name, style = MaterialTheme.typography.titleSmall)
                Text(value, color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodyMedium)
            }
        }
    }
}
