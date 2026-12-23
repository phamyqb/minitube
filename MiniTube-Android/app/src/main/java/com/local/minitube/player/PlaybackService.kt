// SPDX-License-Identifier: GPL-3.0-only
package com.local.minitube.player

import android.app.PendingIntent
import android.content.Intent
import androidx.annotation.OptIn
import androidx.media3.common.ForwardingPlayer
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import com.local.minitube.ui.MainActivity

/**
 * Keeps playback alive in the background (screen off, other apps) and gives the lock screen /
 * notification controls. The player itself belongs to [PlayerModel]; "next" plays the first related video.
 */
@OptIn(UnstableApi::class)
class PlaybackService : MediaSessionService() {
    private var session: MediaSession? = null

    override fun onCreate() {
        super.onCreate()
        val forwarding = object : ForwardingPlayer(PlayerModel.player) {
            override fun getAvailableCommands(): Player.Commands =
                super.getAvailableCommands().buildUpon().add(COMMAND_SEEK_TO_NEXT).add(COMMAND_SEEK_TO_NEXT_MEDIA_ITEM).build()
            override fun isCommandAvailable(command: Int): Boolean =
                command == COMMAND_SEEK_TO_NEXT || command == COMMAND_SEEK_TO_NEXT_MEDIA_ITEM || super.isCommandAvailable(command)
            override fun seekToNext() = PlayerModel.playNext()
            override fun seekToNextMediaItem() = PlayerModel.playNext()
            override fun play() = PlayerModel.resume()
        }
        val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        session = MediaSession.Builder(this, forwarding).setSessionActivity(open).build()
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo): MediaSession? = session

    /** Swiping the app away stops playback, like closing the player. */
    override fun onTaskRemoved(rootIntent: Intent?) {
        PlayerModel.stop()
        stopSelf()
    }

    override fun onDestroy() {
        session?.release()      // the ExoPlayer is shared with the UI and lives as long as the process
        session = null
        super.onDestroy()
    }
}
