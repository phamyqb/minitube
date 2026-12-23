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
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.Sort
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.CommentsDisabled
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material.icons.filled.ModeComment
import androidx.compose.material.icons.filled.ThumbUp
import androidx.compose.material.icons.filled.VerticalAlignBottom
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.IconToggleButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.local.minitube.core.ChatMessage
import com.local.minitube.core.Comment
import com.local.minitube.core.CommentsModel
import com.local.minitube.core.L
import com.local.minitube.core.LiveChatModel
import com.local.minitube.player.PlayerModel

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun CommentsSheet(videoId: String, onDismiss: () -> Unit) {
    val model = remember(videoId) { CommentsModel(videoId) }
    val launch = rememberLaunch()
    var sortMenu by remember { mutableStateOf(false) }
    LaunchedEffect(videoId) { model.start() }
    ModalBottomSheet(onDismissRequest = onDismiss) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(L("Bình luận") + (model.total?.let { " · $it" } ?: ""), style = MaterialTheme.typography.titleMedium, modifier = Modifier.weight(1f).padding(start = 4.dp))
            if (model.sorts.size > 1) Box {
                IconButton(onClick = { sortMenu = true }) { Icon(Icons.AutoMirrored.Filled.Sort, L("Sắp xếp")) }
                DropdownMenu(sortMenu, { sortMenu = false }) {
                    model.sorts.forEach { s ->
                        DropdownMenuItem(text = { Text(s.title) }, leadingIcon = { if (s.selected) Icon(Icons.Default.Check, null) },
                            onClick = { sortMenu = false; launch { model.pick(s) } })
                    }
                }
            }
            IconButton(onClick = onDismiss) { Icon(Icons.Default.Close, L("Xong")) }
        }
        HorizontalDivider()
        LazyColumn(Modifier.fillMaxWidth().fillMaxHeight(0.85f), contentPadding = PaddingValues(14.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            items(model.items, key = { it.id }) { c ->
                CommentRow(c, model)
                LaunchedEffect(c.id) { model.loadMore(c) }
            }
            item {
                when {
                    model.loading -> Loading()
                    model.disabled -> EmptyState(Icons.Default.CommentsDisabled, L("Bình luận đã bị tắt cho video này"))
                    model.error != null && model.items.isEmpty() -> EmptyState(Icons.Default.ModeComment, model.error ?: "")
                }
            }
        }
    }
}

@Composable
private fun CommentRow(c: Comment, model: CommentsModel) {
    var expanded by remember { mutableStateOf(false) }
    val launch = rememberLaunch()
    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Avatar(c.avatar, c.author.trimStart('@'), if (c.isReply) 24.dp else 34.dp)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(c.author, style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold, maxLines = 1,
                    modifier = if (c.byCreator) Modifier.clip(CircleShape).background(MaterialTheme.colorScheme.surfaceVariant).padding(horizontal = 6.dp) else Modifier)
                Text(c.published, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            SelectionContainer {
                Text(c.text, style = MaterialTheme.typography.bodyMedium, maxLines = if (expanded) Int.MAX_VALUE else 6, modifier = Modifier.clickable { expanded = !expanded })
            }
            Row(horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
                if (c.likes.isNotEmpty()) Row(verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Default.ThumbUp, null, Modifier.size(14.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant); Spacer(Modifier.width(4.dp))
                    Text(c.likes, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                if (c.replyCount > 0 && c.repliesToken != null) {
                    val open = model.replies[c.id] != null
                    Row(Modifier.clickable { launch { model.toggleReplies(c) } }, verticalAlignment = Alignment.CenterVertically) {
                        Icon(if (open) Icons.Default.KeyboardArrowUp else Icons.Default.KeyboardArrowDown, null, tint = MaterialTheme.colorScheme.tertiary)
                        Text("${c.replyCount} ${L("phản hồi")}", style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.tertiary)
                    }
                }
            }
            val rs = model.replies[c.id]
            if (rs != null) {
                Column(Modifier.padding(top = 6.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    rs.forEach { CommentRow(it, model) }
                    if (model.hasMoreReplies(c)) TextButton(onClick = { launch { model.loadReplies(c) } }) { Text(L("Hiện thêm phản hồi")) }
                    TextButton(onClick = { model.collapse(c) }) { Text(L("Ẩn phản hồi"), color = MaterialTheme.colorScheme.onSurfaceVariant) }
                }
            } else if (model.replyLoading[c.id] == true) CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
        }
    }
}

// MARK: - live chat (read-only)
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun LiveChatSheet(token: String, onDismiss: () -> Unit) {
    val model = PlayerModel.chat
    var autoScroll by remember { mutableStateOf(true) }
    DisposableEffect(token) { model.start(token); onDispose { if (!PlayerModel.chatOpen) model.stop() } }
    ModalBottomSheet(onDismissRequest = onDismiss) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp), verticalAlignment = Alignment.CenterVertically) {
            IconToggleButton(autoScroll, { autoScroll = it }) { Icon(Icons.Default.VerticalAlignBottom, L("Tự cuộn"), tint = if (autoScroll) MaterialTheme.colorScheme.tertiary else MaterialTheme.colorScheme.onSurfaceVariant) }
            Text(L("Chat trực tiếp"), style = MaterialTheme.typography.titleMedium, modifier = Modifier.weight(1f))
            IconButton(onClick = onDismiss) { Icon(Icons.Default.Close, L("Xong")) }
        }
        HorizontalDivider()
        Box(Modifier.fillMaxHeight(0.7f)) { ChatList(model, autoScroll) }
    }
}

/** right-hand chat column used in fullscreen (video shrinks to the left, like YouTube) */
@Composable
fun LiveChatPanel(token: String, modifier: Modifier = Modifier) {
    val model = PlayerModel.chat
    var autoScroll by remember { mutableStateOf(true) }
    DisposableEffect(token) { model.start(token); onDispose { model.stop() } }
    Column(modifier.background(Color(0xFF121212))) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 10.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(L("Chat trực tiếp"), color = Color.White, style = MaterialTheme.typography.labelLarge, modifier = Modifier.weight(1f))
            IconButton(onClick = { autoScroll = !autoScroll }) { Icon(Icons.Default.VerticalAlignBottom, L("Tự cuộn"), tint = if (autoScroll) Color.White else Color.Gray) }
            IconButton(onClick = { PlayerModel.chatOpen = false }) { Icon(Icons.Default.Close, L("Đóng"), tint = Color.White) }
        }
        HorizontalDivider(color = Color.White.copy(alpha = 0.2f))
        ChatList(model, autoScroll, compact = true, dark = true)
    }
}

@Composable
private fun ChatList(model: LiveChatModel, autoScroll: Boolean, compact: Boolean = false, dark: Boolean = false) {
    val state = rememberLazyListState()
    val last = model.messages.lastOrNull()?.id
    LaunchedEffect(last) { if (autoScroll && model.messages.isNotEmpty()) state.animateScrollToItem(model.messages.lastIndex) }
    LazyColumn(Modifier.fillMaxSize(), state = state, contentPadding = PaddingValues(horizontal = 10.dp, vertical = 8.dp),
        verticalArrangement = Arrangement.spacedBy(if (compact) 6.dp else 8.dp)) {
        items(model.messages, key = { it.id }) { ChatRow(it, compact, dark) }
        if (model.messages.isEmpty() && model.status == null) item { Loading() }
        model.status?.let { s -> item { Text(s, style = MaterialTheme.typography.bodySmall, color = Color.Gray, modifier = Modifier.fillMaxWidth().padding(12.dp)) } }
    }
}

@Composable
private fun ChatRow(m: ChatMessage, compact: Boolean, dark: Boolean) {
    val authorColor = when { m.owner -> Color(0xFFFFA000); m.moderator -> Color(0xFF5E84F1); m.member -> Color(0xFF2BA640); else -> Color.Gray }
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Avatar(m.avatar, m.author, if (compact) 18.dp else 22.dp)
        Column {
            m.amount?.let {
                Text(it, color = Color.Black, fontSize = 11.sp, fontWeight = FontWeight.Bold,
                    modifier = Modifier.clip(CircleShape).background(Color(0xFFFFCA28)).padding(horizontal = 8.dp, vertical = 2.dp))
            }
            SelectionContainer {
                Text(buildAnnotatedString {
                    withStyle(SpanStyle(color = authorColor, fontWeight = FontWeight.SemiBold, fontSize = if (compact) 11.sp else 12.sp)) { append(m.author + "  ") }
                    withStyle(SpanStyle(color = if (dark) Color.White else MaterialTheme.colorScheme.onSurface, fontSize = if (compact) 12.sp else 14.sp)) { append(m.text) }
                })
            }
        }
    }
}
