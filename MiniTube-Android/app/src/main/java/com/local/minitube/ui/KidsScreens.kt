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
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.HourglassBottom
import androidx.compose.material.icons.filled.NightsStay
import androidx.compose.material.icons.filled.Remove
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.local.minitube.core.ChannelItem
import com.local.minitube.core.InnerTube
import com.local.minitube.core.Kids
import com.local.minitube.core.KidsConfig
import com.local.minitube.core.KidsLock
import com.local.minitube.core.L
import java.text.DateFormat
import java.util.Calendar

@Composable
private fun StepperRow(text: String, onMinus: () -> Unit, onPlus: () -> Unit) {
    ListItem(headlineContent = { Text(text) }, trailingContent = {
        Row {
            IconButton(onClick = onMinus) { Icon(Icons.Default.Remove, "-") }
            IconButton(onClick = onPlus) { Icon(Icons.Default.Add, "+") }
        }
    })
}

@Composable
fun KidsSettingsScreen() {
    val cfg = Kids.cfg
    fun upd(f: (KidsConfig) -> KidsConfig) = Kids.update(f)
    var pinSheet by remember { mutableStateOf<PinPurpose?>(null) }
    var word by remember { mutableStateOf("") }
    var addChannel by remember { mutableStateOf(false) }
    DisposableEffect(Unit) { onDispose { Kids.lockParent() } }
    val min = L("phút")

    Column(Modifier.fillMaxSize()) {
        BackBar(L("Chế độ trẻ em"))
        LazyColumn(contentPadding = PaddingValues(bottom = 24.dp + miniInset())) {
            section(L("Chế độ trẻ em"), L("Khi bật: Cài đặt cần mã PIN, video bị lọc theo quy tắc bên dưới, hết giờ sẽ khóa ứng dụng.")) {
                item {
                    SwitchRow(L("Bật chế độ trẻ em"), cfg.enabled) { on ->
                        if (on && !Kids.hasPin) pinSheet = PinPurpose.SET_NEW else { upd { it.copy(enabled = on) }; if (on) Kids.unlockParent() }
                    }
                }
                item { ListItem(headlineContent = { Text(if (Kids.hasPin) L("Đổi mã PIN") else L("Đặt mã PIN"), color = MaterialTheme.colorScheme.tertiary) },
                    modifier = Modifier.clickable { pinSheet = PinPurpose.SET_NEW }) }
            }
            section(L("Thời gian xem")) {
                item {
                    StepperRow(if (cfg.dailyMinutes == 0) L("Giới hạn mỗi ngày: không giới hạn") else "${L("Giới hạn mỗi ngày")}: ${cfg.dailyMinutes} $min",
                        { upd { it.copy(dailyMinutes = (it.dailyMinutes - 15).coerceIn(0, 480)) } }, { upd { it.copy(dailyMinutes = (it.dailyMinutes + 15).coerceIn(0, 480)) } })
                }
                item { SwitchRow(L("Chỉ cho xem trong khung giờ"), cfg.scheduleOn) { v -> upd { it.copy(scheduleOn = v) } } }
                if (cfg.scheduleOn) {
                    item { StepperRow("${L("Từ")} ${cfg.startHour}:00", { upd { it.copy(startHour = (it.startHour + 23) % 24) } }, { upd { it.copy(startHour = (it.startHour + 1) % 24) } }) }
                    item { StepperRow("${L("Đến")} ${cfg.endHour}:00", { upd { it.copy(endHour = (it.endHour + 23) % 24) } }, { upd { it.copy(endHour = (it.endHour + 1) % 24) } }) }
                }
                item {
                    StepperRow(if (cfg.eyeBreakMin == 0) L("Nhắc nghỉ mắt: tắt") else "${L("Nhắc nghỉ mắt sau")} ${cfg.eyeBreakMin} $min",
                        { upd { it.copy(eyeBreakMin = (it.eyeBreakMin - 5).coerceIn(0, 120)) } }, { upd { it.copy(eyeBreakMin = (it.eyeBreakMin + 5).coerceIn(0, 120)) } })
                }
                item { ListItem(headlineContent = { Text(L("Thêm 15 phút hôm nay"), color = MaterialTheme.colorScheme.tertiary) }, modifier = Modifier.clickable { Kids.addBonus(15) }) }
                item { ListItem(headlineContent = { Text(L("Đã xem hôm nay")) }, trailingContent = { Text("${Kids.todaySeconds / 60} $min") }) }
            }
            section(L("Nội dung")) {
                item { SwitchRow(L("Chế độ hạn chế của YouTube"), cfg.safety) { v -> upd { it.copy(safety = v) } } }
                item { SwitchRow(L("Chỉ xem kênh đã duyệt"), cfg.approvedOnly) { v -> upd { it.copy(approvedOnly = v) } } }
            }
            section(L("Kênh đã duyệt")) {
                items(cfg.approved, key = { "a" + it.id }) { c ->
                    ListItem(headlineContent = { Text(c.name) }, leadingContent = { Avatar(c.avatar, c.name, 30.dp) },
                        trailingContent = { IconButton(onClick = { upd { k -> k.copy(approved = k.approved.filter { it.id != c.id }) } }) { Icon(Icons.Default.Close, L("Xóa")) } })
                }
                item { ListItem(headlineContent = { Text(L("Thêm kênh"), color = MaterialTheme.colorScheme.tertiary) }, leadingContent = { Icon(Icons.Default.Add, null) },
                    modifier = Modifier.clickable { addChannel = true }) }
            }
            section(L("Từ khóa cấm")) {
                items(cfg.banned, key = { "w$it" }) { w ->
                    ListItem(headlineContent = { Text(w) },
                        trailingContent = { IconButton(onClick = { upd { k -> k.copy(banned = k.banned.filter { it != w }) } }) { Icon(Icons.Default.Close, L("Xóa")) } })
                }
                item {
                    fun add() { val w = word.trim(); if (w.isNotEmpty() && w !in cfg.banned) upd { it.copy(banned = it.banned + w) }; word = "" }
                    Row(Modifier.padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
                        OutlinedTextField(word, { word = it }, Modifier.weight(1f), placeholder = { Text(L("Thêm từ khóa (không phân biệt dấu)")) }, singleLine = true,
                            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done), keyboardActions = KeyboardActions(onDone = { add() }))
                        TextButton(enabled = word.isNotBlank(), onClick = { add() }) { Text(L("Thêm")) }
                    }
                }
            }
            section(L("Thời gian xem 14 ngày qua")) {
                val fmt = DateFormat.getDateInstance(DateFormat.MEDIUM)
                for (i in 0 until 14) {
                    val d = Calendar.getInstance().apply { add(Calendar.DAY_OF_YEAR, -i) }.time
                    val s = cfg.daily[Kids.dayKey(d)] ?: 0
                    if (s > 0) item { ListItem(headlineContent = { Text(fmt.format(d)) }, trailingContent = { Text("${s / 60} $min") }) }
                }
            }
            section(L("Video đã xem gần đây")) {
                if (cfg.recent.isEmpty()) item { Text(L("Chưa có"), color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(16.dp)) }
                items(cfg.recent.take(30), key = { "r" + it.id }) { v ->
                    Row(Modifier.padding(horizontal = 16.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                        Box(Modifier.width(90.dp).clip(RoundedCornerShape(6.dp))) { Thumb(v.thumb) }
                        Spacer(Modifier.width(10.dp))
                        Column { Text(v.title, maxLines = 2, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodySmall); Text(v.channel, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant) }
                    }
                }
                if (cfg.recent.isNotEmpty()) item { ListItem(headlineContent = { Text(L("Xóa danh sách"), color = YtRed) }, modifier = Modifier.clickable { upd { it.copy(recent = emptyList()) } }) }
            }
        }
    }
    pinSheet?.let { p -> PinDialog(p, onDismiss = { pinSheet = null }) { ok -> if (ok && p == PinPurpose.SET_NEW) { upd { it.copy(enabled = true) }; Kids.unlockParent() } } }
    if (addChannel) ApproveChannelSheet { addChannel = false }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ApproveChannelSheet(onDismiss: () -> Unit) {
    var q by remember { mutableStateOf("") }
    var results by remember { mutableStateOf(listOf<ChannelItem>()) }
    var busy by remember { mutableStateOf(false) }
    val launch = rememberLaunch()
    fun search() {
        if (q.isBlank()) return
        busy = true
        launch { results = runCatching { InnerTube.search(q, InnerTube.SearchFilter(channelsOnly = true)).channels }.getOrDefault(emptyList()); busy = false }
    }
    ModalBottomSheet(onDismissRequest = onDismiss, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)) {
        Row(Modifier.padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
            OutlinedTextField(q, { q = it }, Modifier.weight(1f), placeholder = { Text(L("Tên kênh")) }, singleLine = true, leadingIcon = { Icon(Icons.Default.Search, null) },
                keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search), keyboardActions = KeyboardActions(onSearch = { search() }))
            TextButton(onClick = onDismiss) { Text(L("Xong")) }
        }
        LazyColumn(Modifier.fillMaxWidth().height(480.dp)) {
            if (busy) item { Loading() }
            else if (results.isEmpty()) item { EmptyState(Icons.Default.Search, L("Tìm tên kênh để duyệt")) }
            items(results, key = { it.id }) { c ->
                val ok = Kids.cfg.approved.any { it.id == c.id }
                ListItem(headlineContent = { Text(c.name) }, supportingContent = { Text(c.subsText) }, leadingContent = { Avatar(c.avatar, c.name, 40.dp) },
                    trailingContent = { if (ok) Icon(Icons.Default.CheckCircle, null, tint = Color(0xFF2E7D32)) },
                    modifier = Modifier.clickable { if (!ok) Kids.update { it.copy(approved = it.approved + c) } })
            }
        }
    }
}

/** Full-screen lock when the daily limit is reached / outside the allowed hours */
@Composable
fun LockView() {
    var pin by remember { mutableStateOf(false) }
    val schedule = Kids.lock == KidsLock.SCHEDULE
    Box(Modifier.fillMaxSize().background(Brush.verticalGradient(listOf(Color(0xFF3F51B5), Color(0xFF8E24AA)))).clickable(enabled = false) {}, contentAlignment = Alignment.Center) {
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Icon(if (schedule) Icons.Default.NightsStay else Icons.Default.HourglassBottom, null, Modifier.size(64.dp), tint = Color.White)
            Text(if (schedule) L("Ngoài giờ xem rồi") else L("Hết giờ xem hôm nay"), style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold, color = Color.White)
            Text(if (schedule) "${L("Mở lại lúc")} ${Kids.cfg.startHour}:00" else L("Hẹn gặp lại con vào ngày mai nhé!"), color = Color.White)
            Spacer(Modifier.height(12.dp))
            Button(onClick = { pin = true }, colors = ButtonDefaults.buttonColors(containerColor = Color.White, contentColor = Color(0xFF3F51B5))) { Text(L("Phụ huynh")) }
        }
    }
    if (pin) PinDialog(PinPurpose.UNLOCK_APP, onDismiss = { pin = false }) { ok -> if (ok) { Kids.addBonus(15); Kids.unlockParent() } }
}
