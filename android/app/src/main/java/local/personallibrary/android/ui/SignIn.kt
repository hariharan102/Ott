package local.personallibrary.android.ui

import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.LoadingIndicator
import androidx.compose.material3.MaterialShapes
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.toShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.semantics.contentType
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch
import local.personallibrary.android.R

/** One column on a folded phone. Open, the figure and the form take a side of the fold each. */
@Composable
fun SignInScreen() {
    BoxWithConstraints(Modifier.fillMaxSize().safeDrawingPadding()) {
        if (maxWidth >= 600.dp) {
            Row(Modifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.weight(1f), Alignment.Center) { Figure() }
                Box(Modifier.weight(1f).verticalScroll(rememberScrollState()), Alignment.Center) { Form() }
            }
        } else {
            Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
                Box(Modifier.padding(top = 24.dp)) { Figure() }
                Form()
            }
        }
    }
}

@Composable
private fun Form() {
    val library = LocalLibrary.current
    val scope = rememberCoroutineScope()
    var email by rememberSaveable { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    val ready = !busy && email.isNotBlank() && password.isNotEmpty()
    fun submit() {
        if (!ready) return
        busy = true
        scope.launch {
            library.signIn(email.trim(), password)
            password = ""
            busy = false
        }
    }
    Column(Modifier.widthIn(max = 460.dp).padding(24.dp), Arrangement.spacedBy(16.dp)) {
        Text("Your films and photos, on your own shelf", Modifier.semantics { heading() }, style = MaterialTheme.typography.headlineLargeEmphasized)
        OutlinedTextField(
            email, { email = it }, Modifier.fillMaxWidth().padding(top = 8.dp).semantics { contentType = ContentType.EmailAddress + ContentType.Username },
            label = { Text("Email") }, singleLine = true, shape = MaterialTheme.shapes.large,
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email, imeAction = ImeAction.Next, autoCorrectEnabled = false),
        )
        OutlinedTextField(
            password, { password = it }, Modifier.fillMaxWidth().semantics { contentType = ContentType.Password },
            label = { Text("Password") }, singleLine = true, shape = MaterialTheme.shapes.large, visualTransformation = PasswordVisualTransformation(),
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password, imeAction = ImeAction.Go), keyboardActions = KeyboardActions(onGo = { submit() }),
        )
        Button(::submit, modifier = Modifier.fillMaxWidth().heightIn(min = 56.dp).padding(top = 8.dp), enabled = ready, shapes = ButtonDefaults.shapes()) {
            if (busy) LoadingIndicator(Modifier.size(28.dp)) else Text("Sign in", style = MaterialTheme.typography.titleMedium)
        }
    }
}

/** Films, photos and songs, in the shapes and colours of the phone. */
@Composable
private fun Figure() {
    val turn by rememberInfiniteTransition(label = "figure").animateFloat(0f, 360f, infiniteRepeatable(tween(60_000, easing = LinearEasing)), label = "turn")
    val colors = MaterialTheme.colorScheme
    Box(Modifier.size(280.dp, 230.dp)) {
        Emblem(R.drawable.ic_movie_filled, 160.dp, MaterialShapes.Cookie9Sided.toShape(), colors.primaryContainer, colors.onPrimaryContainer, turn, Modifier.offset(20.dp, 10.dp))
        Emblem(R.drawable.ic_photo_library_filled, 112.dp, MaterialShapes.Clover4Leaf.toShape(), colors.tertiaryContainer, colors.onTertiaryContainer, -turn, Modifier.offset(156.dp, 96.dp))
        Emblem(R.drawable.ic_graphic_eq, 72.dp, MaterialShapes.Sunny.toShape(), colors.secondaryContainer, colors.onSecondaryContainer, turn, Modifier.offset(180.dp, 8.dp))
    }
}

/** A symbol on a slowly turning shape. */
@Composable
fun Emblem(icon: Int, size: Dp, shape: Shape, color: Color, ink: Color, turn: Float, modifier: Modifier = Modifier) {
    Box(modifier.size(size), Alignment.Center) {
        Box(Modifier.fillMaxSize().rotate(turn).background(color, shape))
        Symbol(icon, null, Modifier.size(size * 0.4f), ink)
    }
}

@Composable
fun OfflineScreen() {
    val library = LocalLibrary.current
    val scope = rememberCoroutineScope()
    Empty(R.drawable.ic_cloud_off, "You're offline", "Check your internet connection, then try again.") {
        Button({ scope.launch { library.connect() } }, shapes = ButtonDefaults.shapes()) { Text("Try again") }
    }
}

/** What a page says when there is nothing on it. */
@Composable
fun Empty(icon: Int, title: String, detail: String, modifier: Modifier = Modifier, action: @Composable () -> Unit = {}) {
    Column(modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(32.dp), Arrangement.Center, Alignment.CenterHorizontally) {
        val colors = MaterialTheme.colorScheme
        Emblem(icon, 120.dp, MaterialShapes.Cookie7Sided.toShape(), colors.secondaryContainer, colors.onSecondaryContainer, 0f)
        Text(title, Modifier.padding(top = 24.dp), style = MaterialTheme.typography.headlineSmallEmphasized, textAlign = TextAlign.Center)
        Text(detail, Modifier.padding(top = 8.dp, bottom = 24.dp), colors.onSurfaceVariant, style = MaterialTheme.typography.bodyLarge, textAlign = TextAlign.Center)
        action()
    }
}
