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
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Cancel
import androidx.compose.material.icons.filled.FilterList
import androidx.compose.material.icons.filled.FilterListOff
import androidx.compose.material.icons.filled.History
import androidx.compose.material.icons.filled.PanTool
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Shield
import androidx.compose.material.icons.filled.VerifiedUser
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.local.minitube.core.AppStore
import com.local.minitube.core.ChannelItem
import com.local.minitube.core.Ctx
import com.local.minitube.core.InnerTube
import com.local.minitube.core.Kids
import com.local.minitube.core.L
import kotlinx.coroutines.delay

object RecentSearches {
    private val prefs by lazy { Ctx.app.getSharedPreferences("search", 0) }
    var list by mutableStateOf(listOf<String>()); private set
    fun load() { list = prefs.getString("recent", "")!!.split("\n").filter { it.isNotEmpty() } }
    fun add(q: String) { list = (listOf(q) + list.filter { it != q }).take(12); prefs.edit().putString("recent", list.joinToString("\n")).apply() }
    fun clear() { list = emptyList(); prefs.edit().remove("recent").apply() }
}

@Composable
fun ChannelLine(c: ChannelItem, size: Int = 56, onClick: () -> Unit) {
    Row(Modifier.fillMaxWidth().clickable(onClick = onClick).padding(horizontal = 12.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        Avatar(c.avatar, c.name, size.dp)
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Text(c.name, style = MaterialTheme.typography.titleSmall)
            val sub = listOf(c.handle, c.subsText).filter { it.isNotEmpty() }.joinToString(" · ")
            if (sub.isNotEmpty()) Text(sub, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = MaterialTheme.colorScheme.outline)
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SearchScreen() {
    var text by rememberSaveable { mutableStateOf("") }
    var submitted by rememberSaveable { mutableStateOf("") }
    var focused by remember { mutableStateOf(false) }
    var suggestions by remember { mutableStateOf(listOf<String>()) }
    var filter by remember { mutableStateOf(InnerTube.SearchFilter()) }
    var channels by remember { mutableStateOf(listOf<ChannelItem>()) }
    var blocked by remember { mutableStateOf(false) }
    var searching by remember { mutableStateOf(false) }
    var showFilter by remember { mutableStateOf(false) }
    var loader by remember { mutableStateOf<ListLoader?>(null) }
    var runId by remember { mutableStateOf(0) }
    val fm = LocalFocusManager.current
    LaunchedEffect(Unit) { RecentSearches.load() }

    fun run(q0: String) {
        val q = q0.trim(); if (q.isEmpty()) return
        submitted = q; text = q; fm.clearFocus(); focused = false
        RecentSearches.add(q)
        if (!Kids.allowedQuery(q)) { blocked = true; return }
        blocked = false
        channels = emptyList()
        val f = filter
        loader = ListLoader { cont -> InnerTube.search(q, f, cont).let { it.videos to it.next } }
        runId++
    }

    LaunchedEffect(Router.query) { Router.query?.let { Router.query = null; run(it) } }
    LaunchedEffect(text, focused) {
        if (!focused) return@LaunchedEffect
        delay(250); suggestions = if (text.isEmpty()) emptyList() else InnerTube.suggestions(text)
    }
    LaunchedEffect(runId) {
        if (runId == 0) return@LaunchedEffect
        val q = submitted; val f = filter
        if (f.channelsOnly) {
            searching = true
            channels = runCatching { InnerTube.search(q, f).channels }.getOrDefault(emptyList()); searching = false
        } else {
            // channels for this keyword (shown above the videos)
            val cs = runCatching { InnerTube.search(q, InnerTube.SearchFilter(channelsOnly = true)).channels }.getOrDefault(emptyList())
            channels = if (Kids.cfg.enabled && Kids.cfg.approvedOnly) cs.filter { c -> Kids.cfg.approved.any { it.id == c.id } } else cs
        }
    }
    LaunchedEffect(loader) { if (!filter.channelsOnly) loader?.reload() }

    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
            Row(Modifier.weight(1f).clip(CircleShape).background(MaterialTheme.colorScheme.surfaceVariant).padding(horizontal = 12.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Default.Search, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
                Spacer(Modifier.width(8.dp))
                Box(Modifier.weight(1f)) {
                    if (text.isEmpty()) Text(L("Tìm video, kênh…"), color = MaterialTheme.colorScheme.onSurfaceVariant)
                    BasicTextField(text, { text = it; focused = true; if (it.isEmpty()) submitted = "" },
                        Modifier.fillMaxWidth().onFocusChanged { focused = it.isFocused }, singleLine = true,
                        textStyle = MaterialTheme.typography.bodyLarge.copy(color = MaterialTheme.colorScheme.onSurface),
                        cursorBrush = SolidColor(MaterialTheme.colorScheme.onSurface),
                        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search), keyboardActions = KeyboardActions(onSearch = { run(text) }))
                }
                if (text.isNotEmpty()) Icon(Icons.Default.Cancel, null, Modifier.clickable { text = ""; submitted = "" }, tint = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            if (submitted.isNotEmpty()) IconButton(onClick = { showFilter = true }) {
                Icon(if (filter.isDefault && !filter.channelsOnly) Icons.Default.FilterList else Icons.Default.FilterListOff, L("Bộ lọc"))
            }
        }
        when {
            focused && suggestions.isNotEmpty() && text != submitted -> LazyColumn {
                items(suggestions) { s ->
                    Row(Modifier.fillMaxWidth().clickable { run(s) }.padding(horizontal = 16.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                        Icon(Icons.Default.Search, null, tint = MaterialTheme.colorScheme.onSurfaceVariant); Spacer(Modifier.width(12.dp)); Text(s)
                    }
                }
            }
            submitted.isEmpty() -> RecentList { text = it; run(it) }
            blocked -> EmptyState(Icons.Default.PanTool, L("Từ khóa này bị chặn bởi chế độ trẻ em."))
            filter.channelsOnly -> LazyColumn(contentPadding = PaddingValues(bottom = 16.dp + miniInset())) {
                if (searching) item { Loading() }
                items(channels.take(20), key = { it.id }) { c -> ChannelLine(c) { Router.push(Route.Channel(c)) } }
            }
            else -> loader?.let { l ->
                VideoFeed(l, header = {
                    if (channels.isNotEmpty()) {
                        fullLine {
                            Column {
                                channels.take(3).forEach { c -> ChannelLine(c) { Router.push(Route.Channel(c)) } }
                                HorizontalDivider(Modifier.padding(top = 6.dp))
                            }
                        }
                    }
                })
            }
        }
    }

    if (showFilter) ModalBottomSheet(onDismissRequest = { showFilter = false }) {
        var f by remember { mutableStateOf(filter) }
        Column(Modifier.padding(horizontal = 16.dp).padding(bottom = 24.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            FilterGroup(L("Sắp xếp"), listOf(0 to L("Liên quan"), 3 to L("Ngày tải lên"), 4 to L("Lượt xem"), 2 to L("Xếp hạng")), f.sort) { f = f.copy(sort = it) }
            FilterGroup(L("Thời gian tải lên"), listOf(0 to L("Bất kỳ"), 1 to L("Giờ qua"), 2 to L("Hôm nay"), 3 to L("Tuần này"), 4 to L("Tháng này"), 5 to L("Năm nay")), f.date) { f = f.copy(date = it) }
            FilterGroup(L("Thời lượng"), listOf(0 to L("Bất kỳ"), 1 to L("Dưới 4 phút"), 3 to L("4–20 phút"), 2 to L("Trên 20 phút")), f.duration) { f = f.copy(duration = it) }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(L("Chỉ hiện kênh"), Modifier.weight(1f)); Switch(f.channelsOnly, { f = f.copy(channelsOnly = it) })
            }
            Row { Spacer(Modifier.weight(1f)); TextButton(onClick = { filter = f; showFilter = false; run(submitted) }) { Text(L("Xong")) } }
        }
    }
}

@Composable
private fun FilterGroup(title: String, options: List<Pair<Int, String>>, selected: Int, onPick: (Int) -> Unit) {
    Text(title, style = MaterialTheme.typography.labelLarge)
    LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        items(options) { (v, label) -> FilterChip(selected = v == selected, onClick = { onPick(v) }, label = { Text(label) }) }
    }
}

@Composable
private fun RecentList(onPick: (String) -> Unit) {
    val recents = RecentSearches.list
    if (recents.isEmpty()) { EmptyState(Icons.Default.Search, L("Nhập từ khóa để tìm video và kênh")); return }
    LazyColumn(contentPadding = PaddingValues(bottom = miniInset())) {
        item {
            Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(L("Tìm gần đây"), style = MaterialTheme.typography.titleMedium, modifier = Modifier.weight(1f))
                TextButton(onClick = { RecentSearches.clear() }) { Text(L("Xóa")) }
            }
        }
        items(recents) { r ->
            Row(Modifier.fillMaxWidth().clickable { onPick(r) }.padding(horizontal = 16.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Default.History, null, tint = MaterialTheme.colorScheme.onSurfaceVariant); Spacer(Modifier.width(12.dp)); Text(r)
            }
        }
    }
}

@Composable
fun ChannelScreen(channel: ChannelItem) {
    var header by remember(channel.id) { mutableStateOf(channel) }
    val id = channel.id
    val loader = remember(id) {
        ListLoader { cont ->
            if (cont != null) InnerTube.more(cont).let { p -> p.videos.map { it.copy(channelId = it.channelId.ifEmpty { id }) } to p.next }
            else InnerTube.channel(id).let { r ->
                r.page.videos.map { it.copy(channelId = it.channelId.ifEmpty { id }, channel = it.channel.ifEmpty { r.channel.name }) } to r.page.next
            }
        }
    }
    LaunchedEffect(id) {
        runCatching { InnerTube.channel(id) }.getOrNull()?.let { r ->
            var h = r.channel
            if (h.avatar == null) h = h.copy(avatar = channel.avatar)
            if (h.name == id) h = h.copy(name = channel.name)
            header = h
        }
        if (loader.items.isEmpty()) loader.reload()
    }
    val approved = Kids.cfg.approved.any { it.id == header.id }
    Column(Modifier.fillMaxSize()) {
        BackBar(header.name)
        val head: androidx.compose.foundation.lazy.grid.LazyGridScope.() -> Unit = {
            fullLine { ChannelHeader(header, approved) }
        }
        if (Kids.cfg.enabled && Kids.cfg.approvedOnly && !approved) {
            ChannelHeader(header, approved)
            EmptyState(Icons.Outlined.Lock, L("Kênh này chưa được phụ huynh duyệt."))
        } else VideoFeed(loader, header = head)
    }
}

@Composable
private fun ChannelHeader(header: ChannelItem, approved: Boolean) {
    Column(Modifier.fillMaxWidth().padding(vertical = 8.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Avatar(header.avatar, header.name, 84.dp)
        Text(header.name, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold, textAlign = TextAlign.Center)
        val sub = listOf(header.handle, header.subsText).filter { it.isNotEmpty() }.joinToString(" · ")
        if (sub.isNotEmpty()) Text(sub, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
            SubscribeButton(header)
            if (Kids.cfg.enabled && Kids.parentActive) {
                OutlinedButton(onClick = {
                    Kids.update { c -> c.copy(approved = if (approved) c.approved.filter { it.id != header.id } else c.approved + header) }
                }) {
                    Icon(if (approved) Icons.Default.VerifiedUser else Icons.Default.Shield, null); Spacer(Modifier.width(6.dp))
                    Text(if (approved) L("Đã duyệt") else L("Duyệt kênh"))
                }
            }
        }
        Spacer(Modifier.height(4.dp))
    }
}

@Composable
fun SubscribeButton(ch: ChannelItem, small: Boolean = false) {
    val on = AppStore.isSub(ch.id)
    Text(
        if (on) L("Đã đăng ký") else L("Đăng ký"),
        color = if (on) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.onPrimary,
        style = if (small) MaterialTheme.typography.labelLarge else MaterialTheme.typography.titleSmall,
        modifier = Modifier.clip(CircleShape).background(if (on) MaterialTheme.colorScheme.surfaceVariant else MaterialTheme.colorScheme.primary)
            .clickable { AppStore.toggleSub(ch) }.padding(horizontal = if (small) 14.dp else 20.dp, vertical = if (small) 7.dp else 9.dp),
    )
}

