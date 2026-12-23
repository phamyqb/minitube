// SPDX-License-Identifier: GPL-3.0-only
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.
package com.local.minitube.ui

import android.Manifest
import android.content.ComponentName
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.LibraryBooks
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import androidx.lifecycle.lifecycleScope
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import com.google.common.util.concurrent.ListenableFuture
import com.local.minitube.core.AppStore
import com.local.minitube.core.Kids
import com.local.minitube.core.L
import com.local.minitube.player.PlaybackService
import com.local.minitube.player.PlayerModel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Asks for the notification permission once, the first time something needs it (download progress). */
object Perms {
    var request: (() -> Unit)? = null
    fun askNotifications() { request?.invoke() }
}

class MainActivity : ComponentActivity() {
    private var controller: ListenableFuture<MediaController>? = null
    private var wasPip = false
    private var inPip by mutableStateOf(false)

    private val notifPermission = registerForActivityResult(ActivityResultContracts.RequestPermission()) {}

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        PlayerModel.attach(this)
        Perms.request = {
            if (Build.VERSION.SDK_INT >= 33 && ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                notifPermission.launch(Manifest.permission.POST_NOTIFICATIONS)
            }
        }
        // auto-enter PiP when leaving the app (Android 12+) follows the setting and the playback state
        lifecycleScope.launch {
            snapshotFlow { PlayerModel.autoPipAllowed }.collect { runCatching { setPictureInPictureParams(PlayerModel.pipParams()) } }
        }
        setContent {
            MiniTheme(AppStore.settings.theme) {
                key(AppStore.settings.lang) {
                    Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background) {
                        Root()       // stays composed in PiP so lists and scroll positions survive
                        if (inPip) PipContent()
                    }
                }
            }
        }
    }

    override fun onStart() {
        super.onStart()
        // binding the session service keeps playback (and its notification) alive in the background
        if (controller == null) controller = MediaController.Builder(this, SessionToken(this, ComponentName(this, PlaybackService::class.java))).buildAsync()
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (Build.VERSION.SDK_INT < 31 && PlayerModel.autoPipAllowed) runCatching { enterPictureInPictureMode(PlayerModel.pipParams()) }
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        inPip = isInPictureInPictureMode
        PlayerModel.pip = isInPictureInPictureMode
        if (isInPictureInPictureMode) wasPip = true
    }

    override fun onResume() { super.onResume(); wasPip = false }

    override fun onStop() {
        super.onStop()
        AppStore.flush(); PlayerModel.saveProgress()
        if (isChangingConfigurations) return
        // closing the PiP window stops playback; without PiP, audio continues only if "Nghe nền" is on
        if (wasPip && !isInPictureInPictureMode) { PlayerModel.pause(); wasPip = false }
        else if (!isInPictureInPictureMode && !AppStore.settings.backgroundAudio) PlayerModel.pause()
    }

    override fun onDestroy() {
        controller?.let { MediaController.releaseFuture(it) }
        controller = null
        PlayerModel.detach(this)
        if (Perms.request != null && isFinishing) Perms.request = null
        super.onDestroy()
    }
}

@Composable
fun Root() {
    val holder = rememberSaveableStateHolder()
    var barHeight by remember { mutableStateOf(0.dp) }
    val density = LocalDensity.current
    LaunchedEffect(Unit) { while (true) { delay(30_000); Kids.clock = System.currentTimeMillis() } }
    LaunchedEffect(Unit) { snapshotFlow { Kids.lock }.collect { if (it == null) PlayerModel.resumeAfterLockChange() } }
    BackHandler(enabled = Router.stacks[Router.tab].isNotEmpty() || Router.tab != 0) { if (!Router.pop()) Router.tab = 0 }

    Box(Modifier.fillMaxSize()) {
        Scaffold(
            bottomBar = {
                NavigationBar(Modifier.onSizeChanged { barHeight = with(density) { it.height.toDp() } }) {
                    val tabs = listOf(
                        Triple(Icons.Default.Home, L("Trang chủ"), 0), Triple(Icons.Default.Search, L("Tìm kiếm"), 1),
                        Triple(Icons.AutoMirrored.Outlined.LibraryBooks, L("Thư viện"), 2), Triple(Icons.Outlined.Settings, L("Cài đặt"), 3),
                    )
                    tabs.forEach { (icon, label, i) ->
                        NavigationBarItem(selected = Router.tab == i, onClick = { Router.select(i) }, icon = { Icon(icon, label) }, label = { Text(label) })
                    }
                }
            },
            contentWindowInsets = androidx.compose.foundation.layout.WindowInsets(0, 0, 0, 0),
        ) { pad ->
            Box(Modifier.padding(pad).fillMaxSize()) {
                val tab = Router.tab
                val top = Router.stacks[tab].lastOrNull()
                holder.SaveableStateProvider(top?.key ?: "tab$tab") {
                    when (top) {
                        null -> when (tab) { 0 -> HomeScreen(); 1 -> SearchScreen(); 2 -> LibraryScreen(); else -> SettingsScreen() }
                        is Route.Channel -> ChannelScreen(top.channel)
                        is Route.History -> HistoryScreen()
                        is Route.PlaylistR -> PlaylistScreen(top.id)
                        is Route.Downloads -> DownloadsScreen()
                        is Route.Subscriptions -> SubscriptionsScreen()
                        is Route.Feed -> FeedScreen(top.title, top.browseId)
                        is Route.KidsSettings -> KidsSettingsScreen()
                        is Route.Chips -> ChipsEditor()
                    }
                }
            }
        }
        ExpandablePlayer(barHeight)
        AnimatedVisibility(Kids.lock != null && !Kids.parentActive, enter = fadeIn(), exit = fadeOut()) { LockView() }
    }
}
