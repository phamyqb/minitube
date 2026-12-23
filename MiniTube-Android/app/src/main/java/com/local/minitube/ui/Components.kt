// SPDX-License-Identifier: GPL-3.0-only
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.
package com.local.minitube.ui

import android.content.Context
import android.content.Intent
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyGridScope
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.PlaylistAdd
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Download
import androidx.compose.material.icons.filled.PlayCircleOutline
import androidx.compose.material.icons.filled.Schedule
import androidx.compose.material.icons.filled.Share
import androidx.compose.material.icons.filled.WifiOff
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CenterAlignedTopAppBar
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil3.compose.AsyncImage
import com.local.minitube.core.AppStore
import com.local.minitube.core.Downloads
import com.local.minitube.core.Kids
import com.local.minitube.core.L
import com.local.minitube.core.VideoItem
import com.local.minitube.core.formatDuration
import com.local.minitube.player.PlayerModel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.launch
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.snapshotFlow

// MARK: - feed helpers
object Feed {
    /** Central filter for every list: kids rules + very short clips (Shorts-like). Shorts shelves/reels are already dropped in Parser. */
    fun clean(vs: List<VideoItem>): List<VideoItem> {
        var out = Kids.filter(vs)
        if (AppStore.settings.hideUnder60) out = out.filter { it.live || it.duration == 0 || it.duration > 60 }
        return out
    }
}

/** Paged list of videos with a continuation token (port of the iOS ListLoader). */
class ListLoader(private val fetch: suspend (String?) -> Pair<List<VideoItem>, String?>) {
    var items by mutableStateOf(listOf<VideoItem>()); private set
    var loading by mutableStateOf(false); private set
    var error by mutableStateOf<String?>(null); private set
    private var next: String? = null
    private var done = false
    private var gen = 0

    suspend fun reload() {
        gen += 1; next = null; done = false; error = null
        val g = gen
        loading = true
        try {
            var (v, n) = fetch(null)
            var tries = 0
            val all = Feed.clean(v).toMutableList()
            while (all.size < 8 && n != null && tries < 3) {           // keep going when the filter removed most of a page
                val (v2, n2) = fetch(n); n = n2; tries += 1
                val have = all.map { it.id }.toHashSet()
                all += Feed.clean(v2).filter { it.id !in have }
            }
            if (g != gen) return
            items = all; next = n; done = n == null
        } catch (e: CancellationException) { throw e           // keep what is on screen
        } catch (e: Exception) {
            if (g != gen) return
            items = emptyList(); error = e.message ?: e.toString()
        } finally { if (g == gen) loading = false }
    }

    suspend fun loadMore() {
        val n = next ?: return
        if (loading || done) return
        val g = gen
        loading = true
        try {
            val (vs, nn) = fetch(n)
            if (g != gen) return
            val existing = items.map { it.id }.toHashSet()
            items = items + Feed.clean(vs).filter { it.id !in existing }
            next = nn; done = nn == null
        } catch (e: CancellationException) { throw e
        } catch (_: Exception) { if (g == gen) done = true
        } finally { if (g == gen) loading = false }
    }
}

/** leaves room above the bottom bar for the mini player */
@Composable
fun miniInset(): Dp = if (PlayerModel.video != null && !PlayerModel.presented) 64.dp else 0.dp

// MARK: - small views
@Composable
fun Thumb(url: String, fallback: String? = null, modifier: Modifier = Modifier) {
    var useFallback by remember(url) { mutableStateOf(false) }
    Box(modifier.aspectRatio(16f / 9f).background(MaterialTheme.colorScheme.surfaceVariant)) {
        AsyncImage(
            model = if (useFallback && fallback != null) fallback else url, contentDescription = null,
            contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize(),
            onError = { if (fallback != null && !useFallback) useFallback = true },
        )
    }
}

@Composable
fun Avatar(url: String?, name: String, size: Dp = 36.dp) {
    Box(Modifier.size(size).clip(CircleShape).background(MaterialTheme.colorScheme.secondary.copy(alpha = 0.25f)), contentAlignment = Alignment.Center) {
        Text(name.trimStart('@').take(1).uppercase(), fontSize = (size.value * 0.45f).sp, fontWeight = FontWeight.SemiBold)
        if (!url.isNullOrEmpty()) AsyncImage(model = url, contentDescription = null, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
    }
}

@Composable
fun DurationBadge(v: VideoItem, modifier: Modifier = Modifier) {
    val (t, c) = when {
        v.live -> L("TRỰC TIẾP") to YtRed
        v.duration > 0 -> formatDuration(v.duration) to Color.Black.copy(alpha = 0.8f)
        else -> return
    }
    Text(t, color = Color.White, fontSize = 11.sp, fontWeight = FontWeight.SemiBold,
        modifier = modifier.padding(6.dp).background(c, RoundedCornerShape(4.dp)).padding(horizontal = 5.dp, vertical = 1.dp))
}

@Composable
fun ResumeBar(v: VideoItem, modifier: Modifier = Modifier) {
    val e = AppStore.history.firstOrNull { it.id == v.id } ?: return
    if (e.position <= 5 || v.duration <= 0) return
    val f = (e.position / v.duration).toFloat().coerceIn(0f, 1f)
    Box(modifier.fillMaxWidth().height(3.dp).background(Color.Black.copy(alpha = 0.5f))) {
        Box(Modifier.fillMaxWidth(f).height(3.dp).background(YtRed))
    }
}

/** An extra item for the long-press menu of videos in a screen (e.g. "remove from history"). */
class VideoAction(val title: String, val icon: ImageVector, val perform: (VideoItem) -> Unit)
val LocalVideoActions = compositionLocalOf<List<VideoAction>> { emptyList() }

fun share(ctx: Context, text: String) {
    ctx.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text), null))
}

fun startDownload(v: VideoItem) {
    Perms.askNotifications()
    Downloads.start(v)
}

/** long-press menu shared by cards and rows */
@Composable
fun VideoMenu(v: VideoItem, expanded: Boolean, onDismiss: () -> Unit) {
    val ctx = LocalContext.current
    val actions = LocalVideoActions.current
    var pick by remember { mutableStateOf(false) }
    DropdownMenu(expanded = expanded, onDismissRequest = onDismiss) {
        actions.forEach { a -> DropdownMenuItem(text = { Text(a.title) }, leadingIcon = { Icon(a.icon, null) }, onClick = { onDismiss(); a.perform(v) }) }
        DropdownMenuItem(text = { Text(L("Xem sau")) }, leadingIcon = { Icon(Icons.Default.Schedule, null) }, onClick = { onDismiss(); AppStore.add(v, "watchlater") })
        DropdownMenuItem(text = { Text(L("Thêm vào danh sách phát")) }, leadingIcon = { Icon(Icons.AutoMirrored.Filled.PlaylistAdd, null) }, onClick = { onDismiss(); pick = true })
        if (!v.live) DropdownMenuItem(
            text = { Text(if (Downloads.isDownloaded(v.id)) L("Đã tải về") else L("Tải về")) }, leadingIcon = { Icon(Icons.Default.Download, null) },
            onClick = { onDismiss(); startDownload(v) })
        DropdownMenuItem(text = { Text(L("Chia sẻ")) }, leadingIcon = { Icon(Icons.Default.Share, null) }, onClick = { onDismiss(); share(ctx, v.shareURL) })
    }
    if (pick) PlaylistPicker(v) { pick = false }
}

/** Big card used on Home / Search */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun VideoCard(video: VideoItem) {
    var menu by remember { mutableStateOf(false) }
    Box {
        Column(Modifier.fillMaxWidth().combinedClickable(onClick = { PlayerModel.open(video) }, onLongClick = { menu = true })) {
            Box(Modifier.clip(RoundedCornerShape(12.dp))) {
                Thumb(video.thumbHQ, video.thumb)
                DurationBadge(video, Modifier.align(Alignment.BottomEnd))
                ResumeBar(video, Modifier.align(Alignment.BottomCenter))
            }
            Column(Modifier.padding(horizontal = 4.dp, vertical = 8.dp)) {
                Text(video.title, style = MaterialTheme.typography.titleSmall, maxLines = 2, overflow = TextOverflow.Ellipsis)
                Text(video.subtitleLine, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
        VideoMenu(video, menu) { menu = false }
    }
}

/** Compact row used for related / lists */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun VideoRow(video: VideoItem, onTap: (() -> Unit)? = null) {
    var menu by remember { mutableStateOf(false) }
    Box {
        Row(Modifier.fillMaxWidth().combinedClickable(onClick = { onTap?.invoke() ?: PlayerModel.open(video) }, onLongClick = { menu = true }),
            horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Box(Modifier.width(160.dp).clip(RoundedCornerShape(8.dp))) {
                Thumb(video.thumbHQ, video.thumb)
                DurationBadge(video, Modifier.align(Alignment.BottomEnd))
                ResumeBar(video, Modifier.align(Alignment.BottomCenter))
            }
            Column(Modifier.weight(1f)) {
                Text(video.title, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, maxLines = 3, overflow = TextOverflow.Ellipsis)
                Text(video.subtitleLine, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 2, overflow = TextOverflow.Ellipsis)
            }
        }
        VideoMenu(video, menu) { menu = false }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun PlaylistPicker(video: VideoItem, onDismiss: () -> Unit) {
    var newName by remember { mutableStateOf("") }
    ModalBottomSheet(onDismissRequest = onDismiss) {
        Text(L("Lưu vào…"), style = MaterialTheme.typography.titleMedium, modifier = Modifier.padding(horizontal = 20.dp, vertical = 8.dp))
        LazyColumn(Modifier.fillMaxWidth()) {
            items(AppStore.playlists, key = { it.id }) { p ->
                val has = p.videos.any { it.id == video.id }
                Row(Modifier.fillMaxWidth().clickable { if (has) AppStore.remove(video.id, p.id) else AppStore.add(video, p.id) }
                    .padding(horizontal = 20.dp, vertical = 14.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text(if (p.id == "watchlater") L("Xem sau") else p.name, Modifier.weight(1f))
                    if (has) Icon(Icons.Default.Check, null, tint = MaterialTheme.colorScheme.tertiary)
                }
            }
            item {
                HorizontalDivider()
                Text(L("Danh sách mới"), style = MaterialTheme.typography.labelLarge, modifier = Modifier.padding(start = 20.dp, top = 12.dp))
                Row(Modifier.padding(horizontal = 20.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                    OutlinedTextField(newName, { newName = it }, Modifier.weight(1f), placeholder = { Text(L("Tên danh sách")) }, singleLine = true)
                    TextButton(enabled = newName.isNotBlank(), onClick = { val p = AppStore.createPlaylist(newName.trim()); AppStore.add(video, p.id); newName = "" }) { Text(L("Tạo")) }
                }
                Spacer(Modifier.height(24.dp))
            }
        }
    }
}

@Composable
fun EmptyState(icon: ImageVector, text: String, modifier: Modifier = Modifier) {
    Column(modifier.fillMaxWidth().padding(40.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Icon(icon, null, Modifier.size(44.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(text, color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.Center)
    }
}

@Composable
fun Loading(modifier: Modifier = Modifier) {
    Box(modifier.fillMaxWidth().padding(20.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator(Modifier.size(28.dp), strokeWidth = 3.dp) }
}

private fun cells(card: Boolean) = GridCells.Adaptive(if (card) 320.dp else 360.dp)

fun LazyGridScope.fullLine(content: @Composable () -> Unit) = item(span = { GridItemSpan(maxLineSpan) }) { content() }

/** Videos as one column on phones and 2–4 columns on tablets; [extra] is drawn under each video (e.g. download status). */
@Composable
fun VideoGrid(
    items: List<VideoItem>, card: Boolean = true, modifier: Modifier = Modifier,
    header: LazyGridScope.() -> Unit = {}, footer: LazyGridScope.() -> Unit = {},
    onNearEnd: (suspend () -> Unit)? = null, extra: (@Composable (VideoItem) -> Unit)? = null,
) {
    val state = rememberLazyGridState()
    if (onNearEnd != null) {
        LaunchedEffect(state, items.size) {
            snapshotFlow { state.layoutInfo.visibleItemsInfo.lastOrNull()?.index ?: 0 }
                .distinctUntilChanged().filter { it >= state.layoutInfo.totalItemsCount - 5 }
                .collect { onNearEnd() }
        }
    }
    LazyVerticalGrid(
        columns = cells(card), state = state, modifier = modifier.fillMaxSize(),
        contentPadding = PaddingValues(start = 12.dp, end = 12.dp, top = 6.dp, bottom = 16.dp + miniInset()),
        horizontalArrangement = Arrangement.spacedBy(16.dp), verticalArrangement = Arrangement.spacedBy(if (card) 10.dp else 12.dp),
    ) {
        header()
        items(items, key = { it.id }) { v ->
            Column {
                if (card) VideoCard(v) else VideoRow(v)
                extra?.invoke(v)
            }
        }
        footer()
    }
}

@Composable
fun VideoFeed(loader: ListLoader, card: Boolean = true, modifier: Modifier = Modifier, header: LazyGridScope.() -> Unit = {}) {
    VideoGrid(loader.items, card, modifier, header = header, onNearEnd = { loader.loadMore() }, footer = {
        fullLine {
            when {
                loader.loading -> Loading()
                loader.error != null -> EmptyState(Icons.Default.WifiOff, loader.error ?: "")
                loader.items.isEmpty() -> EmptyState(Icons.Default.PlayCircleOutline, L("Không có video nào"))
            }
        }
    })
}

// MARK: - dialogs and bars
@Composable
fun <T> ChoiceDialog(title: String, options: List<Pair<T, String>>, selected: T, onDismiss: () -> Unit, onPick: (T) -> Unit) {
    AlertDialog(
        onDismissRequest = onDismiss, title = { Text(title) },
        text = {
            LazyColumn {
                items(options) { (value, label) ->
                    Row(Modifier.fillMaxWidth().selectable(value == selected) { onPick(value); onDismiss() }.padding(vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically) {
                        RadioButton(selected = value == selected, onClick = null)
                        Spacer(Modifier.width(12.dp)); Text(label)
                    }
                }
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text(L("Đóng")) } },
    )
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun BackBar(title: String, actions: @Composable () -> Unit = {}) {
    TopAppBar(
        title = { Text(title, maxLines = 1, overflow = TextOverflow.Ellipsis) },
        navigationIcon = { IconButton(onClick = { Router.pop() }) { Icon(Icons.AutoMirrored.Filled.ArrowBack, L("Quay lại")) } },
        actions = { actions() },
    )
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun TitleBar(title: String, actions: @Composable () -> Unit = {}) {
    CenterAlignedTopAppBar(title = { Text(title, fontWeight = FontWeight.SemiBold) }, actions = { actions() })
}

/** remove-from-list style action helper */
fun removeAction(title: String, perform: (VideoItem) -> Unit) = VideoAction(title, Icons.Default.Delete, perform)

@Composable
fun rememberLaunch(): (suspend () -> Unit) -> Unit {
    val scope = rememberCoroutineScope()
    return remember(scope) { { block -> scope.launch { block() } } }
}

@Composable
fun isWide(): Boolean {
    val ctx = LocalContext.current
    return remember(ctx.resources.configuration.screenWidthDp) { derivedStateOf { ctx.resources.configuration.screenWidthDp >= 600 } }.value
}
