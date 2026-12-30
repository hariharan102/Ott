package local.personallibrary.android.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.FloatingActionButtonMenu
import androidx.compose.material3.FloatingActionButtonMenuItem
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.MediumFlexibleTopAppBar
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.ToggleFloatingActionButton
import androidx.compose.material3.ToggleFloatingActionButtonDefaults.animateIcon
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import local.personallibrary.android.R
import local.personallibrary.android.data.LibraryFile

/**
 * The frame of every page: a title that shrinks as the page scrolls, the upload button, and pulling down to refresh.
 * With [selectable] files, the title bar turns into the one for selecting.
 */
@Composable
fun Page(
    title: String,
    back: (() -> Unit)? = null,
    selectable: List<LibraryFile> = emptyList(),
    uploads: Boolean = true,
    actions: @Composable RowScope.() -> Unit = {},
    content: @Composable (PaddingValues) -> Unit,
) {
    val library = LocalLibrary.current
    val scroll = TopAppBarDefaults.exitUntilCollapsedScrollBehavior()
    val selection = library.selection?.takeIf { selectable.isNotEmpty() }
    BackHandler(selection != null) { library.selection = null }
    Scaffold(
        Modifier.nestedScroll(scroll.nestedScrollConnection),
        topBar = {
            if (selection != null) TopAppBar(
                title = { Text(if (selection.isEmpty()) "Select files" else "${selection.size} selected") },
                navigationIcon = { IconButton({ library.selection = null }) { Symbol(R.drawable.ic_close, "Stop selecting") } },
                actions = {
                    IconButton({ library.selection = selectable.map { it.id }.toSet() }) { Symbol(R.drawable.ic_select_all, "Select all") }
                    IconButton(library::confirmDeletingSelected, enabled = selection.isNotEmpty()) { Symbol(R.drawable.ic_delete, "Delete") }
                },
                colors = TopAppBarDefaults.topAppBarColors(containerColor = MaterialTheme.colorScheme.surfaceContainerHigh),
            ) else MediumFlexibleTopAppBar(
                title = { Text(title, maxLines = 1, overflow = TextOverflow.Ellipsis) },
                navigationIcon = { if (back != null) IconButton(back) { Symbol(R.drawable.ic_arrow_back, "Back") } },
                actions = {
                    if (selectable.isNotEmpty() && library.manages) IconButton({ library.selection = emptySet() }) { Symbol(R.drawable.ic_checklist, "Select") }
                    actions()
                },
                scrollBehavior = scroll,
            )
        },
        floatingActionButton = { if (uploads && library.manages && selection == null) UploadButton() },
    ) { padding ->
        PullToRefreshBox(library.refreshing, { library.pull() }) { content(padding) }
    }
}

/** Room for a page's last row to clear the upload button. */
fun PaddingValues.inset(bottom: Int = 96) = PaddingValues(start = Gutter, end = Gutter, top = calculateTopPadding() + 8.dp, bottom = calculateBottomPadding() + bottom.dp)

@Composable
private fun UploadButton() {
    val desk = LocalDesk.current
    var open by rememberSaveable { mutableStateOf(false) }
    BackHandler(open) { open = false }
    val upload = painterResource(R.drawable.ic_upload)
    val close = painterResource(R.drawable.ic_close)
    FloatingActionButtonMenu(
        open,
        // The menu brings a margin of its own, which the page has already left.
        modifier = Modifier.offset(16.dp, 16.dp),
        button = {
            ToggleFloatingActionButton(open, { open = it }, Modifier.semantics { contentDescription = if (open) "Close" else "Upload" }) {
                androidx.compose.material3.Icon(if (checkedProgress > 0.5f) close else upload, null, Modifier.animateIcon({ checkedProgress }))
            }
        },
    ) {
        FloatingActionButtonMenuItem({ open = false; desk.chooseMedia() }, { Text("Photos and videos") }, { Symbol(R.drawable.ic_photo_library, null) })
        FloatingActionButtonMenuItem({ open = false; desk.chooseFiles() }, { Text("Files") }, { Symbol(R.drawable.ic_folder, null) })
    }
}

@Composable
fun AccountButton() {
    val library = LocalLibrary.current
    val colors = MaterialTheme.colorScheme
    var open by remember { mutableStateOf(false) }
    Box(Modifier.padding(horizontal = 8.dp)) {
        Box(
            Modifier.size(48.dp).clip(CircleShape).clickable(onClickLabel = "Open", role = Role.Button) { open = true }.semantics { contentDescription = "Account" },
            Alignment.Center,
        ) {
            Box(Modifier.size(32.dp).background(colors.primary, CircleShape), Alignment.Center) {
                Text(library.email.take(1).uppercase(), color = colors.onPrimary, style = MaterialTheme.typography.titleSmall)
            }
        }
        DropdownMenu(open, { open = false }, shape = MaterialTheme.shapes.large) {
            Text(if (library.manages) "${library.email} (admin)" else library.email, Modifier.padding(horizontal = 16.dp, vertical = 8.dp), colors.onSurfaceVariant, style = MaterialTheme.typography.bodyMedium)
            DropdownMenuItem({ Text("Sign out") }, { open = false; library.signOut() }, leadingIcon = { Symbol(R.drawable.ic_logout, null) })
        }
    }
}

/** A heading, with an arrow when there is a page behind it. */
@Composable
fun Heading(text: String, modifier: Modifier = Modifier, open: (() -> Unit)? = null) {
    Row(
        modifier.clip(MaterialTheme.shapes.small).then(if (open != null) Modifier.clickable(onClickLabel = "See all", onClick = open) else Modifier).padding(vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(text, Modifier.semantics { heading() }, style = MaterialTheme.typography.titleLargeEmphasized)
        if (open != null) Symbol(R.drawable.ic_chevron_right, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}
