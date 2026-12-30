package local.personallibrary.android.data

import android.content.ContentResolver
import android.content.SharedPreferences
import android.net.Uri
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.serialization.Serializable
import okhttp3.Call
import okhttp3.Callback
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import okio.BufferedSink

/** A file on this phone that is about to be uploaded. */
data class LocalFile(val uri: Uri, val name: String, val size: Long)

/** What is in the library, and whether this person looks after it or only watches. */
class Listing(val files: List<LibraryFile>, val manages: Boolean)

/** Sends the request and reads the answer. Leaving the coroutine ends both. */
suspend fun <T> Call.answer(read: (Response) -> T): T = suspendCancellableCoroutine { waiting ->
    waiting.invokeOnCancellation { cancel() }
    enqueue(object : Callback {
        override fun onFailure(call: Call, e: IOException) = waiting.resumeWithException(e)
        override fun onResponse(call: Call, response: Response) = waiting.resumeWith(runCatching { response.use(read) })
    })
}

/**
 * The library without a server of its own: Supabase signs in, a small function there hands out private links,
 * and films go straight between Backblaze and this phone.
 */
class CloudApi(address: String, key: String, settings: SharedPreferences, private val resolver: ContentResolver, private val scope: CoroutineScope) {
    /** Redirects are refused, so a sign-in or a film never goes anywhere but where it was sent. */
    val network: OkHttpClient = OkHttpClient.Builder().followRedirects(false).readTimeout(60, TimeUnit.SECONDS).build()
    private val transfers = network.newBuilder().readTimeout(5, TimeUnit.MINUTES).writeTimeout(5, TimeUnit.MINUTES).build()
    private val session = CloudSession(project(address), key, network, settings)

    suspend fun signIn(email: String, password: String) = session.signIn(email, password)
    suspend fun currentUser() = session.email()
    suspend fun signOut() = session.signOut()
    fun clearSession() = session.forget()

    // MARK: Requests

    private suspend inline fun <reified T> ask(
        method: String, route: String, query: Map<String, String> = emptyMap(), body: RequestBody? = null,
    ): T {
        val request = session.request("functions/v1/library/$route", query).method(method, body).build()
        return network.newCall(request).answer { response ->
            CloudSession.check(response)
            response.parse<T>()
        }
    }

    suspend fun files() = ask<FileList>("GET", "files").let { Listing(it.files, it.admin) }

    /** A private link to the original. It works for 12 hours. */
    suspend fun source(file: LibraryFile) = ask<Link>("GET", "link", mapOf("id" to file.id, "name" to file.name)).url
    suspend fun data(file: LibraryFile) = fetch(source(file))
    suspend fun thumbnail(id: String) = fetch(ask<Link>("GET", "thumbnail", mapOf("id" to id)).url)

    private suspend fun fetch(url: String): ByteArray = network.newCall(Request.Builder().url(url).build()).answer {
        checkStorage(it)
        it.body.bytes()
    }

    suspend fun setThumbnail(jpeg: ByteArray, id: String) {
        ask<Done>("PUT", "thumbnail", mapOf("id" to id), jpeg.toRequestBody("image/jpeg".toMediaType()))
    }
    suspend fun removeThumbnail(id: String) { ask<Done>("DELETE", "thumbnail", mapOf("id" to id)) }
    suspend fun delete(id: String) { ask<Done>("DELETE", "file", mapOf("id" to id)) }

    suspend fun save(file: LibraryFile, target: OutputStream, progress: (Float) -> Unit) {
        val request = Request.Builder().url(source(file)).build()
        transfers.newCall(request).answer { response ->
            checkStorage(response)
            val copied = response.body.byteStream().copy(target, Long.MAX_VALUE) { progress(it.toFloat() / file.size.coerceAtLeast(1)) }
            if (copied != file.size) throw IOException("The download ended early.")
        }
    }

    // MARK: Uploading

    /** Returns the new file's ID. */
    suspend fun upload(file: LocalFile, progress: (Float) -> Unit): String {
        val plan = ask<Plan>("POST", "upload", body = json(NewFile(file.name, file.size)))
        try {
            if (plan.uploadId == null) {
                send(Part(file, 0, file.size, progress), plan.urls[0])
                return plan.id
            }
            val tags = plan.urls.mapIndexed { at, url ->
                val offset = at * plan.partSize
                val length = minOf(plan.partSize, file.size - offset)
                send(Part(file, offset, length) { progress((offset + it * length) / file.size) }, url)
            }
            ask<Done>("POST", "upload/finish", body = json(Finished(plan.id, file.name, plan.uploadId, tags)))
            return plan.id
        } catch (error: Throwable) {
            // What was already sent would stay in storage, unseen and paid for.
            if (plan.uploadId != null) scope.launch {
                runCatching { ask<Done>("POST", "upload/stop", body = json(Finished(plan.id, file.name, plan.uploadId))) }
            }
            throw error
        }
    }

    /** One part, tried again if the connection drops for a moment. Returns the storage's mark for it. */
    private suspend fun send(part: Part, url: String): String {
        var attempt = 1
        while (true) {
            try {
                return transfers.newCall(Request.Builder().url(url).put(part).build()).answer { response ->
                    checkStorage(response)
                    response.header("ETag") ?: throw LibraryProblem(0, "The storage returned an invalid response.")
                }
            } catch (error: Exception) {
                currentCoroutineContext().ensureActive()
                if (attempt == 4 || error is UnreadableFile) throw error
                delay(attempt++ * 2_000L)
            }
        }
    }

    private class UnreadableFile(name: String) : IOException("$name couldn't be read from this phone.")

    private inner class Part(val file: LocalFile, val offset: Long, val length: Long, val progress: (Float) -> Unit) : RequestBody() {
        override fun contentType() = "application/octet-stream".toMediaType()
        override fun contentLength() = length
        override fun writeTo(sink: BufferedSink) {
            val input = try { resolver.openInputStream(file.uri) } catch (_: Exception) { null } ?: throw UnreadableFile(file.name)
            input.use {
                var left = offset
                while (left > 0) { val skipped = it.skip(left); if (skipped <= 0) throw UnreadableFile(file.name); left -= skipped }
                val sent = it.copy(sink.outputStream(), length) { done -> progress(if (length > 0) done.toFloat() / length else 1f) }
                if (sent != length) throw UnreadableFile(file.name)
            }
        }
    }

    private inline fun <reified T> json(value: T) = libraryJson.encodeToString(value).toRequestBody(CloudSession.JSON)

    @Serializable private data class FileList(val files: List<LibraryFile>, val admin: Boolean)
    @Serializable private data class Link(val url: String)
    @Serializable private data class Done(val ok: Boolean)
    @Serializable private data class NewFile(val name: String, val size: Long)
    @Serializable private data class Plan(val id: String, val partSize: Long, val uploadId: String? = null, val urls: List<String>)
    @Serializable private data class Finished(val id: String, val name: String, val uploadId: String, val tags: List<String>? = null)

    companion object {
        /** The sign-in is only ever sent over a secure connection. The test cloud on this phone's own address is the exception. */
        fun project(address: String): HttpUrl? =
            address.toHttpUrlOrNull()?.takeIf { it.isHttps || it.host == "127.0.0.1" }

        /** Backblaze answers in XML, which would mean nothing on screen. */
        private fun checkStorage(response: Response) {
            if (response.isSuccessful) return
            throw LibraryProblem(
                response.code,
                when (response.code) {
                    403 -> "Backblaze refused this. Your daily download cap may be used up: see Caps & Alerts on its website."
                    404 -> "File not found."
                    else -> "Backblaze didn't answer properly (${response.code}). Please try again."
                },
            )
        }

        /** Copies up to [limit] bytes and returns how many there were. */
        private fun InputStream.copy(target: OutputStream, limit: Long, report: (Long) -> Unit): Long {
            val buffer = ByteArray(64 * 1024)
            var done = 0L
            while (done < limit) {
                val read = read(buffer, 0, minOf(buffer.size.toLong(), limit - done).toInt())
                if (read < 0) break
                target.write(buffer, 0, read)
                done += read
                report(done)
            }
            return done
        }
    }
}
