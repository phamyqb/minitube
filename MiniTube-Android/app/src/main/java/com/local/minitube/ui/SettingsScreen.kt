// SPDX-License-Identifier: GPL-3.0-only
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.
package com.local.minitube.ui

import android.content.Intent
import android.net.Uri
import androidx.compose.animation.core.Animatable
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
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
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.OpenInNew
import androidx.compose.material.icons.filled.AccountCircle
import androidx.compose.material.icons.filled.ArrowDownward
import androidx.compose.material.icons.filled.ArrowUpward
import androidx.compose.material.icons.filled.ContentCopy
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.EscalatorWarning
import androidx.compose.material.icons.filled.PersonAdd
import androidx.compose.material.icons.filled.Tv
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.local.minitube.core.Account
import com.local.minitube.core.AppStore
import com.local.minitube.core.Chip
import com.local.minitube.core.Kids
import com.local.minitube.core.L
import com.local.minitube.core.Settings
import com.local.minitube.core.rateLabel
import kotlinx.coroutines.delay
import kotlin.math.roundToInt

fun LazyListScope.section(title: String, footer: String? = null, content: LazyListScope.() -> Unit) {
    item { Text(title, style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.tertiary, modifier = Modifier.padding(start = 16.dp, top = 20.dp, bottom = 4.dp)) }
    content()
    footer?.let { item { Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(horizontal = 16.dp, vertical = 4.dp)) } }
}

@Composable
fun SwitchRow(title: String, value: Boolean, onChange: (Boolean) -> Unit) {
    ListItem(headlineContent = { Text(title) }, trailingContent = { Switch(value, onChange) }, modifier = Modifier.clickable { onChange(!value) })
}

@Composable
fun <T> PickerRow(title: String, options: List<Pair<T, String>>, selected: T, onPick: (T) -> Unit) {
    var open by remember { mutableStateOf(false) }
    ListItem(headlineContent = { Text(title) },
        trailingContent = { Text(options.firstOrNull { it.first == selected }?.second ?: "", color = MaterialTheme.colorScheme.onSurfaceVariant) },
        modifier = Modifier.clickable { open = true })
    if (open) ChoiceDialog(title, options, selected, { open = false }, onPick)
}

@Composable
fun SettingsScreen() {
    val s = AppStore.settings
    fun set(f: (Settings) -> Settings) = AppStore.updateSettings(f)
    var showLogin by remember { mutableStateOf(false) }
    var pinFor by remember { mutableStateOf<PinPurpose?>(null) }

    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        TitleBar(L("Cài đặt"))
        LazyColumn(contentPadding = PaddingValues(bottom = 24.dp + miniInset())) {
            if (!Kids.cfg.enabled || Kids.parentActive) {
                section(L("Tài khoản YouTube"), L("Đăng nhập để xem trang chủ cá nhân, kênh đã đăng ký, lịch sử, video đã thích và Xem sau của tài khoản.")) {
                    if (Account.signedIn) {
                        item {
                            ListItem(headlineContent = { Text(Account.name.ifEmpty { L("Đã đăng nhập") }, fontWeight = FontWeight.SemiBold) },
                                supportingContent = { if (Account.handle.isNotEmpty()) Text(Account.handle) },
                                leadingContent = { Icon(Icons.Default.AccountCircle, null, Modifier.size(40.dp), tint = MaterialTheme.colorScheme.tertiary) })
                        }
                        item { ListItem(headlineContent = { Text(L("Đăng xuất"), color = YtRed) }, modifier = Modifier.clickable { Account.signOut() }) }
                    } else item {
                        ListItem(headlineContent = { Text(L("Đăng nhập tài khoản YouTube")) }, leadingContent = { Icon(Icons.Default.PersonAdd, null) },
                            modifier = Modifier.clickable { showLogin = true; Account.startLogin() })
                    }
                }
            }
            section(L("Giao diện")) {
                item { PickerRow(L("Ngôn ngữ"), listOf("vi" to "Tiếng Việt", "en" to "English"), s.lang) { v -> set { it.copy(lang = v) } } }
                item { PickerRow(L("Chủ đề"), listOf(0 to L("Theo hệ thống"), 1 to L("Sáng"), 2 to L("Tối")), s.theme) { v -> set { it.copy(theme = v) } } }
                item { ListItem(headlineContent = { Text(L("Tab trang chủ")) }, modifier = Modifier.clickable { Router.push(Route.Chips()) }) }
            }
            section(L("Phát video")) {
                item { PickerRow(L("Chất lượng tối đa"), listOf(0 to L("Tự động"), 1080 to "1080p", 720 to "720p", 480 to "480p", 360 to "360p"), s.maxQuality) { v -> set { it.copy(maxQuality = v) } } }
                item { PickerRow(L("Tốc độ mặc định"), listOf(0.75, 1.0, 1.25, 1.5, 2.0).map { it to rateLabel(it) }, s.rate) { v -> set { it.copy(rate = v) } } }
                item {
                    PickerRow(L("Phụ đề mặc định"), listOf("" to L("Tắt"), "vi" to "Tiếng Việt", "en" to "English", "zh" to "中文", "ja" to "日本語", "ko" to "한국어"), s.subtitleLang) { v ->
                        set { it.copy(subtitleLang = v) }
                    }
                }
                item { SwitchRow(L("Tự phát video tiếp theo"), s.autoplay) { v -> set { it.copy(autoplay = v) } } }
                item { SwitchRow(L("Hình trong hình (tự bật khi thoát app)"), s.pip) { v -> set { it.copy(pip = v) } } }
                item { SwitchRow(L("Nghe nền khi tắt màn hình"), s.backgroundAudio) { v -> set { it.copy(backgroundAudio = v) } } }
                item { SwitchRow(L("Bỏ qua quảng cáo trong video (SponsorBlock)"), s.sponsorBlock) { v -> set { it.copy(sponsorBlock = v) } } }
                item { SwitchRow(L("Ẩn video ngắn từ 60 giây trở xuống"), s.hideUnder60) { v -> set { it.copy(hideUnder60 = v) } } }
            }
            section(L("Tải về")) {
                item {
                    PickerRow(L("Chất lượng tải"), listOf(800 to L("Thấp (≈360p)"), 1200 to L("Vừa (≈480p)"), 2000 to L("Cao (≈720p)"), 4500 to L("Rất cao (≈1080p)")), s.downloadKbps) { v ->
                        set { it.copy(downloadKbps = v) }
                    }
                }
            }
            section(L("Chế độ trẻ em")) {
                item {
                    ListItem(headlineContent = { Text(L("Cài đặt chế độ trẻ em")) }, leadingContent = { Icon(Icons.Default.EscalatorWarning, null) },
                        trailingContent = { Text(if (Kids.cfg.enabled) L("Đang bật") else L("Tắt"), color = MaterialTheme.colorScheme.onSurfaceVariant) },
                        modifier = Modifier.clickable { if (Kids.parentActive || !Kids.hasPin) Router.push(Route.KidsSettings()) else pinFor = PinPurpose.ENTER_SETTINGS })
                }
            }
            section(L("Dữ liệu")) {
                item { ListItem(headlineContent = { Text(L("Xóa lịch sử xem"), color = YtRed) }, modifier = Modifier.clickable { AppStore.replaceHistory(emptyList()) }) }
                item { ListItem(headlineContent = { Text(L("Xóa lịch sử tìm kiếm"), color = YtRed) }, modifier = Modifier.clickable { RecentSearches.clear() }) }
            }
            section(L("Giới thiệu")) {
                item {
                    Column(Modifier.padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        Text(L("Bản Android viết lại bằng Jetpack Compose, dựa trên logic của NXT Retro Tube (tác giả Nguyễn Xuân Thông, GPL-3.0). Dùng cá nhân, học tập."),
                            style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        Text(L("Không có Shorts: mọi danh sách đều đã lọc bỏ Shorts."), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
            }
        }
    }
    if (showLogin) LoginSheet { showLogin = false }
    pinFor?.let { p -> PinDialog(p, onDismiss = { pinFor = null }) { ok -> if (ok) { Kids.unlockParent(); Router.push(Route.KidsSettings()) } } }
}

@Composable
fun ChipsEditor() {
    val chips = AppStore.settings.chips
    fun setChips(c: List<Chip>) = AppStore.updateSettings { it.copy(chips = c) }
    var name by remember { mutableStateOf("") }
    var query by remember { mutableStateOf("") }
    Column(Modifier.fillMaxSize()) {
        BackBar(L("Tab trang chủ"))
        LazyColumn(contentPadding = PaddingValues(bottom = 24.dp + miniInset())) {
            section(L("Các tab từ khóa")) {
                itemsIndexed(chips, key = { _, c -> c.id }) { i, c ->
                    Row(Modifier.padding(horizontal = 12.dp, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            OutlinedTextField(c.name, { v -> setChips(chips.map { if (it.id == c.id) it.copy(name = v) else it }) }, singleLine = true,
                                label = { Text(L("Tên tab")) }, modifier = Modifier.fillMaxWidth())
                            OutlinedTextField(c.query, { v -> setChips(chips.map { if (it.id == c.id) it.copy(query = v) else it }) }, singleLine = true,
                                label = { Text(L("Từ khóa tìm kiếm")) }, modifier = Modifier.fillMaxWidth())
                        }
                        Column {
                            IconButton(enabled = i > 0, onClick = { setChips(chips.toMutableList().apply { add(i - 1, removeAt(i)) }) }) { Icon(Icons.Default.ArrowUpward, L("Lên")) }
                            IconButton(onClick = { setChips(chips.filter { it.id != c.id }) }) { Icon(Icons.Default.Delete, L("Xóa")) }
                            IconButton(enabled = i < chips.lastIndex, onClick = { setChips(chips.toMutableList().apply { add(i + 1, removeAt(i)) }) }) { Icon(Icons.Default.ArrowDownward, L("Xuống")) }
                        }
                    }
                    HorizontalDivider()
                }
            }
            section(L("Thêm tab")) {
                item {
                    Column(Modifier.padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        OutlinedTextField(name, { name = it }, Modifier.fillMaxWidth(), label = { Text(L("Tên tab")) }, singleLine = true)
                        OutlinedTextField(query, { query = it }, Modifier.fillMaxWidth(), label = { Text(L("Từ khóa tìm kiếm")) }, singleLine = true)
                        Button(enabled = name.isNotBlank(), onClick = { setChips(chips + Chip(name = name.trim(), query = query.ifBlank { name }.trim())); name = ""; query = "" }) { Text(L("Thêm")) }
                    }
                }
            }
        }
    }
}

// MARK: - PIN
enum class PinPurpose { ENTER_SETTINGS, SET_NEW, UNLOCK_APP }

@Composable
fun PinDialog(purpose: PinPurpose, onDismiss: () -> Unit, done: (Boolean) -> Unit) {
    val creating = purpose == PinPurpose.SET_NEW
    var pin by remember { mutableStateOf("") }
    var first by remember { mutableStateOf("") }
    var error by remember { mutableStateOf(false) }
    var tick by remember { mutableIntStateOf(0) }
    val shake = remember { Animatable(0f) }
    LaunchedEffect(Unit) { while (true) { delay(1000); tick++ } }
    LaunchedEffect(error) {
        if (!error) return@LaunchedEffect
        repeat(3) { shake.animateTo(10f); shake.animateTo(-10f) }; shake.animateTo(0f)
        delay(200); pin = ""; error = false
    }
    val lockLeft = run { tick; Kids.pinLockRemaining }
    fun finish(ok: Boolean) { onDismiss(); done(ok) }
    fun tap(k: String) {
        if (k == "⌫") { pin = pin.dropLast(1); return }
        if (!creating && lockLeft > 0) return
        if (pin.length >= 4) return
        pin += k
        if (pin.length < 4) return
        if (creating) {
            if (first.isEmpty()) { first = pin; pin = "" }
            else if (first == pin) { Kids.setPin(pin); finish(true) }
            else { error = true; first = "" }
        } else if (Kids.verify(pin)) finish(true) else error = true
    }
    Dialog(onDismissRequest = { if (purpose != PinPurpose.UNLOCK_APP) finish(false) },
        properties = DialogProperties(usePlatformDefaultWidth = false, dismissOnBackPress = purpose != PinPurpose.UNLOCK_APP, dismissOnClickOutside = false)) {
        Surface(Modifier.fillMaxSize()) {
            Column(Modifier.fillMaxSize().padding(24.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(22.dp, Alignment.CenterVertically)) {
                Text(if (creating) (if (first.isEmpty()) L("Đặt mã PIN 4 số cho phụ huynh") else L("Nhập lại mã PIN")) else L("Nhập mã PIN phụ huynh"),
                    style = MaterialTheme.typography.titleMedium)
                Row(Modifier.offset { IntOffset(shake.value.roundToInt(), 0) }, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                    repeat(4) { i -> Box(Modifier.size(16.dp).clip(CircleShape).background(if (i < pin.length) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.outlineVariant)) }
                }
                Text(if (lockLeft > 0 && !creating) "${L("Thử lại sau")} $lockLeft ${L("giây")}" else if (error) L("Sai mã PIN") else " ",
                    color = YtRed, style = MaterialTheme.typography.bodySmall)
                Column(Modifier.widthIn(max = 320.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
                    listOf(listOf("1", "2", "3"), listOf("4", "5", "6"), listOf("7", "8", "9"), listOf("", "0", "⌫")).forEach { row ->
                        Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                            row.forEach { k ->
                                Box(Modifier.weight(1f).aspectRatio(1.3f).clip(CircleShape)
                                    .then(if (k.isEmpty()) Modifier else Modifier.background(MaterialTheme.colorScheme.surfaceVariant).clickable { tap(k) }),
                                    contentAlignment = Alignment.Center) { Text(k, fontSize = 28.sp, fontWeight = FontWeight.Medium) }
                            }
                        }
                    }
                }
                TextButton(onClick = { finish(false) }) { Text(L("Hủy")) }
            }
        }
    }
}

// MARK: - Sign-in
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun LoginSheet(onDismiss: () -> Unit) {
    val ctx = LocalContext.current
    val clip = LocalClipboardManager.current
    LaunchedEffect(Account.signedIn) { if (Account.signedIn) onDismiss() }
    LaunchedEffect(Unit) { if (Account.login is Account.Login.Error || Account.login is Account.Login.Idle) Account.startLogin() }
    ModalBottomSheet(onDismissRequest = { Account.cancelLogin(); onDismiss() }, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)) {
        Column(Modifier.fillMaxWidth().padding(20.dp).padding(bottom = 24.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Text(L("Đăng nhập YouTube"), style = MaterialTheme.typography.titleMedium)
            Icon(Icons.Default.Tv, null, Modifier.size(46.dp), tint = MaterialTheme.colorScheme.tertiary)
            when (val l = Account.login) {
                Account.Login.Idle -> CircularProgressIndicator()
                is Account.Login.Working -> { CircularProgressIndicator(); Text(l.message, color = MaterialTheme.colorScheme.onSurfaceVariant) }
                is Account.Login.Code -> {
                    Text(L("Mở trang bên dưới trên điện thoại hoặc máy tính, rồi nhập mã này:"), textAlign = TextAlign.Center)
                    Text(l.code, fontSize = 32.sp, fontWeight = FontWeight.Bold, fontFamily = FontFamily.Monospace,
                        modifier = Modifier.clip(RoundedCornerShape(12.dp)).background(MaterialTheme.colorScheme.surfaceVariant).padding(horizontal = 18.dp, vertical = 10.dp))
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        OutlinedButton(onClick = { clip.setText(AnnotatedString(l.code)) }) { Icon(Icons.Default.ContentCopy, null); Spacer(Modifier.width(6.dp)); Text(L("Sao chép mã")) }
                        Button(onClick = { runCatching { ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(l.url))) } }) {
                            Icon(Icons.AutoMirrored.Filled.OpenInNew, null); Spacer(Modifier.width(6.dp)); Text(L("Mở trang đăng nhập"))
                        }
                    }
                    Text(l.url, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp); Spacer(Modifier.width(8.dp)); Text(L("Đang chờ bạn xác nhận…"))
                    }
                }
                is Account.Login.Error -> {
                    Icon(Icons.Default.Warning, null)
                    Text(l.message, textAlign = TextAlign.Center, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    Button(onClick = { Account.startLogin() }) { Text(L("Thử lại")) }
                }
            }
            Spacer(Modifier.height(8.dp))
            TextButton(onClick = { Account.cancelLogin(); onDismiss() }) { Text(L("Đóng")) }
        }
    }
}

