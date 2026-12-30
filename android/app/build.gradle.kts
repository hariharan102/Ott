import java.util.Properties

plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
    alias(libs.plugins.kotlin.serialization)
}

/**
 * From the repository's .env the app takes only the Supabase address and publishable key, which is made to be seen.
 * No storage key goes into the app. -PlibraryUrl and -PlibraryKey point a build at the test cloud instead.
 */
val environment = providers.fileContents(rootProject.layout.projectDirectory.file("../.env")).asText.map { text ->
    text.lines().filter { '=' in it && !it.startsWith("#") }
        .associate { it.substringBefore('=').trim() to it.substringAfter('=').trim().trim('"', '\'') }
}.orElse(emptyMap())

fun setting(property: String, name: String) =
    providers.gradleProperty(property).orElse(environment.map { it[name].orEmpty() }).get()

val libraryUrl = setting("libraryUrl", "SUPABASE_URL")
val libraryKey = setting("libraryKey", "SUPABASE_PUBLISHABLE_KEY")
require(libraryKey.isEmpty() || libraryKey.startsWith("sb_publishable_")) {
    "SUPABASE_PUBLISHABLE_KEY must be the publishable key (sb_publishable_…). Any other key would be exposed in the app."
}

/** Optional, never committed: storeFile, storePassword, keyAlias and keyPassword of your own release key. */
val releaseKey = Properties().apply {
    val file = rootProject.file("keystore.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}

android {
    namespace = "local.personallibrary.android"
    compileSdk { version = release(37) { minorApiLevel = 2 } }

    defaultConfig {
        applicationId = "local.personallibrary.android"
        minSdk = 31
        targetSdk = 36
        versionCode = 1
        versionName = "1.0"
        buildConfigField("String", "LIBRARY_URL", "\"$libraryUrl\"")
        buildConfigField("String", "LIBRARY_KEY", "\"$libraryKey\"")
        // mpv is large, and every current phone is 64-bit ARM.
        ndk { abiFilters += "arm64-v8a" }
    }

    signingConfigs {
        if (!releaseKey.isEmpty) {
            create("release") {
                storeFile = rootProject.file(releaseKey.getProperty("storeFile"))
                storePassword = releaseKey.getProperty("storePassword")
                keyAlias = releaseKey.getProperty("keyAlias")
                keyPassword = releaseKey.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            // Without a key of your own this uses the debug key, which is fine for your own phone only.
            signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
        }
    }

    buildFeatures {
        compose = true
        buildConfig = true
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

kotlin {
    compilerOptions {
        optIn.addAll(
            "androidx.compose.material3.ExperimentalMaterial3Api",
            "androidx.compose.material3.ExperimentalMaterial3ExpressiveApi",
            "androidx.compose.material3.adaptive.ExperimentalMaterial3AdaptiveApi",
            "androidx.compose.foundation.ExperimentalFoundationApi",
            "androidx.compose.foundation.layout.ExperimentalLayoutApi",
            "kotlinx.serialization.ExperimentalSerializationApi",
        )
    }
}

dependencies {
    implementation(platform(libs.compose.bom))
    implementation(libs.compose.ui)
    implementation(libs.compose.material3)
    implementation(libs.compose.material3.navsuite)
    implementation(libs.adaptive)
    implementation(libs.activity.compose)
    implementation(libs.lifecycle.runtime.compose)
    implementation(libs.navigation.compose)
    implementation(libs.core.ktx)
    implementation(libs.coroutines.android)
    implementation(libs.serialization.json)
    implementation(libs.okhttp)
    implementation(libs.media3.exoplayer)
    implementation(libs.media3.datasource.okhttp)
    implementation(libs.media3.session)
    implementation(libs.media3.ui)
    // Plays what the phone's own decoders cannot. GPL-3.0-or-later: see the README before passing the app on.
    implementation(libs.mpv)

    testImplementation(libs.junit)
}
