package local.personallibrary.android.ui

import androidx.annotation.DrawableRes
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialExpressiveTheme
import androidx.compose.material3.MotionScheme
import androidx.compose.material3.Typography
import androidx.compose.material3.dynamicDarkColorScheme
import androidx.compose.material3.dynamicLightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontVariation
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import local.personallibrary.android.R

/** Google Sans Flex, as on a Pixel. [opticalSize] picks the drawing meant for large or for small text. */
private fun sans(opticalSize: Float) = FontFamily(
    listOf(FontWeight.Normal, FontWeight.Medium, FontWeight.SemiBold, FontWeight.Bold).map {
        Font(
            R.font.google_sans_flex, it,
            variationSettings = FontVariation.Settings(FontVariation.weight(it.weight), FontVariation.Setting("opsz", opticalSize)),
        )
    },
)

private val Large = sans(36f)
private val Small = sans(16f)

private val LibraryTypography = Typography().run {
    fun TextStyle.large() = copy(fontFamily = Large)
    fun TextStyle.small() = copy(fontFamily = Small)
    copy(
        displayLarge = displayLarge.large(), displayMedium = displayMedium.large(), displaySmall = displaySmall.large(),
        headlineLarge = headlineLarge.large(), headlineMedium = headlineMedium.large(), headlineSmall = headlineSmall.large(),
        titleLarge = titleLarge.large(), titleMedium = titleMedium.small(), titleSmall = titleSmall.small(),
        bodyLarge = bodyLarge.small(), bodyMedium = bodyMedium.small(), bodySmall = bodySmall.small(),
        labelLarge = labelLarge.small(), labelMedium = labelMedium.small(), labelSmall = labelSmall.small(),
        displayLargeEmphasized = displayLargeEmphasized.large(), displayMediumEmphasized = displayMediumEmphasized.large(),
        displaySmallEmphasized = displaySmallEmphasized.large(), headlineLargeEmphasized = headlineLargeEmphasized.large(),
        headlineMediumEmphasized = headlineMediumEmphasized.large(), headlineSmallEmphasized = headlineSmallEmphasized.large(),
        titleLargeEmphasized = titleLargeEmphasized.large(), titleMediumEmphasized = titleMediumEmphasized.small(),
        titleSmallEmphasized = titleSmallEmphasized.small(), bodyLargeEmphasized = bodyLargeEmphasized.small(),
        bodyMediumEmphasized = bodyMediumEmphasized.small(), bodySmallEmphasized = bodySmallEmphasized.small(),
        labelLargeEmphasized = labelLargeEmphasized.small(), labelMediumEmphasized = labelMediumEmphasized.small(),
        labelSmallEmphasized = labelSmallEmphasized.small(),
    )
}

/** Material 3 Expressive in the colours of the phone's own wallpaper. */
@Composable
fun LibraryTheme(dark: Boolean = isSystemInDarkTheme(), content: @Composable () -> Unit) {
    val context = LocalContext.current
    MaterialExpressiveTheme(
        colorScheme = if (dark) dynamicDarkColorScheme(context) else dynamicLightColorScheme(context),
        motionScheme = MotionScheme.expressive(),
        typography = LibraryTypography,
        content = content,
    )
}

/** Null [label] for a symbol that only repeats the words beside it. */
@Composable
fun Symbol(@DrawableRes icon: Int, label: String?, modifier: Modifier = Modifier, tint: Color = LocalContentColor.current) =
    Icon(painterResource(icon), label, modifier, tint)

/** Rows that belong together: round at the ends, nearly square between, as in the Pixel's Settings. */
fun groupShape(at: Int, count: Int, columns: Int = 1): Shape {
    val top = if (at < columns) 24.dp else 4.dp
    val bottom = if (at + columns >= count) 24.dp else 4.dp
    return RoundedCornerShape(top, top, bottom, bottom)
}

val Gutter = 16.dp
