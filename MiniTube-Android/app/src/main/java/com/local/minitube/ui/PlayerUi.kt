// SPDX-License-Identifier: GPL-3.0-only
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.
package com.local.minitube.ui

import android.graphics.Color as AColor
import android.view.ViewGroup
import androidx.activity.compose.BackHandler
import androidx.activity.compose.LocalActivity
import androidx.annotation.OptIn
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.spring
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.gestures.drag
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.Chat
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.automirrored.filled.PlaylistAdd
import androidx.compose.material.icons.filled.Bedtime
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.ClosedCaption
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Download
import androidx.compose.material.icons.filled.ExpandLess
import androidx.compose.material.icons.filled.ExpandMore
import androidx.compose.material.icons.filled.Forum
import androidx.compose.material.icons.filled.Fullscreen
import androidx.compose.material.icons.filled.FullscreenExit
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.LockOpen
import androidx.compose.material.icons.filled.Nightlight
import androidx.compose.material.icons.filled.PanTool
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PictureInPictureAlt
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Replay10
import androidx.compose.material.icons.filled.Forward10
import androidx.compose.material.icons.filled.Sensors
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Share
import androidx.compose.material.icons.filled.Speed
import androidx.compose.material.icons.filled.Tune
import androidx.compose.material.icons.filled.Visibility
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material.icons.outlined.ModeComment
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.util.VelocityTracker
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.lerp
import androidx.compose.ui.unit.max
import androidx.compose.ui.unit.min
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.media3.common.util.UnstableApi
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.PlayerView
import com.local.minitube.core.AppStore
import com.local.minitube.core.ChannelItem
import com.local.minitube.core.Downloads
import com.local.minitube.core.Kids
import com.local.minitube.core.L
import com.local.minitube.core.VideoItem
import com.local.minitube.core.formatDuration
import com.local.minitube.core.rateLabel
import com.local.minitube.player.PlayerModel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlin.math.abs
import kotlin.math.roundToInt

private val MiniH = 64.dp
private val rates = listOf(0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0)

// MARK: - video surface (Media3 PlayerView without its own controller; renders subtitles too)
@OptIn(UnstableApi::class)
@Composable
fun VideoSurface(modifier: Modifier = Modifier, reattachAfterPip: Boolean = false) {
    AndroidView(
        factory = { ctx ->
            PlayerView(ctx).apply {
                layoutParams = ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
                useController = false
                resizeMode = AspectRatioFrameLayout.RESIZE_MODE_FIT
                setShutterBackgroundColor(AColor.BLACK)
                setBackgroundColor(AColor.BLACK)
                setKeepContentOnPlayerReset(true)
                player = PlayerModel.player
            }
        },
        // the PiP window draws on its own PlayerView: take the video surface back once PiP ends
        update = { v -> if (reattachAfterPip && !PlayerModel.pip) { v.player = null; v.player = PlayerModel.player } },
        onRelease = { it.player = null },
        modifier = modifier.background(Color.Black),
    )
}

/** what is drawn while the activity is in picture-in-picture */
@Composable
fun PipContent() { Box(Modifier.fillMaxSize().background(Color.Black)) { VideoSurface(Modifier.fillMaxSize()) } }

// MARK: - YouTube-style expandable player (drag down = mini, drag up = full)
@Composable
fun ExpandablePlayer(tabBarHeight: Dp) {
    val video = PlayerModel.video ?: return
    val activity = LocalActivity.current
    val scope = rememberCoroutineScope()
    val density = LocalDensity.current
    val anim = remember { Animatable(if (PlayerModel.presented) 0f else 1f) }
    LaunchedEffect(PlayerModel.presented) { anim.animateTo(if (PlayerModel.presented) 0f else 1f, spring(dampingRatio = 0.9f, stiffness = Spring.StiffnessMediumLow)) }
    var dragX by remember { mutableFloatStateOf(0f) }

    fun minimize() {
        if (PlayerModel.locked) return
        PlayerModel.setFullscreen(false)
        PlayerModel.presented = false
        scope.launch { anim.animateTo(1f) }
    }
    fun expand() {
        if (PlayerModel.locked) return
        PlayerModel.presented = true
        dragX = 0f
        scope.launch { anim.animateTo(0f) }
    }
    fun close() { dragX = 0f; PlayerModel.stop() }

    BoxWithConstraints(Modifier.fillMaxSize()) {
        val W = maxWidth; val H = maxHeight
        val statusTop = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
        val cutout = WindowInsets.displayCutout.asPaddingValues()
        val tablet = PlayerModel.isTablet
        val landscape = W > H
        val isFull = if (tablet) PlayerModel.tabletFull else landscape
        val expanded = PlayerModel.presented
        val p = anim.value
        val full = isFull && expanded && p < 0.01f
        val top = if (landscape && !tablet) 0.dp else statusTop
        val wide = tablet && landscape && W >= 900.dp
        val expW = if (wide) W * 0.64f else W
        val travel = max(1.dp, H - MiniH - tabBarHeight)
        val travelPx = with(density) { travel.toPx() }
        val chatW = if (full && PlayerModel.chatOpen && PlayerModel.chatToken != null) (W * 0.34f).coerceIn(260.dp, 360.dp) else 0.dp
        val surfW = if (full) W - chatW else lerp(expW, MiniH * 16f / 9f, p)
        val surfH = if (full) H else surfW * 9f / 16f
        val surfY = if (full) 0.dp else lerp(top, 0.dp, p)
        val containerY = travel * p
        val containerH = max(MiniH, H - containerY - tabBarHeight * p)
        val topPad = if (full) max(14.dp, statusTop + 8.dp) else 14.dp
        val sidePad = if (full) max(14.dp, max(cutout.calculateLeftPadding(androidx.compose.ui.unit.LayoutDirection.Ltr), cutout.calculateRightPadding(androidx.compose.ui.unit.LayoutDirection.Ltr)) + 8.dp) else 14.dp

        // system bars: hidden in fullscreen; light icons over the black video area while expanded
        val dark = isDark()
        SideEffect {
            val w = activity?.window ?: return@SideEffect
            val c = WindowCompat.getInsetsController(w, w.decorView)
            if (full) { c.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE; c.hide(WindowInsetsCompat.Type.systemBars()) }
            else c.show(WindowInsetsCompat.Type.systemBars())
            c.isAppearanceLightStatusBars = !(expanded && p < 0.5f) && !dark
        }

        BackHandler(enabled = expanded) {
            when {
                PlayerModel.locked -> {}
                isFull -> PlayerModel.setFullscreen(false)
                else -> minimize()
            }
        }

        val miniGestures = Modifier
            .pointerInput(travelPx) {
                var tx = 0f; var ty = 0f
                detectDragGestures(
                    onDragStart = { tx = 0f; ty = 0f },
                    onDrag = { ch, d ->
                        ch.consume(); tx += d.x; ty += d.y
                        if (abs(tx) > abs(ty)) dragX = tx
                        else { dragX = 0f; scope.launch { anim.snapTo((1f + minOf(0f, ty) / travelPx).coerceIn(0f, 1f)) } }
                    },
                    onDragEnd = {
                        val th = with(density) { 50.dp.toPx() }; val tw = with(density) { 110.dp.toPx() }
                        when {
                            ty < -th && abs(ty) > abs(tx) -> expand()
                            abs(tx) > tw -> close()
                            else -> { dragX = 0f; scope.launch { anim.animateTo(1f) } }
                        }
                    },
                    onDragCancel = { dragX = 0f; scope.launch { anim.animateTo(1f) } },
                )
            }
            .pointerInput(Unit) { detectTapGestures { expand() } }

        val expandedDrag = Modifier.pointerInput(full, travelPx, isFull) {
            var total = 0f
            val tracker = VelocityTracker()
            detectVerticalDragGestures(
                onDragStart = { total = 0f; tracker.resetTracking() },
                onVerticalDrag = { ch, dy ->
                    total += dy
                    tracker.addPosition(ch.uptimeMillis, Offset(0f, total))
                    // fullscreen: no visual drag, the swipe only decides on release
                    if (!isFull) scope.launch { anim.snapTo((maxOf(0f, total) / travelPx).coerceIn(0f, 1f)) }
                },
                onDragEnd = {
                    val vy = tracker.calculateVelocity().y
                    val up = total < 60.dp.toPx() * -1 || vy < -1500f
                    val down = total > 110.dp.toPx() || vy > 1800f
                    when {
                        isFull -> if (down) PlayerModel.setFullscreen(false)        // swipe down leaves fullscreen first
                        up -> { scope.launch { anim.animateTo(0f) }; PlayerModel.setFullscreen(true) }
                        down -> minimize()
                        else -> scope.launch { anim.animateTo(0f) }
                    }
                },
            )
        }

        Box(
            Modifier
                .offset { IntOffset(if (expanded) 0 else dragX.roundToInt(), containerY.roundToPx()) }
                .size(W, containerH)
                .then(if (p > 0.5f) Modifier.shadow(6.dp) else Modifier)
                .background(MaterialTheme.colorScheme.background)
                .clipToBounds()
                .then(if (!expanded && !PlayerModel.locked) miniGestures else Modifier),
        ) {
            Box(Modifier.size(expW, surfY).background(Color.Black).alpha(1f - p))

            // video + controls
            Box(Modifier.offset(y = surfY).size(surfW, surfH).clipToBounds().background(Color.Black)
                .then(if (expanded && !PlayerModel.locked) expandedDrag else Modifier)) {
                VideoSurface(Modifier.fillMaxSize(), reattachAfterPip = true)
                StateOverlay(onMinimize = ::minimize)
                if (!PlayerModel.locked && p < 0.05f && PlayerModel.state == PlayerModel.State.Ready) {
                    PlayerControls(full = isFull && expanded, onMinimize = ::minimize, topPad = topPad, sidePad = sidePad)
                }
                if (PlayerModel.locked) UnlockButton(topPad, sidePad)
                if (Kids.eyeBreak && p < 0.5f) EyeBreakView()
                PlayerModel.toast?.let { t ->
                    if (p < 0.5f) Text(t, color = Color.White, style = MaterialTheme.typography.bodySmall,
                        modifier = Modifier.align(Alignment.BottomCenter).padding(bottom = 56.dp).clip(CircleShape).background(Color.Black.copy(alpha = 0.75f)).padding(horizontal = 12.dp, vertical = 6.dp))
                }
            }

            // below-video details (fade out while collapsing)
            if (!full) {
                val detailsAlpha = (1f - p * 3f).coerceAtLeast(0f)
                if (detailsAlpha > 0f) {
                    Box(Modifier.offset(y = surfY + surfH).size(expW, max(0.dp, H - top - expW * 9f / 16f)).alpha(detailsAlpha)) {
                        PlayerDetails(video, showRelated = !wide)
                    }
                    if (wide) Box(Modifier.offset(x = expW, y = top).size(W - expW, max(0.dp, H - top)).alpha(detailsAlpha)) { RelatedColumn() }
                }
            }

            if (chatW > 0.dp) PlayerModel.chatToken?.let { t -> LiveChatPanel(t, Modifier.offset(x = W - chatW).size(chatW, H)) }

            // mini bar content
            if (p > 0.4f) {
                MiniRow(Modifier.offset(x = surfW + 10.dp).size(max(0.dp, W - surfW - 18.dp), MiniH).alpha(((p - 0.5f) / 0.5f).coerceIn(0f, 1f)), onClose = ::close)
            }
        }
    }
}

@Composable
private fun MiniRow(modifier: Modifier, onClose: () -> Unit) {
    Row(modifier, verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(PlayerModel.info?.title?.ifEmpty { null } ?: PlayerModel.video?.title ?: "", style = MaterialTheme.typography.bodySmall, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(PlayerModel.video?.channel ?: "", style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1)
        }
        IconButton(onClick = { PlayerModel.togglePlay() }) { Icon(if (PlayerModel.isPlaying) Icons.Default.Pause else Icons.Default.PlayArrow, null) }
        IconButton(onClick = onClose) { Icon(Icons.Default.Close, L("Đóng")) }
    }
}

/** The only control that stays active while the player is locked; transparent so it does not distract. */
@Composable
private fun UnlockButton(topPad: Dp, sidePad: Dp) {
    Box(Modifier.fillMaxSize().padding(top = topPad + 54.dp, end = sidePad), contentAlignment = Alignment.TopEnd) {
        IconButton(onClick = { PlayerModel.lockControls(false) }) { Icon(Icons.Default.Lock, L("Mở khóa"), tint = Color.White.copy(alpha = 0.22f)) }
    }
}

@Composable
private fun StateOverlay(onMinimize: () -> Unit) {
    when (val s = PlayerModel.state) {
        PlayerModel.State.Idle, PlayerModel.State.Loading -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = Color.White) }
        PlayerModel.State.Ready -> {}
        is PlayerModel.State.Failed -> Message(Icons.Default.Warning, s.message, retry = true, onMinimize)
        is PlayerModel.State.Blocked -> Message(Icons.Default.PanTool, s.message, retry = false, onMinimize)
        PlayerModel.State.Locked -> Message(Icons.Default.Nightlight, L("Đã hết giờ xem hôm nay"), retry = false, onMinimize)
    }
}

@Composable
private fun Message(icon: ImageVector, text: String, retry: Boolean, onMinimize: () -> Unit) {
    Box(Modifier.fillMaxSize().background(Color.Black)) {
        Column(Modifier.align(Alignment.Center).padding(16.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Icon(icon, null, Modifier.size(36.dp), tint = Color.White)
            Text(text, color = Color.White, style = MaterialTheme.typography.bodySmall, textAlign = TextAlign.Center)
            if (retry) PlayerModel.video?.let { v -> Button(onClick = { PlayerModel.play(v) }) { Text(L("Thử lại")) } }
        }
        IconButton(onClick = onMinimize, Modifier.align(Alignment.TopStart).padding(4.dp)) { Icon(Icons.Default.KeyboardArrowDown, null, tint = Color.White) }
    }
}

// MARK: - slim seek bar (thin track, small thumb that grows while dragging)
@Composable
private fun SeekBar(value: Double, range: ClosedFloatingPointRange<Double>, onChange: (Double) -> Unit, onEnd: (Double) -> Unit, modifier: Modifier = Modifier) {
    var dragging by remember { mutableStateOf(false) }
    var last by remember { mutableDoubleStateOf(0.0) }
    val span = maxOf(0.001, range.endInclusive - range.start)
    val frac = ((value - range.start) / span).toFloat().coerceIn(0f, 1f)
    Canvas(modifier.height(28.dp).pointerInput(range) {
        awaitEachGesture {
            val down = awaitFirstDown()
            fun upd(x: Float) { last = range.start + span * (x / size.width).coerceIn(0f, 1f); onChange(last) }
            dragging = true; upd(down.position.x); down.consume()
            drag(down.id) { c -> upd(c.position.x); c.consume() }
            dragging = false; onEnd(last)
        }
    }) {
        val h = (if (dragging) 5.dp else 3.dp).toPx(); val d = (if (dragging) 15.dp else 10.dp).toPx()
        val cy = size.height / 2
        drawRoundRect(Color.White.copy(alpha = 0.3f), Offset(0f, cy - h / 2), Size(size.width, h), CornerRadius(h / 2))
        drawRoundRect(YtRed, Offset(0f, cy - h / 2), Size(size.width * frac, h), CornerRadius(h / 2))
        drawCircle(YtRed, d / 2, Offset(size.width * frac, cy))
    }
}

// MARK: - controls drawn on top of the video
@Composable
private fun PlayerControls(full: Boolean, onMinimize: () -> Unit, topPad: Dp, sidePad: Dp) {
    var visible by remember { mutableStateOf(true) }
    var scrubbing by remember { mutableStateOf(false) }
    var scrub by remember { mutableDoubleStateOf(0.0) }
    var poke by remember { mutableIntStateOf(0) }
    var gear by remember { mutableStateOf(false) }
    var dialog by remember { mutableStateOf<String?>(null) }
    val info = PlayerModel.info
    val duration = (info?.duration ?: PlayerModel.video?.duration ?: 0).toDouble()
    val live = info?.live ?: false
    val canSeek = !live || PlayerModel.liveRange != null
    LaunchedEffect(visible, PlayerModel.isPlaying, poke, scrubbing, gear) {
        if (visible && PlayerModel.isPlaying && !scrubbing && !gear) { delay(3500); visible = false }
    }
    fun show() { visible = true; poke++ }

    Box(Modifier.fillMaxSize()) {
        // tap zones: single tap toggles controls, double tap skips 10 s
        Row(Modifier.fillMaxSize()) {
            listOf(-10.0, 10.0).forEach { d ->
                Box(Modifier.weight(1f).fillMaxSize().pointerInput(d) {
                    detectTapGestures(onTap = { visible = !visible; if (visible) poke++ }, onDoubleTap = { PlayerModel.skip(d); show() })
                })
            }
        }
        if (PlayerModel.buffering) CircularProgressIndicator(Modifier.align(Alignment.Center).size(44.dp), color = Color.White)
        AnimatedVisibility(visible || !PlayerModel.isPlaying, enter = fadeIn(), exit = fadeOut()) {
            Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.35f))) {
                // top bar
                Row(Modifier.fillMaxWidth().padding(top = topPad - 8.dp, start = sidePad - 8.dp, end = sidePad - 8.dp)) {
                    IconButton(onClick = onMinimize) { Icon(Icons.Default.KeyboardArrowDown, null, tint = Color.White) }
                    Spacer(Modifier.weight(1f))
                    Column(horizontalAlignment = Alignment.End) {
                        Row {
                            if (full && PlayerModel.chatToken != null) IconButton(onClick = { PlayerModel.chatOpen = !PlayerModel.chatOpen; show() }) {
                                Icon(Icons.AutoMirrored.Filled.Chat, L("Chat trực tiếp"), tint = Color.White)
                            }
                            if (AppStore.settings.pip) IconButton(onClick = { PlayerModel.togglePiP() }) { Icon(Icons.Default.PictureInPictureAlt, L("Hình trong hình"), tint = Color.White) }
                            Box {
                                IconButton(onClick = { gear = true }) { Icon(Icons.Default.Settings, null, tint = Color.White) }
                                DropdownMenu(gear, { gear = false }) {
                                    DropdownMenuItem(text = { Text(L("Chất lượng")) }, leadingIcon = { Icon(Icons.Default.Tune, null) }, onClick = { gear = false; dialog = "q" })
                                    DropdownMenuItem(text = { Text(L("Tốc độ")) }, leadingIcon = { Icon(Icons.Default.Speed, null) }, onClick = { gear = false; dialog = "r" })
                                    if (PlayerModel.subs.isNotEmpty()) DropdownMenuItem(text = { Text(L("Phụ đề")) }, leadingIcon = { Icon(Icons.Default.ClosedCaption, null) }, onClick = { gear = false; dialog = "s" })
                                }
                            }
                        }
                        // lock sits directly under the trailing toolbar row
                        IconButton(onClick = { PlayerModel.lockControls(true); visible = false }) { Icon(Icons.Default.LockOpen, L("Khóa điều khiển"), tint = Color.White) }
                    }
                }
                // center
                if (canSeek) Row(Modifier.align(Alignment.Center), horizontalArrangement = Arrangement.spacedBy(34.dp), verticalAlignment = Alignment.CenterVertically) {
                    IconButton(onClick = { PlayerModel.skip(-10.0); show() }) { Icon(Icons.Default.Replay10, null, Modifier.size(30.dp), tint = Color.White) }
                    IconButton(onClick = { PlayerModel.togglePlay(); show() }, Modifier.size(56.dp)) {
                        Icon(if (PlayerModel.isPlaying) Icons.Default.Pause else Icons.Default.PlayArrow, null, Modifier.size(44.dp), tint = Color.White)
                    }
                    IconButton(onClick = { PlayerModel.skip(10.0); show() }) { Icon(Icons.Default.Forward10, null, Modifier.size(30.dp), tint = Color.White) }
                }
                // bottom
                Column(Modifier.align(Alignment.BottomCenter).fillMaxWidth().padding(horizontal = sidePad, vertical = 4.dp)) {
                    val r = PlayerModel.liveRange
                    val mono = MaterialTheme.typography.labelSmall.copy(fontFamily = FontFamily.Monospace, color = Color.White)
                    if (!live && duration > 0) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text(formatDuration((if (scrubbing) scrub else PlayerModel.current).toInt()), style = mono)
                        SeekBar(if (scrubbing) scrub else minOf(PlayerModel.current, duration), 0.0..duration,
                            onChange = { scrubbing = true; scrub = it }, onEnd = { PlayerModel.seek(it); scrubbing = false; show() }, modifier = Modifier.weight(1f))
                        Text(formatDuration(duration.toInt()), style = mono)
                    } else if (live && r != null) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        val behind = if (scrubbing) maxOf(0.0, r.endInclusive - scrub) else PlayerModel.behindLive
                        SeekBar(if (scrubbing) scrub else PlayerModel.current.coerceIn(r.start, r.endInclusive), r,
                            onChange = { scrubbing = true; scrub = it }, onEnd = { PlayerModel.seek(it); scrubbing = false; show() }, modifier = Modifier.weight(1f))
                        Text(if (behind > 10) "-" + formatDuration(behind.toInt()) else "", style = mono)
                        LiveLabel(Modifier.clickable { PlayerModel.goLive(); show() }, behind > 10)
                    } else if (live) LiveLabel()
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                        IconButton(onClick = { PlayerModel.toggleFullscreen() }) { Icon(if (full) Icons.Default.FullscreenExit else Icons.Default.Fullscreen, L("Toàn màn hình"), tint = Color.White) }
                    }
                }
            }
        }
    }
    when (dialog) {
        "q" -> ChoiceDialog(L("Chất lượng"), listOf(0 to L("Tự động")) + PlayerModel.heights.map { it to "${it}p" }, PlayerModel.quality, { dialog = null }) { PlayerModel.chooseQuality(it) }
        "r" -> ChoiceDialog(L("Tốc độ"), rates.map { it to if (it == 1.0) L("Bình thường") else rateLabel(it) }, PlayerModel.rate, { dialog = null }) { PlayerModel.changeRate(it) }
        "s" -> ChoiceDialog(L("Phụ đề"), listOf("off" to L("Tắt")) + PlayerModel.subs.map { it.id to it.name }, PlayerModel.subId, { dialog = null }) { PlayerModel.selectSub(it) }
    }
}

@Composable
private fun LiveLabel(modifier: Modifier = Modifier, dim: Boolean = false) {
    Row(modifier, verticalAlignment = Alignment.CenterVertically) {
        Icon(Icons.Default.Sensors, null, Modifier.size(16.dp), tint = if (dim) Color.White else YtRed); Spacer(Modifier.width(4.dp))
        Text(L("TRỰC TIẾP"), color = if (dim) Color.White else YtRed, fontWeight = FontWeight.Bold, fontSize = 12.sp)
    }
}

// MARK: - everything under the video
@Composable
private fun PlayerDetails(v: VideoItem, showRelated: Boolean) {
    val ctx = LocalContext.current
    val locked = PlayerModel.locked
    val info = PlayerModel.info
    var showDesc by remember(v.id) { mutableStateOf(false) }
    var showChapters by remember(v.id) { mutableStateOf(false) }
    var comments by remember { mutableStateOf(false) }
    var chat by remember { mutableStateOf(false) }
    var picker by remember { mutableStateOf(false) }
    var dialog by remember { mutableStateOf<String?>(null) }
    val clickOk = !locked

    LazyColumn(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background), userScrollEnabled = !locked,
        contentPadding = PaddingValues(start = 12.dp, end = 12.dp, top = 10.dp, bottom = 40.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        item {
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(info?.title?.ifEmpty { null } ?: v.title, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
                val sub = listOf(v.viewsText, v.publishedText).filter { it.isNotEmpty() }.joinToString(" · ")
                if (sub.isNotEmpty()) Text(sub, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
        item {
            val id = v.channelId.ifEmpty { info?.channelId ?: "" }
            val name = v.channel.ifEmpty { info?.channel ?: "" }
            if (id.isNotEmpty()) {
                val ch = ChannelItem(id = id, name = name, avatar = AppStore.subs.firstOrNull { it.id == id }?.avatar)
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Row(Modifier.weight(1f).clickable(enabled = clickOk) { PlayerModel.presented = false; Router.push(Route.Channel(ch)) }, verticalAlignment = Alignment.CenterVertically) {
                        Avatar(ch.avatar, name, 36.dp); Spacer(Modifier.width(10.dp))
                        Text(name, style = MaterialTheme.typography.titleSmall, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                    if (clickOk) SubscribeButton(ch, small = true)
                }
            }
        }
        item {
            LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                // always available, even while locked: the visible lock/unlock control under the video
                item { ActionChip(if (locked) Icons.Default.LockOpen else Icons.Default.Lock, if (locked) L("Mở khóa") else L("Khóa điều khiển")) { PlayerModel.lockControls(!locked) } }
                if (AppStore.settings.pip) item { ActionChip(Icons.Default.PictureInPictureAlt, L("Hình trong hình"), clickOk) { PlayerModel.togglePiP() } }
                item { ActionChip(Icons.Default.Tune, if (PlayerModel.quality == 0) L("Tự động") else "${PlayerModel.quality}p", clickOk && PlayerModel.heights.isNotEmpty()) { dialog = "q" } }
                item { ActionChip(Icons.Default.Speed, rateLabel(PlayerModel.rate), clickOk) { dialog = "r" } }
                item {
                    ActionChip(Icons.Default.ClosedCaption, if (PlayerModel.subId == "off") L("Phụ đề") else PlayerModel.subs.firstOrNull { it.id == PlayerModel.subId }?.name ?: L("Phụ đề"),
                        clickOk && PlayerModel.subs.isNotEmpty()) { dialog = "s" }
                }
                item { ActionChip(Icons.AutoMirrored.Filled.PlaylistAdd, L("Lưu"), clickOk) { picker = true } }
                if (!v.live) item {
                    val done = Downloads.isDownloaded(v.id)
                    ActionChip(if (done) Icons.Default.CheckCircle else Icons.Default.Download,
                        if (done) L("Đã tải") else Downloads.progress[v.id]?.let { "${(it * 100).toInt()}%" } ?: L("Tải về"), clickOk) { if (!done) startDownload(v) }
                }
                item { ActionChip(Icons.Default.Bedtime, if (PlayerModel.sleepAt == null) L("Hẹn giờ") else L("Đang hẹn"), clickOk) { dialog = "sleep" } }
                item { ActionChip(Icons.Default.Share, L("Chia sẻ"), clickOk) { share(ctx, v.shareURL) } }
            }
        }
        if (!Kids.cfg.enabled) {
            if (PlayerModel.chatToken != null) item { RowButton(Icons.Default.Forum, L("Chat trực tiếp"), clickOk, YtRed) { chat = true } }
            item { RowButton(Icons.Outlined.ModeComment, L("Bình luận"), clickOk) { comments = true } }
        }
        info?.chapters?.takeIf { it.isNotEmpty() }?.let { ch ->
            item { Disclosure("${L("Chương")} (${ch.size})", showChapters, clickOk) { showChapters = !showChapters } }
            if (showChapters) items(ch, key = { "c" + it.start }) { c ->
                val cur = PlayerModel.currentChapter() == c
                Row(Modifier.fillMaxWidth().clickable(enabled = clickOk) { PlayerModel.seek(c.start) }.padding(vertical = 4.dp)) {
                    Text(formatDuration(c.start.toInt()), color = MaterialTheme.colorScheme.tertiary, style = MaterialTheme.typography.labelSmall.copy(fontFamily = FontFamily.Monospace), modifier = Modifier.width(56.dp))
                    Text(c.title, style = MaterialTheme.typography.bodySmall, color = if (cur) MaterialTheme.colorScheme.tertiary else MaterialTheme.colorScheme.onSurface)
                }
            }
        }
        info?.description?.takeIf { it.isNotEmpty() }?.let { d ->
            item { Disclosure(L("Mô tả"), showDesc, clickOk) { showDesc = !showDesc } }
            if (showDesc) item { SelectionContainer { Text(d, style = MaterialTheme.typography.bodySmall) } }
        }
        item {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(L("Tự phát video tiếp theo"), Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium)
                Switch(AppStore.settings.autoplay, { on -> AppStore.updateSettings { it.copy(autoplay = on) } }, enabled = clickOk)
            }
        }
        if (showRelated && PlayerModel.related.isNotEmpty()) {
            item { Text(L("Tiếp theo"), style = MaterialTheme.typography.titleMedium, modifier = Modifier.padding(top = 4.dp)) }
            items(PlayerModel.related, key = { "r" + it.id }) { r -> Box(Modifier.then(if (locked) Modifier.alpha(0.6f) else Modifier)) { VideoRow(r, onTap = { if (clickOk) PlayerModel.open(r) }) } }
        }
    }
    if (comments) CommentsSheet(v.id) { comments = false }
    if (chat) PlayerModel.chatToken?.let { LiveChatSheet(it) { chat = false } }
    if (picker) PlaylistPicker(v) { picker = false }
    when (dialog) {
        "q" -> ChoiceDialog(L("Chất lượng"), listOf(0 to L("Tự động")) + PlayerModel.heights.map { it to "${it}p" }, PlayerModel.quality, { dialog = null }) { PlayerModel.chooseQuality(it) }
        "r" -> ChoiceDialog(L("Tốc độ"), rates.map { it to if (it == 1.0) L("Bình thường") else rateLabel(it) }, PlayerModel.rate, { dialog = null }) { PlayerModel.changeRate(it) }
        "s" -> ChoiceDialog(L("Phụ đề"), listOf("off" to L("Tắt")) + PlayerModel.subs.map { it.id to it.name }, PlayerModel.subId, { dialog = null }) { PlayerModel.selectSub(it) }
        "sleep" -> ChoiceDialog(L("Hẹn giờ"), listOf<Pair<Int?, String>>(null to L("Tắt hẹn giờ")) + listOf(10, 20, 30, 45, 60).map { it to "$it ${L("phút")}" },
            null as Int?, { dialog = null }) { PlayerModel.setSleep(it) }
    }
}

@Composable
private fun ActionChip(icon: ImageVector, text: String, enabled: Boolean = true, onClick: () -> Unit) {
    Row(Modifier.clip(CircleShape).background(MaterialTheme.colorScheme.surfaceVariant).clickable(enabled = enabled, onClick = onClick)
        .alpha(if (enabled) 1f else 0.4f).padding(horizontal = 12.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, null, Modifier.size(18.dp)); Spacer(Modifier.width(6.dp)); Text(text, style = MaterialTheme.typography.labelLarge, maxLines = 1)
    }
}

@Composable
private fun RowButton(icon: ImageVector, text: String, enabled: Boolean, tint: Color? = null, onClick: () -> Unit) {
    Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(MaterialTheme.colorScheme.surfaceVariant).clickable(enabled = enabled, onClick = onClick).padding(12.dp),
        verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, null, tint = tint ?: MaterialTheme.colorScheme.onSurface); Spacer(Modifier.width(10.dp))
        Text(text, style = MaterialTheme.typography.titleSmall, modifier = Modifier.weight(1f))
        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
private fun Disclosure(title: String, open: Boolean, enabled: Boolean, onToggle: () -> Unit) {
    Column {
        Row(Modifier.fillMaxWidth().clickable(enabled = enabled, onClick = onToggle).padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(title, Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge)
            Icon(if (open) Icons.Default.ExpandLess else Icons.Default.ExpandMore, null, tint = MaterialTheme.colorScheme.tertiary)
        }
        HorizontalDivider()
    }
}

/** right-hand "Tiếp theo" column of the tablet landscape layout */
@Composable
private fun RelatedColumn() {
    LazyColumn(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background), contentPadding = PaddingValues(12.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        item { Text(L("Tiếp theo"), style = MaterialTheme.typography.titleMedium) }
        items(PlayerModel.related, key = { it.id }) { VideoRow(it) }
    }
}

@Composable
private fun EyeBreakView() {
    var left by remember { mutableIntStateOf(20) }
    LaunchedEffect(Unit) { while (left > 0) { delay(1000); left-- } }
    Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.92f)).pointerInput(Unit) { detectTapGestures { } }, contentAlignment = Alignment.Center) {
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Icon(Icons.Default.Visibility, null, Modifier.size(36.dp), tint = Color.White)
            Text(L("Nghỉ mắt một chút nhé!"), color = Color.White, style = MaterialTheme.typography.titleMedium)
            Text(L("Nhìn ra xa trong 20 giây"), color = Color.White, style = MaterialTheme.typography.bodySmall)
            Text("$left", color = Color.White, fontSize = 32.sp, fontWeight = FontWeight.Bold)
            Button(enabled = left == 0, onClick = { Kids.endBreak(); PlayerModel.resume() }) { Text(L("Tiếp tục xem")) }
        }
    }
}
