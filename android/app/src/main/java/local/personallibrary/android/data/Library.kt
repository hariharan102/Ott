package local.personallibrary.android.data

import android.content.ContentResolver
import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.os.Environment
import android.provider.MediaStore
import android.provider.OpenableColumns
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.edit
import java.io.IOException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/** Something uploading or saving. */
class Transfer(val label: String, val takesThumbnail: Boolean = false, thumbnail: ByteArray? = null) {
    var fraction by mutableStateOf(0f)
    var thumbnail by mutableStateOf(thumbnail)
    internal var job: Job? = null
}

/** A file waiting in the upload sheet. */
class StagedUpload(val file: LocalFile, val isVideo: Boolean) {
    var thumbnail by mutableStateOf<ByteArray?>(null)
}

/** Something to tell the person, and the copy it is about if there is one. */
data class Note(val text: String, val saved: Uri? = null, val type: String = "")

class Library(context: Context, val api: CloudApi, private val scope: CoroutineScope) {
    enum class Phase { OPENING, OFFLINE, SIGNED_OUT, READY }

    val artwork = ArtworkStore(api, context.cacheDir, scope)
    private val resolver: ContentResolver = context.contentResolver
    private val settings = context.getSharedPreferences("library", Context.MODE_PRIVATE)

    var phase by mutableStateOf(Phase.OPENING); private set
    var email by mutableStateOf(""); private set
    var files by mutableStateOf(emptyList<LibraryFile>()); private set
    /** Whether this person may upload, change and delete. The server decides; the screens only follow. */
    var manages by mutableStateOf(false); private set
    var refreshing by mutableStateOf(false); private set
    var positions by mutableStateOf(savedPositions()); private set
    val transfers = mutableStateListOf<Transfer>()
    var staged by mutableStateOf(emptyList<StagedUpload>())

    /** Null when nothing is being selected. */
    var selection by mutableStateOf<Set<String>?>(null)

    /** Files waiting for the person to confirm that they should go. */
    var deleting by mutableStateOf(emptyList<LibraryFile>())
    var note by mutableStateOf<Note?>(null)
    var open by mutableStateOf<LibraryFile?>(null)

    val movies by derivedStateOf { files.filter { it.isVideo } }
    val photos by derivedStateOf { files.filter { it.isImage } }
    val inProgress by derivedStateOf { files.filter { it.id in positions }.sortedByDescending { positions.getValue(it.id).watched } }

    /** One at a time, so a batch of large films does not split the connection. */
    private val queue = Mutex()

    fun search(text: String): List<LibraryFile> {
        val term = text.trim()
        return files.filter { it.name.contains(term, ignoreCase = true) || it.title.contains(term, ignoreCase = true) }
    }

    // MARK: Session

    suspend fun connect() {
        phase = Phase.OPENING
        try {
            email = api.currentUser()
            load()
            phase = Phase.READY
        } catch (problem: LibraryProblem) {
            phase = Phase.SIGNED_OUT
            if (!problem.needsSignIn) note = Note(problem.message)
        } catch (_: IOException) {
            phase = Phase.OFFLINE
        }
    }

    suspend fun signIn(email: String, password: String) {
        try {
            this.email = api.signIn(email, password)
            load()
            phase = Phase.READY
        } catch (problem: LibraryProblem) {
            note = Note(problem.message)
        } catch (_: IOException) {
            phase = Phase.OFFLINE
        }
    }

    fun signOut() = scope.launch {
        transfers.toList().forEach { it.job?.cancel() }
        reset()
        try { api.signOut() } catch (_: IOException) { } catch (_: LibraryProblem) { }
        artwork.clear()
    }

    suspend fun refresh() {
        if (phase != Phase.READY) return
        attempt {
            try {
                load()
            } catch (problem: LibraryProblem) {
                if (problem.status != 403) throw problem
                // Access was taken away while the app was open.
                transfers.toList().forEach { it.job?.cancel() }
                artwork.clear()
                reset()
                note = Note(problem.message)
                return@attempt
            }
            artwork.retry()
        }
    }

    private suspend fun load() {
        val list = api.files()
        files = list.files
        manages = list.manages
        if (!manages) selection = null
    }

    fun pull() = scope.launch {
        refreshing = true
        try { refresh() } finally { refreshing = false }
    }

    private fun reset() {
        manages = false
        open = null
        staged = emptyList()
        selection = null
        deleting = emptyList()
        files = emptyList()
        email = ""
        phase = Phase.SIGNED_OUT
    }

    /** Runs [work], and says what went wrong. Returns whether it worked. */
    private suspend fun attempt(work: suspend () -> Unit): Boolean {
        try {
            work()
            return true
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (problem: LibraryProblem) {
            if (problem.needsSignIn && phase == Phase.READY) {
                api.clearSession()
                reset()
                note = Note("Your session ended. Sign in again.")
            } else note = Note(problem.message)
        } catch (error: IOException) {
            note = Note(if (error is java.net.UnknownHostException || error is java.net.ConnectException) "You're offline. Check your internet connection." else error.message ?: "The connection was lost. Please try again.")
        }
        return false
    }

    // MARK: Files in and out

    /** Films stop at a sheet where a thumbnail can be chosen. Anything else uploads straight away. */
    fun stage(uris: List<Uri>) = scope.launch {
        if (phase != Phase.READY || !manages || uris.isEmpty()) return@launch
        val items = withContext(Dispatchers.IO) { uris.mapNotNull(::describe) }
        if (items.size < uris.size) note = Note("${uris.size - items.size} of them couldn't be read from this phone.")
        if (staged.isNotEmpty() || items.any { it.isVideo }) staged = staged + items else items.forEach(::upload)
    }

    fun uploadStaged() {
        val items = staged
        staged = emptyList()
        items.forEach(::upload)
    }

    private fun describe(uri: Uri): StagedUpload? = runCatching {
        val (name, listed) = resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE), null, null, null)!!.use {
            check(it.moveToFirst())
            it.getString(0) to if (it.isNull(1)) -1L else it.getLong(1)
        }
        // The file itself knows its size best. Some apps only stream, and then their word has to do.
        val size = resolver.openAssetFileDescriptor(uri, "r")!!.use { it.length }.takeIf { it >= 0 } ?: listed
        check(size >= 0)
        val video = resolver.getType(uri)?.startsWith("video/") == true || name.substringAfterLast('.').lowercase() in films
        StagedUpload(LocalFile(uri, name, size), video)
    }.getOrNull()

    private fun upload(item: StagedUpload) {
        val transfer = Transfer("Uploading ${item.file.name}", item.isVideo, item.thumbnail)
        start(transfer) {
            val id = api.upload(item.file) { transfer.fraction = it }
            // Read now, not at the start: a thumbnail may have been added while the film uploaded.
            transfer.thumbnail?.let { jpeg ->
                try { api.setThumbnail(jpeg, id) } catch (error: Exception) {
                    if (error is CancellationException) throw error
                    note = Note("${item.file.name} uploaded, but its thumbnail didn't. Add it again from the film's menu.")
                }
            }
            refresh()
        }
    }

    /** Saves the original to the phone's Downloads. */
    fun save(file: LibraryFile) {
        val transfer = Transfer("Saving ${file.name}")
        start(transfer) {
            val downloads = MediaStore.Downloads.EXTERNAL_CONTENT_URI
            val copy = withContext(Dispatchers.IO) {
                resolver.insert(downloads, ContentValues().apply {
                    put(MediaStore.Downloads.DISPLAY_NAME, file.name)
                    put(MediaStore.Downloads.MIME_TYPE, file.type)
                    put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                    put(MediaStore.Downloads.IS_PENDING, 1)
                })
            } ?: throw IOException("This phone's Downloads can't be written to.")
            try {
                withContext(Dispatchers.IO) {
                    val target = resolver.openOutputStream(copy) ?: throw IOException("This phone's Downloads can't be written to.")
                    target.use { api.save(file, it) { done -> transfer.fraction = done } }
                    resolver.update(copy, ContentValues().apply { put(MediaStore.Downloads.IS_PENDING, 0) }, null, null)
                }
            } catch (error: Throwable) {
                resolver.delete(copy, null, null)
                throw error
            }
            note = Note("Saved to Downloads", copy, file.type)
        }
    }

    fun cancel(transfer: Transfer) { transfer.job?.cancel() }

    private fun start(transfer: Transfer, work: suspend () -> Unit) {
        transfers += transfer
        transfer.job = scope.launch {
            try { queue.withLock { attempt(work) } } finally { transfers -= transfer }
        }
    }

    // MARK: Selecting and deleting

    fun toggle(file: LibraryFile) {
        val chosen = selection.orEmpty()
        selection = if (file.id in chosen) chosen - file.id else chosen + file.id
    }

    fun confirmDeletingSelected() { deleting = files.filter { it.id in selection.orEmpty() } }

    fun delete(targets: List<LibraryFile>) = scope.launch {
        for (file in targets) {
            if (!attempt { api.delete(file.id) }) break
            artwork.forget(file)
            forgetPosition(file)
        }
        selection = null
        refresh()
    }

    // MARK: Thumbnails

    /** Passing null goes back to a frame from the film. */
    fun setThumbnail(jpeg: ByteArray?, file: LibraryFile) = scope.launch {
        attempt { if (jpeg != null) api.setThumbnail(jpeg, file.id) else api.removeThumbnail(file.id) }
        refresh()
    }

    fun attach(jpeg: ByteArray, transfer: Transfer) {
        if (transfer in transfers) transfer.thumbnail = jpeg
        else note = Note("That upload has finished. Add the thumbnail from the film's menu.")
    }

    // MARK: Watching

    /** Remembers where a film was left. The first seconds and the credits do not count. */
    fun record(file: LibraryFile, seconds: Double, duration: Double) {
        if (!seconds.isFinite() || !duration.isFinite() || duration <= 0) return
        val fraction = seconds / duration
        if (fraction <= 0.01) return
        savePositions(
            if (fraction > 0.95) positions - file.id
            else positions + (file.id to WatchPosition(seconds, duration, System.currentTimeMillis())),
        )
    }

    fun forgetPosition(file: LibraryFile) = savePositions(positions - file.id)

    private fun savePositions(new: Map<String, WatchPosition>) {
        positions = new
        settings.edit { putString(POSITIONS, libraryJson.encodeToString(new)) }
    }

    private fun savedPositions(): Map<String, WatchPosition> =
        settings.getString(POSITIONS, null)?.let { runCatching { libraryJson.decodeFromString<Map<String, WatchPosition>>(it) }.getOrNull() }.orEmpty()

    private companion object {
        const val POSITIONS = "positions"
        val films = setOf("mp4", "m4v", "mov", "mkv", "webm", "avi", "mpeg", "mpg", "ts", "m2ts", "3gp", "flv", "wmv", "ogv")
    }
}
