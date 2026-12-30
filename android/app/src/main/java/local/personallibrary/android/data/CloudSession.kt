package local.personallibrary.android.data

import android.content.SharedPreferences
import androidx.core.content.edit
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import okhttp3.HttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response

/** What the library or its storage answered instead of what was asked for. */
class LibraryProblem(val status: Int, override val message: String) : Exception(message) {
    val needsSignIn get() = status == 401
}

/** The answer, or one plain sentence when it is something else, such as a hotel's sign-in page. */
inline fun <reified T> Response.parse(): T = try {
    libraryJson.decodeFromString<T>(body.string())
} catch (_: SerializationException) {
    throw LibraryProblem(0, "The library returned an invalid response.")
}

val libraryJson = Json { ignoreUnknownKeys = true; explicitNulls = false }

/** The sign-in, kept encrypted so it lasts between launches, and renewed when it runs out. */
class CloudSession(
    private val project: HttpUrl?,
    private val key: String,
    private val network: OkHttpClient,
    private val settings: SharedPreferences,
) {
    @Serializable
    private data class Tokens(val access: String, val refresh: String, val expires: Long, val email: String)

    @Serializable
    private data class Answer(
        @SerialName("access_token") val access: String,
        @SerialName("refresh_token") val refresh: String,
        @SerialName("expires_in") val lasts: Double,
        val user: User,
    ) {
        @Serializable
        data class User(val email: String? = null)
    }

    private val box = SecretBox("library-session")
    private val renewing = Mutex()

    suspend fun signIn(email: String, password: String): String = try {
        tokens("password", mapOf("email" to email, "password" to password)).email
    } catch (problem: LibraryProblem) {
        throw when (problem.status) {
            400, 401, 403, 422 -> LibraryProblem(400, "Email or password is incorrect, or your email has not been confirmed.")
            429 -> LibraryProblem(429, "Too many sign-in attempts. Try again shortly.")
            else -> problem
        }
    }

    suspend fun email() = current().email

    suspend fun signOut() {
        try {
            network.newCall(request("auth/v1/logout", mapOf("scope" to "local")).post(ByteArray(0).toRequestBody()).build()).answer { }
        } finally {
            forget()
        }
    }

    suspend fun request(path: String, query: Map<String, String> = emptyMap()): Request.Builder =
        Request.Builder().url(address(path, query)).header("apikey", key).header("Authorization", "Bearer " + current().access)

    fun forget() = settings.edit { remove(SESSION) }

    private fun address(path: String, query: Map<String, String>): HttpUrl {
        val project = project ?: throw LibraryProblem(
            0, "This copy of the app was built without a library. Put SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY in .env and build it again.",
        )
        return project.newBuilder().addPathSegments(path).apply { query.forEach { (name, value) -> addQueryParameter(name, value) } }.build()
    }

    /** One renewal at a time: each uses up the last one's token. */
    private suspend fun current(): Tokens = renewing.withLock {
        val kept = kept() ?: throw signedOut()
        if (kept.expires > System.currentTimeMillis() + 60_000) return kept
        try {
            // Leaving halfway would lose the new token after the old one was spent.
            withContext(NonCancellable) { tokens("refresh_token", mapOf("refresh_token" to kept.refresh)) }
        } catch (problem: LibraryProblem) {
            if (problem.status !in listOf(400, 401, 403)) throw problem
            forget()
            throw signedOut()
        }
    }

    private suspend fun tokens(grant: String, body: Map<String, String>): Tokens {
        val request = Request.Builder().url(address("auth/v1/token", mapOf("grant_type" to grant))).header("apikey", key)
            .post(libraryJson.encodeToString(body).toRequestBody(JSON)).build()
        val answer = network.newCall(request).answer { response ->
            check(response)
            response.parse<Answer>()
        }
        val expires = System.currentTimeMillis() + (answer.lasts * 1000).toLong()
        return Tokens(answer.access, answer.refresh, expires, answer.user.email.orEmpty()).also { new ->
            settings.edit { putString(SESSION, box.seal(libraryJson.encodeToString(new))) }
        }
    }

    private fun kept() = settings.getString(SESSION, null)?.let(box::open)?.let {
        runCatching { libraryJson.decodeFromString<Tokens>(it) }.getOrNull()
    }

    private fun signedOut() = LibraryProblem(401, "Sign in to open your library.")

    @Serializable
    private data class Trouble(val error: String? = null, val msg: String? = null)

    companion object {
        private const val SESSION = "session"
        val JSON = "application/json".toMediaType()

        fun check(response: Response) {
            if (response.isSuccessful) return
            val trouble = runCatching { libraryJson.decodeFromString<Trouble>(response.body.string()) }.getOrNull()
            throw LibraryProblem(response.code, trouble?.error ?: trouble?.msg ?: "The library request failed (${response.code}).")
        }
    }
}
