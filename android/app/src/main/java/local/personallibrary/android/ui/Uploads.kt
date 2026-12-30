package local.personallibrary.android.ui

import android.graphics.BitmapFactory
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts.OpenMultipleDocuments
import androidx.activity.result.contract.ActivityResultContracts.PickMultipleVisualMedia
import androidx.activity.result.contract.ActivityResultContracts.PickVisualMedia
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import local.personallibrary.android.R
import local.personallibrary.android.data.ArtworkStore
import local.personallibrary.android.data.LibraryFile
import local.personallibrary.android.data.StagedUpload
import local.personallibrary.android.data.Transfer
import local.personallibrary.android.data.movieTitle

/** What a chosen thumbnail is for. */
sealed interface ThumbnailTarget {
    class Stored(val file: LibraryFile) : ThumbnailTarget
    class Staged(val item: StagedUpload) : ThumbnailTarget
    class Moving(val transfer: Transfer) : ThumbnailTarget
}

/** The phone's own pickers, opened from anywhere in the library. */
class Desk(val chooseFiles: () -> Unit, val chooseMedia: () -> Unit, val chooseThumbnail: (ThumbnailTarget) -> Unit)

val LocalDesk = staticCompositionLocalOf<Desk> { error("No desk") }

@Composable
fun WithDesk(content: @Composable () -> Unit) {
    val library = LocalLibrary.current
    val resolver = LocalContext.current.contentResolver
    val scope = rememberCoroutineScope()
    var target by remember { mutableStateOf<ThumbnailTarget?>(null) }

    fun use(picture: Uri, target: ThumbnailTarget) = scope.launch {
        val jpeg = withContext(Dispatchers.IO) {
            runCatching { resolver.openInputStream(picture)!!.use { it.readBytes() } }.getOrNull()?.let(ArtworkStore::thumbnail)
        }
        when {
            jpeg == null -> library.note = local.personallibrary.android.data.Note("That picture couldn't be read. Try another one.")
            target is ThumbnailTarget.Stored -> library.setThumbnail(jpeg, target.file)
            target is ThumbnailTarget.Staged -> target.item.thumbnail = jpeg
            target is ThumbnailTarget.Moving -> library.attach(jpeg, target.transfer)
        }
    }

    val files = rememberLauncherForActivityResult(OpenMultipleDocuments()) { library.stage(it) }
    val media = rememberLauncherForActivityResult(PickMultipleVisualMedia()) { library.stage(it) }
    val picture = rememberLauncherForActivityResult(PickVisualMedia()) { uri -> target?.let { if (uri != null) use(uri, it) }; target = null }
    val desk = remember {
        Desk(
            chooseFiles = { files.launch(arrayOf("*/*")) },
            chooseMedia = { media.launch(PickVisualMediaRequest(PickVisualMedia.ImageAndVideo)) },
            chooseThumbnail = { target = it; picture.launch(PickVisualMediaRequest(PickVisualMedia.ImageOnly)) },
        )
    }
    CompositionLocalProvider(LocalDesk provides desk, content = content)
}

/** A 16:9 space for a thumbnail: the picture, or an invitation to add one. */
@Composable
fun ThumbnailSlot(jpeg: ByteArray?, modifier: Modifier = Modifier) {
    val picture = remember(jpeg) { jpeg?.let { BitmapFactory.decodeByteArray(it, 0, it.size)?.asImageBitmap() } }
    Box(modifier.background(MaterialTheme.colorScheme.surfaceContainerHighest), Alignment.Center) {
        if (picture != null) Image(picture, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
        else Symbol(R.drawable.ic_add_photo_alternate, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
fun UploadSheet() {
    val library = LocalLibrary.current
    val items = library.staged
    ModalBottomSheet({ library.staged = emptyList() }) {
        Column(Modifier.padding(horizontal = 24.dp)) {
            Text("Add thumbnails", style = MaterialTheme.typography.headlineSmallEmphasized)
            Text(
                "Thumbnails are optional. You can also add one while a film uploads, or later from its menu.",
                Modifier.padding(top = 8.dp), MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodyMedium,
            )
        }
        LazyColumn(Modifier.weight(1f, fill = false), contentPadding = PaddingValues(24.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            items(items) { StagedRow(it) }
        }
        Row(Modifier.fillMaxWidth().padding(start = 24.dp, end = 24.dp, bottom = 16.dp), Arrangement.End) {
            TextButton({ library.staged = emptyList() }, shapes = ButtonDefaults.shapes()) { Text("Cancel") }
            Button(library::uploadStaged, modifier = Modifier.padding(start = 8.dp), shapes = ButtonDefaults.shapes()) { Text(if (items.size == 1) "Upload" else "Upload ${items.size}") }
        }
    }
}

@Composable
private fun StagedRow(item: StagedUpload) {
    val desk = LocalDesk.current
    val name = item.file.name
    Row(horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
        val space = Modifier.size(128.dp, 72.dp).clip(MaterialTheme.shapes.large)
        if (item.isVideo) {
            ThumbnailSlot(item.thumbnail, space.clickable(onClickLabel = "Choose a thumbnail for $name") { desk.chooseThumbnail(ThumbnailTarget.Staged(item)) })
        } else {
            Box(space.background(MaterialTheme.colorScheme.surfaceContainerHighest), Alignment.Center) { Symbol(R.drawable.ic_draft, null) }
        }
        Column {
            Text(if (item.isVideo) movieTitle(name) else name, style = MaterialTheme.typography.titleMedium, maxLines = 2, overflow = TextOverflow.Ellipsis)
            if (item.isVideo) Row {
                TextButton({ desk.chooseThumbnail(ThumbnailTarget.Staged(item)) }, contentPadding = PaddingValues(end = 12.dp)) { Text(if (item.thumbnail == null) "Choose picture" else "Change") }
                if (item.thumbnail != null) TextButton({ item.thumbnail = null }) { Text("Remove") }
            }
        }
    }
}
