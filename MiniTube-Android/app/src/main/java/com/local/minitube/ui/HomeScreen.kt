// SPDX-License-Identifier: GPL-3.0-only
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.
package com.local.minitube.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AccountCircle
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.Cancel
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.People
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.PlayCircleOutline
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.outlined.AccountCircle
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.local.minitube.core.Account
import com.local.minitube.core.AppStore
import com.local.minitube.core.InnerTube
import com.local.minitube.core.Kids
import com.local.minitube.core.L
import com.local.minitube.core.VideoItem
import com.local.minitube.core.relativeAgeSeconds
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit

private sealed interface HomeKind {
    data object Account : HomeKind
    data object Suggest : HomeKind
    data object Resume : HomeKind
    data object Subs : HomeKind
    data class ChipK(val index: Int) : HomeKind
}

private data class HomeTab(val kind: HomeKind, val icon: ImageVector?, val title: String)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun HomeScreen() {
    val useAccount = Account.signedIn && !Kids.cfg.enabled
    val chips = AppStore.settings.chips
    val tabs = buildList {
        if (useAccount) add(HomeTab(HomeKind.Account, Icons.Default.Home, L("Của bạn")))
        add(HomeTab(HomeKind.Suggest, Icons.Default.AutoAwesome, L("Gợi ý")))
        add(HomeTab(HomeKind.Resume, Icons.Default.PlayCircleOutline, L("Xem tiếp")))
        add(HomeTab(HomeKind.Subs, Icons.Default.People, L("Đăng ký")))
        chips.forEachIndexed { i, c -> add(HomeTab(HomeKind.ChipK(i), null, L(c.name))) }
    }
    var tab by rememberSaveable { mutableIntStateOf(0) }
    LaunchedEffect(useAccount, Kids.cfg.enabled) { tab = 0 }
    if (tab > tabs.lastIndex) tab = tabs.lastIndex
    val kind = tabs.getOrNull(tab)?.kind ?: HomeKind.Suggest

    val accountHome = remember { ListLoader { c -> Account.feed("FEwhat_to_watch", c).let { it.videos to it.next } } }
    val accountSubs = remember { ListLoader { c -> Account.feed("FEsubscriptions", c).let { it.videos to it.next } } }
    val suggest = remember { ListLoader { HomeFeeds.suggest() } }
    val subsFeed = remember { ListLoader { HomeFeeds.subscriptions() } }
    val chip = (kind as? HomeKind.ChipK)?.let { chips.getOrNull(it.index) }
    val chipLoader = remember(chip?.id, chip?.query) {
        chip?.let { c -> ListLoader { cont -> if (!Kids.allowedQuery(c.query)) emptyList<VideoItem>() to null else InnerTube.search(c.query, continuation = cont).let { it.videos to it.next } } }
    }
    val loader: ListLoader? = when (kind) {
        HomeKind.Account -> accountHome
        HomeKind.Suggest -> suggest
        HomeKind.Subs -> if (useAccount) accountSubs else if (AppStore.subs.isEmpty()) null else subsFeed
        is HomeKind.ChipK -> chipLoader
        HomeKind.Resume -> null
    }
    LaunchedEffect(loader, useAccount, Kids.cfg.enabled) { loader?.reload() }
    val launch = rememberLaunch()

    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        HomeHeader()
        val chipState = rememberLazyListState()
        LaunchedEffect(tab) { chipState.animateScrollToItem(maxOf(0, tab - 1)) }
        LazyRow(state = chipState, contentPadding = PaddingValues(horizontal = 12.dp, vertical = 6.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            itemsIndexed(tabs) { i, t ->
                val on = i == tab
                Row(Modifier.clip(CircleShape).background(if (on) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.surfaceVariant)
                    .clickable { tab = i }.padding(horizontal = 14.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                    val c = if (on) MaterialTheme.colorScheme.onPrimary else MaterialTheme.colorScheme.onSurface
                    t.icon?.let { Icon(it, null, Modifier.size(16.dp), tint = c); Spacer(Modifier.width(4.dp)) }
                    Text(t.title, color = c, style = MaterialTheme.typography.labelLarge)
                }
            }
        }
        when {
            kind == HomeKind.Resume -> {
                val items = Feed.clean(AppStore.continueWatching.map { it.video })
                if (items.isEmpty()) EmptyState(Icons.Default.PlayCircleOutline, L("Chưa có video nào đang xem dở")) else VideoGrid(items)
            }
            kind == HomeKind.Subs && loader == null ->
                EmptyState(Icons.Default.People, L("Bạn chưa đăng ký kênh nào. Vào trang kênh và bấm Đăng ký."))
            loader != null -> PullToRefreshBox(isRefreshing = loader.loading && loader.items.isNotEmpty(), onRefresh = { launch { loader.reload() } }) {
                VideoFeed(loader)
            }
        }
    }
}

/** YouTube-style top bar: logo on the left; search (inline, with suggestions) and profile on the right. */
@Composable
private fun HomeHeader() {
    var searching by remember { mutableStateOf(false) }
    var text by remember { mutableStateOf("") }
    var suggestions by remember { mutableStateOf(listOf<String>()) }
    val focus = remember { FocusRequester() }
    val fm = LocalFocusManager.current
    fun close() { fm.clearFocus(); searching = false; text = ""; suggestions = emptyList() }
    fun go(q: String) {
        val s = q.trim(); if (s.isEmpty()) return
        Router.query = s; Router.select(1); close()
    }
    LaunchedEffect(text, searching) {
        if (!searching) return@LaunchedEffect
        delay(250)
        suggestions = if (text.isEmpty()) emptyList() else InnerTube.suggestions(text)
    }
    Column {
        Row(Modifier.fillMaxWidth().heightIn(min = 52.dp).padding(horizontal = 12.dp), verticalAlignment = Alignment.CenterVertically) {
            if (searching) {
                Row(Modifier.weight(1f).clip(CircleShape).background(MaterialTheme.colorScheme.surfaceVariant).padding(horizontal = 12.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Default.Search, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
                    Spacer(Modifier.width(8.dp))
                    Box(Modifier.weight(1f)) {
                        if (text.isEmpty()) Text(L("Tìm video, kênh…"), color = MaterialTheme.colorScheme.onSurfaceVariant)
                        BasicTextField(text, { text = it }, Modifier.fillMaxWidth().focusRequester(focus), singleLine = true,
                            textStyle = MaterialTheme.typography.bodyLarge.copy(color = MaterialTheme.colorScheme.onSurface),
                            cursorBrush = SolidColor(MaterialTheme.colorScheme.onSurface),
                            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search), keyboardActions = KeyboardActions(onSearch = { go(text) }))
                    }
                    if (text.isNotEmpty()) Icon(Icons.Default.Cancel, null, Modifier.clickable { text = "" }, tint = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                TextButton(onClick = { close() }) { Text(L("Hủy")) }
                LaunchedEffect(Unit) { focus.requestFocus() }
            } else {
                Logo()
                Spacer(Modifier.weight(1f))
                IconButton(onClick = { searching = true }) { Icon(Icons.Default.Search, L("Tìm kiếm")) }
                IconButton(onClick = { Router.select(3) }) {
                    Icon(if (Account.signedIn) Icons.Default.AccountCircle else Icons.Outlined.AccountCircle, L("Cài đặt"), Modifier.size(28.dp))
                }
            }
        }
        if (searching && suggestions.isNotEmpty()) {
            LazyColumn(Modifier.heightIn(max = 320.dp).background(MaterialTheme.colorScheme.background)) {
                items(suggestions) { s ->
                    Row(Modifier.fillMaxWidth().clickable { go(s) }.padding(horizontal = 16.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                        Icon(Icons.Default.Search, null, tint = MaterialTheme.colorScheme.onSurfaceVariant); Spacer(Modifier.width(12.dp)); Text(s)
                    }
                }
            }
            HorizontalDivider()
        }
    }
}

@Composable
fun Logo() {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(width = 30.dp, height = 21.dp).clip(RoundedCornerShape(6.dp)).background(YtRed), contentAlignment = Alignment.Center) {
            Icon(Icons.Default.PlayArrow, null, Modifier.size(16.dp), tint = Color.White)
        }
        Spacer(Modifier.width(6.dp))
        Text("Mini Tube", fontWeight = FontWeight.Bold, fontSize = 20.sp, letterSpacing = (-0.5).sp)
    }
}

object HomeFeeds {
    /** "Gợi ý": related videos of what was watched lately, else the first keyword tab */
    suspend fun suggest(): Pair<List<VideoItem>, String?> = coroutineScope {
        val seeds = AppStore.history.take(3).map { it.video.id }
        var out = seeds.map { s -> async { runCatching { InnerTube.related(s).videos }.getOrDefault(emptyList()) } }.awaitAll().flatten()
        if (out.isNotEmpty()) {
            val seen = AppStore.history.map { it.id }.toHashSet(); val ids = HashSet<String>()
            out = out.filter { it.id !in seen && ids.add(it.id) }.shuffled()
        }
        val q = AppStore.settings.chips.firstOrNull()?.query
        if (out.size < 10 && q != null && Kids.allowedQuery(q)) {
            runCatching { InnerTube.search(q) }.getOrNull()?.let { p -> val ids = out.map { it.id }.toHashSet(); out = out + p.videos.filter { ids.add(it.id) } }
        }
        out to null
    }

    /** latest uploads from subscribed channels, newest first */
    suspend fun subscriptions(): Pair<List<VideoItem>, String?> = coroutineScope {
        val sem = Semaphore(8)
        val all = AppStore.subs.take(40).map { c ->
            async {
                sem.withPermit {
                    runCatching { InnerTube.channel(c.id).page.videos.take(6) }.getOrDefault(emptyList()).map { v ->
                        v.copy(channelId = v.channelId.ifEmpty { c.id }, channel = v.channel.ifEmpty { c.name })
                    }
                }
            }
        }.awaitAll().flatten()
        all.sortedBy { relativeAgeSeconds(it.publishedText) } to null
    }
}
