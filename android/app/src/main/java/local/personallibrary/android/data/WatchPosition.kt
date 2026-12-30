package local.personallibrary.android.data

import kotlinx.serialization.Serializable

@Serializable
data class WatchPosition(val seconds: Double, val duration: Double, val watched: Long) {
    val fraction get() = if (duration > 0) (seconds / duration).coerceIn(0.0, 1.0).toFloat() else 0f
    val timeLeft get() = lengthText(duration - seconds) + " left"
}

/** "1h 52m", "52m" or "30s". */
fun lengthText(seconds: Double): String {
    if (seconds < 60) return "${seconds.toInt().coerceAtLeast(0)}s"
    val minutes = Math.round(seconds / 60)
    return listOfNotNull(
        (minutes / 60).takeIf { it > 0 }?.let { "${it}h" },
        (minutes % 60).takeIf { it > 0 }?.let { "${it}m" },
    ).joinToString(" ")
}

/** "04:09" or "1:04:09". */
fun clockText(seconds: Double): String {
    val all = if (seconds.isFinite()) seconds.toInt().coerceAtLeast(0) else 0
    val hours = all / 3600
    val rest = "%02d:%02d".format(all / 60 % 60, all % 60)
    return if (hours > 0) "$hours:$rest" else rest
}
