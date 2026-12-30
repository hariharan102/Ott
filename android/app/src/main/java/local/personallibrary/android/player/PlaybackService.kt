package local.personallibrary.android.player

import android.content.Context
import android.content.Intent
import androidx.annotation.OptIn
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.DefaultMediaNotificationProvider
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import local.personallibrary.android.R

/** Keeps a song playing with the app out of sight, with the phone's own media controls. */
@OptIn(UnstableApi::class)
class PlaybackService : MediaSessionService() {
    override fun onCreate() {
        super.onCreate()
        setMediaNotificationProvider(DefaultMediaNotificationProvider(this).apply { setSmallIcon(R.drawable.ic_video_library_filled) })
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo) = session

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        session?.let { if (!isSessionAdded(it)) addSession(it) }
        return super.onStartCommand(intent, flags, startId)
    }

    companion object {
        private var session: MediaSession? = null

        /** Called while the app is on screen, which is when Android allows a service to start. */
        fun show(context: Context, new: MediaSession) {
            session = new
            context.startService(Intent(context, PlaybackService::class.java))
        }

        fun hide(context: Context) {
            session = null
            context.stopService(Intent(context, PlaybackService::class.java))
        }
    }
}
