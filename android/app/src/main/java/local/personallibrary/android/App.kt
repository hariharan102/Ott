package local.personallibrary.android

import android.app.Application
import android.content.Context
import kotlinx.coroutines.MainScope
import local.personallibrary.android.data.CloudApi
import local.personallibrary.android.data.Library

/** Holds the library, so uploads and playback outlive any one screen. */
class App : Application() {
    val library by lazy {
        val scope = MainScope()
        val settings = getSharedPreferences("session", Context.MODE_PRIVATE)
        Library(this, CloudApi(BuildConfig.LIBRARY_URL, BuildConfig.LIBRARY_KEY, settings, contentResolver, scope), scope)
    }
}
