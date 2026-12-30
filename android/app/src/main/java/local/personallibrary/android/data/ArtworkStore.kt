package local.personallibrary.android.data

import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.media.MediaMetadataRetriever
import android.util.LruCache
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import java.util.concurrent.ConcurrentHashMap
import kotlin.math.roundToInt
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext

class Artwork(val image: ImageBitmap, val duration: Double?)

/** Frames from films and small copies of photos, kept on the phone so each original is read from storage only once. */
class ArtworkStore(private val api: CloudApi, cache: File, private val scope: CoroutineScope) {
    private val folder = File(cache, "Artwork")
    private val memory = object : LruCache<String, Artwork>((Runtime.getRuntime().maxMemory() / 4).toInt()) {
        override fun sizeOf(key: String, value: Artwork) = value.image.width * value.image.height * 4
    }
    private val pending = ConcurrentHashMap<String, Deferred<Artwork?>>()
    private val failed = ConcurrentHashMap.newKeySet<String>()

    /** Three originals at a time. */
    private val originals = Semaphore(3)

    /** What is already at hand, so a card that scrolls back into view does not blink. */
    fun ready(file: LibraryFile): Artwork? = memory.get(key(file))

    suspend fun artwork(file: LibraryFile): Artwork? {
        val key = key(file)
        memory.get(key)?.let { return it }
        if (!file.hasPicture || key in failed) return null
        // Shared and not tied to the asker: another card may be waiting for the same picture.
        return pending.computeIfAbsent(key) {
            scope.async(Dispatchers.IO) {
                try {
                    load(file, key).also { if (it != null) memory.put(key, it) else failed += key }
                } finally {
                    pending -= key
                }
            }
        }.await()
    }

    /** A picture that could not be read is tried again after a refresh. */
    fun retry() = failed.clear()

    suspend fun forget(file: LibraryFile) = withContext(Dispatchers.IO) {
        memory.remove(key(file))
        folder.listFiles { found -> found.name.startsWith(file.id) }?.forEach(File::delete)
        Unit
    }

    suspend fun clear() = withContext(Dispatchers.IO) {
        pending.values.forEach { it.cancel() }
        memory.evictAll()
        folder.deleteRecursively()
        Unit
    }

    /** A newly chosen thumbnail gets a new key, so the old picture is never shown for it. */
    private fun key(file: LibraryFile) = file.id + file.thumbnail?.let { "-${it.toEpochMilliseconds()}" }.orEmpty()

    private suspend fun load(file: LibraryFile, key: String): Artwork? {
        val cached = File(folder, "$key.jpg")
        val length = File(folder, "${file.id}.seconds")
        fun seconds() = if (length.exists()) length.readText().toDoubleOrNull() else null
        if (cached.exists()) decode(cached.readBytes(), SHOWN)?.let { return Artwork(it.asImageBitmap(), seconds()) }

        return originals.withPermit {
            val (picture, duration) = try {
                when {
                    file.thumbnail != null -> decode(api.thumbnail(file.id), KEPT, keep = true) to seconds()
                    file.isImage -> decode(api.data(file), 900, keep = true) to null
                    else -> frame(api.source(file))
                }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                return null
            }
            if (picture == null) return null
            folder.mkdirs()
            val jpeg = jpeg(picture)
            cached.writeBytes(jpeg)
            duration?.let { length.writeText(it.toString()) }
            decode(jpeg, SHOWN)?.let { Artwork(it.asImageBitmap(), duration) }
        }
    }

    /** A frame a tenth of the way in: past the logos, before anything is given away. */
    private fun frame(url: String): Pair<Bitmap?, Double?> {
        val film = MediaMetadataRetriever()
        try {
            film.setDataSource(url, emptyMap())
            val duration = film.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toDoubleOrNull()?.div(1000)
            val at = ((duration ?: 0.0) * 0.1).coerceAtMost(300.0)
            return film.getScaledFrameAtTime((at * 1_000_000).toLong(), MediaMetadataRetriever.OPTION_CLOSEST_SYNC, KEPT, KEPT) to duration
        } finally {
            film.release()
        }
    }

    companion object {
        private const val KEPT = 1920
        private const val SHOWN = 1280

        /** Any picture this phone can read, as a JPEG small enough to keep beside the film. */
        fun thumbnail(data: ByteArray): ByteArray? = decode(data, KEPT, keep = true)?.let(::jpeg)

        private fun jpeg(picture: Bitmap) =
            ByteArrayOutputStream().also { picture.compress(Bitmap.CompressFormat.JPEG, 85, it) }.toByteArray()

        /** [keep] leaves the pixels where they can be written to a file again. */
        fun decode(data: ByteArray, limit: Int, keep: Boolean = false): Bitmap? = runCatching {
            ImageDecoder.decodeBitmap(ImageDecoder.createSource(ByteBuffer.wrap(data))) { decoder, info, _ ->
                val scale = limit.toFloat() / maxOf(info.size.width, info.size.height)
                if (scale < 1) decoder.setTargetSize(
                    (info.size.width * scale).roundToInt().coerceAtLeast(1), (info.size.height * scale).roundToInt().coerceAtLeast(1),
                )
                if (keep) decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            }
        }.getOrNull()
    }
}
