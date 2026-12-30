package local.personallibrary.android.ui

import androidx.annotation.DrawableRes
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.shrinkVertically
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearWavyProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.adaptive.currentWindowAdaptiveInfo
import androidx.compose.material3.adaptive.navigationsuite.NavigationSuiteItem
import androidx.compose.material3.adaptive.navigationsuite.NavigationSuiteScaffold
import androidx.compose.material3.adaptive.navigationsuite.NavigationSuiteScaffoldDefaults
import androidx.compose.material3.adaptive.navigationsuite.NavigationSuiteType
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.navigation.NavGraph.Companion.findStartDestination
import androidx.navigation.NavHostController
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.rememberNavController
import kotlin.math.roundToInt
import local.personallibrary.android.R
import local.personallibrary.android.data.Library
import local.personallibrary.android.data.LibraryFile

/** One kind of thing in the library, with a page of its own. */
enum class Kind(val label: String, @DrawableRes val icon: Int) {
    WATCHING("Continue watching", R.drawable.ic_play_circle),
    RECENT("Recently added", R.drawable.ic_schedule),
    MOVIES("Movies", R.drawable.ic_movie),
    PHOTOS("Photos", R.drawable.ic_photo_library),
    AUDIO("Audio", R.drawable.ic_graphic_eq),
    FILES("Files", R.drawable.ic_folder);

    fun files(library: Library): List<LibraryFile> = when (this) {
        WATCHING -> library.inProgress
        RECENT -> library.files.filter { it.isVideo || it.isImage }
        MOVIES -> library.movies
        PHOTOS -> library.photos
        AUDIO -> library.files.filter { it.isAudio }
        FILES -> if (library.manages) library.files else emptyList() // for a viewer it would only repeat the movies
    }
}

private enum class Tab(val label: String, @DrawableRes val icon: Int, @DrawableRes val chosen: Int) {
    HOME("Home", R.drawable.ic_home, R.drawable.ic_home_filled),
    MOVIES("Movies", R.drawable.ic_movie, R.drawable.ic_movie_filled),
    PHOTOS("Photos", R.drawable.ic_photo_library, R.drawable.ic_photo_library_filled),
    LIBRARY("Library", R.drawable.ic_video_library, R.drawable.ic_video_library_filled),
    SEARCH("Search", R.drawable.ic_search, R.drawable.ic_search);

    val route = name.lowercase()
}

/** Opens a film's own page, or the page of one kind. */
class Go(private val navigation: NavHostController) {
    fun film(file: LibraryFile) = navigation.navigate("film/${file.id}")
    fun kind(kind: Kind) = navigation.navigate("kind/${kind.name}")
    fun back() { navigation.popBackStack() }
}

val LocalGo = staticCompositionLocalOf<Go> { error("No navigation") }

/** A bar along the foot of a folded phone, and a rail down the side of an open one. */
@Composable
fun Shell() {
    val library = LocalLibrary.current
    val navigation = rememberNavController()
    val entry by navigation.currentBackStackEntryAsState()
    val suggested = NavigationSuiteScaffoldDefaults.navigationSuiteType(currentWindowAdaptiveInfo())
    val rail = suggested == NavigationSuiteType.WideNavigationRailCollapsed || suggested == NavigationSuiteType.NavigationRail
    val suite = if (library.selection != null && !rail) NavigationSuiteType.None else suggested
    // The tab whose pages are open. A film or a kind belongs to the tab it was opened from.
    var tab by rememberSaveable { mutableStateOf(Tab.HOME) }

    LaunchedEffect(entry?.id) {
        library.selection = null
        Tab.entries.firstOrNull { it.route == entry?.destination?.route }?.let { tab = it }
    }
    LaunchedEffect(library.manages) {
        if (!library.manages && tab == Tab.PHOTOS) { navigation.open(Tab.HOME, again = false); tab = Tab.HOME }
    }
    Awake(library.transfers.isNotEmpty())
    CompositionLocalProvider(LocalGo provides Go(navigation)) {
        WithDesk {
            NavigationSuiteScaffold(
                navigationSuiteType = suite,
                navigationItemVerticalArrangement = Arrangement.Center,
                navigationItems = {
                    Tab.entries.filter { it != Tab.PHOTOS || library.manages }.forEach {
                        NavigationSuiteItem(
                            selected = it == tab,
                            onClick = { navigation.open(it, again = it == tab); tab = it },
                            icon = { Symbol(if (it == tab) it.chosen else it.icon, null) },
                            label = { Text(it.label) },
                            navigationSuiteType = suite,
                        )
                    }
                },
            ) {
                Column {
                    Box(Modifier.weight(1f)) {
                        Pages(navigation)
                        if (library.open == null) Messages(Modifier.align(Alignment.BottomCenter))
                    }
                    AnimatedVisibility(library.transfers.isNotEmpty(), enter = expandVertically() + fadeIn(), exit = shrinkVertically() + fadeOut()) { TransferBar() }
                }
            }
            if (library.staged.isNotEmpty()) UploadSheet()
            if (library.deleting.isNotEmpty()) DeleteDialog()
        }
    }
}

/** Each tab keeps its place. Pressing the open one again goes back to its first page. */
private fun NavHostController.open(tab: Tab, again: Boolean) {
    if (again) { popBackStack(tab.route, inclusive = false); return }
    navigate(tab.route) {
        popUpTo(graph.findStartDestination().id) { saveState = true }
        launchSingleTop = true
        restoreState = true
    }
}

@Composable
private fun Pages(navigation: NavHostController) {
    val library = LocalLibrary.current
    val motion = MaterialTheme.motionScheme
    fun deeper(route: String?) = route?.contains('/') == true
    NavHost(
        navigation, Tab.HOME.route,
        // Tabs fade through. Pages slide in from the side they lead to.
        enterTransition = {
            if (deeper(targetState.destination.route)) slideInHorizontally(motion.defaultSpatialSpec()) { it / 4 } + fadeIn(motion.defaultEffectsSpec())
            else scaleIn(motion.defaultSpatialSpec(), 0.97f) + fadeIn(motion.defaultEffectsSpec())
        },
        exitTransition = { fadeOut(motion.fastEffectsSpec()) },
        popEnterTransition = { fadeIn(motion.defaultEffectsSpec()) },
        popExitTransition = {
            if (deeper(initialState.destination.route)) slideOutHorizontally(motion.defaultSpatialSpec()) { it / 4 } + fadeOut(motion.fastEffectsSpec())
            else fadeOut(motion.fastEffectsSpec())
        },
    ) {
        composable(Tab.HOME.route) { HomePage() }
        composable(Tab.MOVIES.route) { MoviesPage() }
        composable(Tab.PHOTOS.route) { KindPage(Kind.PHOTOS) }
        composable(Tab.LIBRARY.route) { LibraryPage() }
        composable(Tab.SEARCH.route) { SearchPage() }
        composable("kind/{kind}") { KindPage(Kind.valueOf(it.arguments!!.getString("kind")!!), back = { navigation.popBackStack() }) }
        composable("film/{id}") { entry ->
            val file = library.files.firstOrNull { it.id == entry.arguments!!.getString("id") }
            if (file != null) FilmPage(file, back = { navigation.popBackStack() })
            else LaunchedEffect(Unit) { navigation.popBackStack() }
        }
    }
}

/** Keeps the screen on, because Android may stop an app whose screen has gone dark. */
@Composable
fun Awake(on: Boolean) {
    val view = LocalView.current
    DisposableEffect(on) {
        view.keepScreenOn = on
        onDispose { view.keepScreenOn = false }
    }
}

/** What is uploading or saving, just above the tabs. */
@Composable
private fun TransferBar() {
    val library = LocalLibrary.current
    val desk = LocalDesk.current
    val item = library.transfers.firstOrNull() ?: return
    val more = library.transfers.size - 1
    Surface(
        Modifier.fillMaxWidth().windowInsetsPadding(WindowInsets.navigationBars).padding(horizontal = 12.dp, vertical = 8.dp),
        shape = MaterialTheme.shapes.extraLarge, color = MaterialTheme.colorScheme.secondaryContainer,
    ) {
        Row(Modifier.padding(start = 16.dp, end = 4.dp, top = 8.dp, bottom = 8.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            if (item.takesThumbnail) {
                ThumbnailSlot(
                    item.thumbnail,
                    Modifier.size(64.dp, 36.dp).clip(MaterialTheme.shapes.small)
                        .clickable(onClickLabel = if (item.thumbnail == null) "Add a thumbnail" else "Change the thumbnail") { desk.chooseThumbnail(ThumbnailTarget.Moving(item)) },
                )
            }
            Column(Modifier.weight(1f), Arrangement.spacedBy(8.dp)) {
                Row {
                    Text(if (more > 0) "${item.label} (+$more)" else item.label, Modifier.weight(1f), style = MaterialTheme.typography.labelLarge, maxLines = 1, overflow = TextOverflow.MiddleEllipsis)
                    Text("${(item.fraction * 100).roundToInt()}%", Modifier.padding(start = 8.dp), style = MaterialTheme.typography.labelLarge)
                }
                LinearWavyProgressIndicator({ item.fraction }, Modifier.fillMaxWidth().semantics { contentDescription = item.label })
            }
            IconButton({ library.cancel(item) }) { Symbol(R.drawable.ic_close, "Cancel") }
        }
    }
}

@Composable
private fun DeleteDialog() {
    val library = LocalLibrary.current
    val targets = library.deleting
    val one = targets.size == 1
    AlertDialog(
        onDismissRequest = { library.deleting = emptyList() },
        icon = { Symbol(R.drawable.ic_delete, null) },
        title = { Text(if (one) "Delete “${targets[0].title}”?" else "Delete ${targets.size} files?") },
        text = { Text("This removes ${if (one) "it" else "them"} from your storage for good. It can't be undone.") },
        confirmButton = {
            TextButton({ library.deleting = emptyList(); library.delete(targets) }, colors = ButtonDefaults.textButtonColors(contentColor = MaterialTheme.colorScheme.error)) { Text("Delete") }
        },
        dismissButton = { TextButton({ library.deleting = emptyList() }) { Text("Cancel") } },
    )
}
