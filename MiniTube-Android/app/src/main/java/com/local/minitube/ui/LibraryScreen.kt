// SPDX-License-Identifier: GPL-3.0-only
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.
package com.local.minitube.ui

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.PlaylistPlay
import androidx.compose.material.icons.filled.AddCircle
import androidx.compose.material.icons.filled.ArrowDownward
import androidx.compose.material.icons.filled.ArrowUpward
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.DeleteSweep
import androidx.compose.material.icons.filled.Download
import androidx.compose.material.icons.filled.FileOpen
import androidx.compose.material.icons.filled.History
import androidx.compose.material.icons.filled.People
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Schedule
import androidx.compose.material.icons.filled.ThumbUp
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Badge
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import com.local.minitube.core.Account
import com.local.minitube.core.AppStore
import com.local.minitube.core.DownloadEntry
import com.local.minitube.core.Downloads
import com.local.minitube.core.Kids
import com.local.minitube.core.L
import com.local.minitube.core.Playlist
import com.local.minitube.player.PlayerModel

@Composable
private fun SectionTitle(t: String) {
    Text(t, style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(start = 16.dp, top = 18.dp, bottom = 4.dp))
}

@Composable
private fun NavRow(icon: ImageVector, title: String, count: Int? = null, onLong: (() -> Unit)? = null, onClick: () -> Unit) {
    @OptIn(ExperimentalFoundationApi::class)
    ListItem(
        headlineContent = { Text(title) },
        leadingContent = { Icon(icon, null) },
        trailingContent = { if (count != null && count > 0) Badge(containerColor = MaterialTheme.colorScheme.surfaceVariant) { Text("$count") } },
        modifier = Modifier.combinedClickable(onClick = onClick, onLongClick = onLong),
    )
}

@Composable
fun LibraryScreen() {
    var delete by remember { mutableStateOf<Playlist?>(null) }
    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        TitleBar(L("Thư viện"))
        LazyColumn(contentPadding = PaddingValues(bottom = 16.dp + miniInset())) {
            if (Account.signedIn && !Kids.cfg.enabled) {
                item { SectionTitle("YouTube · ${Account.name.ifEmpty { L("Tài khoản") }}") }
                item { NavRow(Icons.Default.History, L("Lịch sử YouTube")) { Router.push(Route.Feed(L("Lịch sử YouTube"), "FEhistory")) } }
                item { NavRow(Icons.Default.ThumbUp, L("Video đã thích")) { Router.push(Route.Feed(L("Video đã thích"), "VLLL")) } }
                item { NavRow(Icons.Default.Schedule, L("Xem sau trên YouTube")) { Router.push(Route.Feed(L("Xem sau trên YouTube"), "VLWL")) } }
                item { HorizontalDivider(Modifier.padding(top = 8.dp)) }
            }
            item { NavRow(Icons.Default.History, L("Lịch sử xem"), AppStore.history.size) { Router.push(Route.History()) } }
            item { NavRow(Icons.Default.Schedule, L("Xem sau"), AppStore.playlists.firstOrNull { it.id == "watchlater" }?.videos?.size) { Router.push(Route.PlaylistR("watchlater")) } }
            item { NavRow(Icons.Default.Download, L("Đã tải về"), AppStore.downloads.size) { Router.push(Route.Downloads()) } }
            item { NavRow(Icons.Default.People, L("Kênh đã đăng ký"), AppStore.subs.size) { Router.push(Route.Subscriptions()) } }
            item { SectionTitle(L("Danh sách phát")) }
            items(AppStore.playlists.filter { it.id != "watchlater" }, key = { it.id }) { p ->
                NavRow(Icons.AutoMirrored.Filled.PlaylistPlay, p.name, p.videos.size, onLong = { delete = p }) { Router.push(Route.PlaylistR(p.id)) }
            }
            item { NewPlaylistRow() }
        }
    }
    delete?.let { p ->
        AlertDialog(onDismissRequest = { delete = null }, title = { Text(L("Xóa danh sách phát")) }, text = { Text(p.name) },
            confirmButton = { TextButton(onClick = { AppStore.replacePlaylists(AppStore.playlists.filter { it.id != p.id }); delete = null }) { Text(L("Xóa"), color = YtRed) } },
            dismissButton = { TextButton(onClick = { delete = null }) { Text(L("Hủy")) } })
    }
}

@Composable
private fun NewPlaylistRow() {
    var name by remember { mutableStateOf("") }
    Row(Modifier.padding(horizontal = 16.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        OutlinedTextField(name, { name = it }, Modifier.weight(1f), placeholder = { Text(L("Danh sách phát mới")) }, singleLine = true)
        IconButton(enabled = name.isNotBlank(), onClick = { AppStore.createPlaylist(name.trim()); name = "" }) { Icon(Icons.Default.AddCircle, L("Tạo")) }
    }
}

@Composable
private fun LibraryList(title: String, actions: @Composable () -> Unit = {}, videoActions: List<VideoAction>, content: @Composable () -> Unit) {
    Column(Modifier.fillMaxSize()) {
        BackBar(title, actions)
        CompositionLocalProvider(LocalVideoActions provides videoActions) { content() }
    }
}

@Composable
fun HistoryScreen() {
    val items = Feed.clean(AppStore.history.map { it.video })
    LibraryList(L("Lịch sử xem"), actions = {
        if (AppStore.history.isNotEmpty()) IconButton(onClick = { AppStore.replaceHistory(emptyList()) }) { Icon(Icons.Default.DeleteSweep, L("Xóa hết")) }
    }, videoActions = listOf(removeAction(L("Xóa khỏi lịch sử")) { v -> AppStore.replaceHistory(AppStore.history.filter { it.id != v.id }) })) {
        if (items.isEmpty()) EmptyState(Icons.Default.History, L("Chưa có lịch sử")) else VideoGrid(items, card = isWide())
    }
}

@Composable
fun PlaylistScreen(id: String) {
    val pl = AppStore.playlists.firstOrNull { it.id == id }
    val items = Feed.clean(pl?.videos ?: emptyList())
    val actions = listOf(
        removeAction(L("Xóa khỏi danh sách")) { v -> AppStore.remove(v.id, id) },
        VideoAction(L("Lên"), Icons.Default.ArrowUpward) { v -> pl?.videos?.indexOfFirst { it.id == v.id }?.let { AppStore.movePlaylistVideo(id, it, it - 1) } },
        VideoAction(L("Xuống"), Icons.Default.ArrowDownward) { v -> pl?.videos?.indexOfFirst { it.id == v.id }?.let { AppStore.movePlaylistVideo(id, it, it + 1) } },
    )
    LibraryList(if (id == "watchlater") L("Xem sau") else pl?.name ?: "", actions = {
        if (items.isNotEmpty()) IconButton(onClick = { PlayerModel.open(items[0]) }) { Icon(Icons.Default.PlayArrow, L("Phát tất cả")) }
    }, videoActions = actions) {
        if (items.isEmpty()) EmptyState(Icons.AutoMirrored.Filled.PlaylistPlay, L("Danh sách trống. Nhấn giữ một video để thêm vào đây."))
        else VideoGrid(items, card = isWide())
    }
}

@Composable
fun DownloadsScreen() {
    val list = AppStore.downloads
    LibraryList(L("Đã tải về"), videoActions = listOf(removeAction(L("Xóa bản tải về")) { v -> Downloads.cancel(v.id) })) {
        if (list.isEmpty()) EmptyState(Icons.Default.Download, L("Chưa có video tải về. Nhấn giữ một video rồi chọn Tải về."))
        else VideoGrid(list.map { it.video }, card = isWide(), extra = { v -> list.firstOrNull { it.id == v.id }?.let { DownloadStatus(it) } })
    }
}

/** progress / error + retry / done, shown under a downloaded video */
@Composable
fun DownloadStatus(entry: DownloadEntry) {
    Column(Modifier.padding(top = 4.dp)) {
        val p = Downloads.progress[entry.id]
        when {
            entry.done -> Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Default.CheckCircle, null, tint = Color(0xFF2E7D32), modifier = Modifier.padding(end = 4.dp))
                Text(L("Đã tải về"), style = MaterialTheme.typography.labelSmall, color = Color(0xFF2E7D32))
            }
            p != null -> {
                LinearProgressIndicator(progress = { p }, modifier = Modifier.fillMaxWidth())
                Text("${(p * 100).toInt()}%", style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            else -> Row(verticalAlignment = Alignment.CenterVertically) {
                Text(Downloads.errors[entry.id] ?: L("Bản tải về chưa hoàn tất"), style = MaterialTheme.typography.labelSmall, color = YtRed, modifier = Modifier.weight(1f))
                TextButton(onClick = { startDownload(entry.video) }) { Text(L("Thử lại")) }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SubscriptionsScreen() {
    var msg by remember { mutableStateOf<String?>(null) }
    var menuFor by remember { mutableStateOf<String?>(null) }
    val ctx = LocalContext.current
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri == null) return@rememberLauncherForActivityResult
        val s = runCatching { ctx.contentResolver.openInputStream(uri)?.bufferedReader()?.use { it.readText() } }.getOrNull() ?: return@rememberLauncherForActivityResult
        msg = "${L("Đã nhập")} ${AppStore.importSubscriptions(s)} ${L("kênh")}"
    }
    Column(Modifier.fillMaxSize()) {
        BackBar(L("Kênh đã đăng ký")) {
            IconButton(onClick = { picker.launch(arrayOf("text/*", "text/csv", "text/comma-separated-values", "application/octet-stream")) }) {
                Icon(Icons.Default.FileOpen, L("Nhập subscriptions.csv"))
            }
        }
        LazyColumn(contentPadding = PaddingValues(bottom = 16.dp + miniInset())) {
            if (AppStore.subs.isEmpty()) item { EmptyState(Icons.Default.People, L("Chưa đăng ký kênh nào")) }
            items(AppStore.subs, key = { it.id }) { c ->
                @OptIn(ExperimentalFoundationApi::class)
                Row(Modifier.fillMaxWidth().combinedClickable(onClick = { Router.push(Route.Channel(c)) }, onLongClick = { menuFor = c.id })
                    .padding(horizontal = 16.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                    Avatar(c.avatar, c.name, 40.dp); Spacer(Modifier.width(12.dp)); Text(c.name, Modifier.weight(1f))
                    DropdownMenu(expanded = menuFor == c.id, onDismissRequest = { menuFor = null }) {
                        DropdownMenuItem(text = { Text(L("Hủy đăng ký")) }, leadingIcon = { Icon(Icons.Default.Delete, null) },
                            onClick = { menuFor = null; AppStore.replaceSubs(AppStore.subs.filter { it.id != c.id }) })
                    }
                }
            }
        }
    }
    msg?.let { m -> AlertDialog(onDismissRequest = { msg = null }, text = { Text(m) }, confirmButton = { TextButton(onClick = { msg = null }) { Text("OK") } }) }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun FeedScreen(title: String, browseId: String) {
    val loader = remember(browseId) { ListLoader { c -> Account.feed(browseId, c).let { it.videos to it.next } } }
    LaunchedEffect(browseId) { if (loader.items.isEmpty()) loader.reload() }
    val launch = rememberLaunch()
    Column(Modifier.fillMaxSize()) {
        BackBar(title)
        PullToRefreshBox(isRefreshing = loader.loading && loader.items.isNotEmpty(), onRefresh = { launch { loader.reload() } }) {
            VideoFeed(loader, card = isWide())
        }
    }
}

