// SPDX-License-Identifier: GPL-3.0-only
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.
package com.local.minitube.player

import android.app.Activity
import android.app.PictureInPictureParams
import android.content.Context
import android.content.pm.ActivityInfo
import android.content.res.Configuration
import android.net.Uri
import android.os.Build
import android.util.Rational
import androidx.annotation.OptIn
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.Timeline
import androidx.media3.common.TrackSelectionOverride
import androidx.media3.common.Tracks
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.okhttp.OkHttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.hls.HlsMediaSource
import androidx.media3.exoplayer.source.MediaSource
import androidx.media3.exoplayer.source.MergingMediaSource
import androidx.media3.exoplayer.source.ProgressiveMediaSource
import com.local.minitube.core.AppStore
import com.local.minitube.core.ChannelItem
import com.local.minitube.core.Chapter
import com.local.minitube.core.Ctx
import com.local.minitube.core.Downloads
import com.local.minitube.core.Http
import com.local.minitube.core.InnerTube
import com.local.minitube.core.Kids
import com.local.minitube.core.L
import com.local.minitube.core.LiveChatModel
import com.local.minitube.core.PlayInfo
import com.local.minitube.core.SponsorBlock
import com.local.minitube.core.SponsorSegment
import com.local.minitube.core.VideoItem
import com.local.minitube.core.liveChatStart
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.lang.ref.WeakReference
import java.util.Locale
import kotlin.math.max
import kotlin.math.min

data class SubOption(val id: String, val name: String, val lang: String)

@OptIn(UnstableApi::class)
object PlayerModel {
    sealed interface State {
        data object Idle : State
        data object Loading : State
        data object Ready : State
        data class Failed(val message: String) : State
        data class Blocked(val message: String) : State
        data object Locked : State
    }

    lateinit var player: ExoPlayer; private set

    private var _video = mutableStateOf<VideoItem?>(null)
    var video: VideoItem?
        get() = _video.value
        private set(v) { val changed = (_video.value == null) != (v == null); _video.value = v; if (changed) updateOrientationLock() }
    var info by mutableStateOf<PlayInfo?>(null); private set
    var state by mutableStateOf<State>(State.Idle); private set
    var heights by mutableStateOf(listOf<Int>()); private set
    var quality by mutableIntStateOf(0); private set           // 0 = auto
    var subs by mutableStateOf(listOf<SubOption>()); private set
    var subId by mutableStateOf("off"); private set
    var rate by mutableDoubleStateOf(1.0); private set
    var current by mutableDoubleStateOf(0.0); private set
    /** seekable (DVR) window of a live stream, in player time; null when not live or no window */
    var liveRange by mutableStateOf<ClosedFloatingPointRange<Double>?>(null); private set
    /** tablets: video fills the screen without rotating the device */
    var tabletFull by mutableStateOf(false); private set
    /** live chat (read-only): token is set when the current video is a live stream that has chat */
    var chatToken by mutableStateOf<String?>(null); private set
    var chatOpen by mutableStateOf(false)
    val chat = LiveChatModel()
    var related by mutableStateOf(listOf<VideoItem>()); private set
    var toast by mutableStateOf<String?>(null); private set
    var sleepAt by mutableStateOf<Long?>(null); private set
    var pip by mutableStateOf(false)
    var ended by mutableStateOf(false); private set
    /** Controls are locked: gestures, rotation/fullscreen and the bottom bar are ignored; only "unlock" works. */
    var locked by mutableStateOf(false); private set
    private var _presented = mutableStateOf(false)
    var presented: Boolean
        get() = _presented.value
        set(v) { if (v != _presented.value) { _presented.value = v; forcedOrientation = null; updateOrientationLock() } }
    var isPlaying by mutableStateOf(false); private set
    var buffering by mutableStateOf(false); private set
    var channelSheet by mutableStateOf<ChannelItem?>(null)

    private var activity: WeakReference<Activity>? = null
    private var forcedOrientation: Int? = null
    private var sponsor = listOf<SponsorSegment>()
    private var loadJob: Job? = null
    private var ticks = 0
    private var subsApplied = false

    fun init(ctx: Context) {
        player = ExoPlayer.Builder(ctx)
            .setAudioAttributes(AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MOVIE).build(), true)
            .setHandleAudioBecomingNoisy(true)
            .setSeekBackIncrementMs(10_000).setSeekForwardIncrementMs(10_000)
            .build()
        player.addListener(object : Player.Listener {
            override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) { refreshPlaying() }
            override fun onPlaybackStateChanged(s: Int) {
                refreshPlaying()
                if (s == Player.STATE_ENDED) finished()
            }
            override fun onTracksChanged(tracks: Tracks) { updateTracks(tracks) }
            override fun onPlayerError(error: PlaybackException) {
                if (video != null) state = State.Failed(L("Không phát được video") + " (${error.errorCodeName})")
            }
        })
        rate = AppStore.settings.rate
        Ctx.scope.launch { while (true) { delay(1000); if (video != null) tick() } }
    }

    private fun refreshPlaying() {
        val s = player.playbackState
        isPlaying = player.playWhenReady && s != Player.STATE_ENDED && s != Player.STATE_IDLE
        buffering = player.playWhenReady && s == Player.STATE_BUFFERING
    }

    fun attach(a: Activity) { activity = WeakReference(a); updateOrientationLock() }
    fun detach(a: Activity) { if (activity?.get() === a) activity = null }

    // MARK: loading
    fun open(v: VideoItem) { presented = true; play(v) }

    fun play(v: VideoItem) {
        loadJob?.cancel()
        saveProgress()
        ended = false
        channelSheet = null
        video = v; info = null; heights = emptyList(); subs = emptyList(); subId = "off"; related = emptyList(); sponsor = emptyList()
        current = 0.0; liveRange = null; subsApplied = false; quality = 0
        chat.reset(); chatToken = null; chatOpen = false
        player.stop(); player.clearMediaItems()
        blockReason(v)?.let { state = it; return }
        state = State.Loading
        AppStore.touchHistory(v); Kids.noteWatched(v)
        var resumeAt = AppStore.position(v.id)
        if (resumeAt == 0.0 && v.watchedPct > 3 && v.watchedPct < 97 && v.duration > 0) resumeAt = v.duration * v.watchedPct / 100 - 3
        val offline = Downloads.offline(v.id)
        loadJob = Ctx.scope.launch {
            val rel = async { runCatching { InnerTube.related(v.id) }.getOrNull() }
            try {
                val meta: PlayInfo
                val source: MediaSource
                if (offline != null) {
                    // offline copy, network not needed
                    meta = PlayInfo(v.id, v.title, v.channel, v.channelId, v.duration, "", false)
                    source = HlsMediaSource.Factory(offline.second)
                        .createMediaSource(offline.first.buildUpon().setMediaMetadata(metadata(v, meta)).build())
                } else {
                    meta = InnerTube.player(v.id)
                    source = makeSource(meta, v)
                }
                apply(source, meta, resumeAt)
                rel.await()?.let { p -> related = Kids.filter(p.videos.filter { it.id != v.id }) }
                if (AppStore.settings.sponsorBlock && !meta.live) sponsor = SponsorBlock.segments(v.id)
            } catch (e: CancellationException) { throw e
            } catch (e: Exception) {
                if (video?.id == v.id) state = State.Failed(e.message ?: e.toString())
            }
        }
    }

    private fun blockReason(v: VideoItem): State? {
        if (Kids.lock != null) return State.Locked
        if (!Kids.allowed(v)) return State.Blocked(L("Video này không nằm trong danh sách cho phép của chế độ trẻ em."))
        return null
    }

    private fun metadata(v: VideoItem, m: PlayInfo) = MediaMetadata.Builder()
        .setTitle(m.title.ifEmpty { v.title }).setArtist(m.channel.ifEmpty { v.channel })
        .setArtworkUri(Uri.parse(v.thumbHQ)).build()

    private fun makeSource(m: PlayInfo, v: VideoItem): MediaSource {
        val ds = OkHttpDataSource.Factory(Http.client).setUserAgent(m.userAgent)
        val md = metadata(v, m)
        m.hls?.let { hls ->
            val item = MediaItem.Builder().setUri(hls).setMimeType(MimeTypes.APPLICATION_M3U8).setMediaId(v.id).setMediaMetadata(md).build()
            return HlsMediaSource.Factory(ds).setAllowChunklessPreparation(true).createMediaSource(item)
        }
        val vurl = m.fallbackVideo ?: throw IllegalStateException("Không có luồng phát")
        val vs = ProgressiveMediaSource.Factory(ds).createMediaSource(MediaItem.Builder().setUri(vurl).setMediaId(v.id).setMediaMetadata(md).build())
        val aurl = m.fallbackAudio ?: return vs
        return MergingMediaSource(vs, ProgressiveMediaSource.Factory(ds).createMediaSource(MediaItem.fromUri(aurl)))
    }

    private fun apply(source: MediaSource, meta: PlayInfo, resumeAt: Double) {
        info = meta
        if (meta.live) {
            val id = meta.id
            Ctx.scope.launch { val t = InnerTube.liveChatStart(id); if (video?.id == id) chatToken = t }
        }
        // subtitles start off; the default language (Settings) is picked once the tracks are known
        player.trackSelectionParameters = player.trackSelectionParameters.buildUpon()
            .setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true).clearOverridesOfType(C.TRACK_TYPE_TEXT).build()
        applyQuality()
        player.setMediaSource(source)
        player.prepare()
        player.setPlaybackSpeed(rate.toFloat())
        if (!meta.live && resumeAt > 10 && (meta.duration == 0 || resumeAt < meta.duration - 15)) player.seekTo((resumeAt * 1000).toLong())
        state = State.Ready
        player.play()
    }

    private fun updateTracks(t: Tracks) {
        val hs = sortedSetOf<Int>(compareByDescending { it })
        val out = ArrayList<SubOption>(); val seen = HashSet<String>()
        t.groups.forEachIndexed { gi, g ->
            for (i in 0 until g.length) {
                val f = g.getTrackFormat(i)
                when (g.type) {
                    C.TRACK_TYPE_VIDEO -> if (f.height > 0 && g.isTrackSupported(i)) hs += f.height
                    C.TRACK_TYPE_TEXT -> {
                        val lang = f.language?.substringBefore('-') ?: ""
                        val name = f.label ?: f.language?.let { Locale.forLanguageTag(it).displayName } ?: "Track ${out.size + 1}"
                        if (seen.add(name)) out += SubOption("$gi:$i", name, lang)
                    }
                }
            }
        }
        heights = hs.toList()
        subs = out
        if (!subsApplied && out.isNotEmpty()) {
            subsApplied = true
            val want = AppStore.settings.subtitleLang
            if (want.isNotEmpty()) out.firstOrNull { it.lang == want }?.let { selectSub(it.id) }
        }
    }

    // MARK: controls
    fun selectSub(id: String) {
        subId = id
        val b = player.trackSelectionParameters.buildUpon().clearOverridesOfType(C.TRACK_TYPE_TEXT)
        if (id == "off") b.setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true)
        else {
            val (gi, ti) = id.split(":").map { it.toInt() }
            val g = player.currentTracks.groups.getOrNull(gi) ?: return
            b.setTrackTypeDisabled(C.TRACK_TYPE_TEXT, false).setOverrideForType(TrackSelectionOverride(g.mediaTrackGroup, ti))
        }
        player.trackSelectionParameters = b.build()
    }

    fun chooseQuality(h: Int) { quality = h; applyQuality() }
    private fun applyQuality() {
        val h = if (quality > 0) quality else AppStore.settings.maxQuality
        val b = player.trackSelectionParameters.buildUpon()
        if (h > 0) b.setMaxVideoSize(Int.MAX_VALUE, h) else b.clearVideoSizeConstraints()
        b.setMinVideoSize(0, if (quality > 0) quality else 0)
        player.trackSelectionParameters = b.build()
    }

    fun changeRate(r: Double) {
        rate = r; player.setPlaybackSpeed(r.toFloat())
        AppStore.updateSettings { it.copy(rate = r) }
    }

    fun resume() {
        when (player.playbackState) {
            Player.STATE_ENDED -> player.seekTo(0)
            Player.STATE_IDLE -> if (player.mediaItemCount > 0) player.prepare()
        }
        player.play()
    }
    fun pause() = player.pause()
    fun togglePlay() { if (player.playWhenReady && player.playbackState != Player.STATE_ENDED) player.pause() else resume() }
    fun skip(d: Double) {
        liveRange?.let { r -> seek(min(max(current + d, r.start), r.endInclusive)); return }
        if (info?.live == true) return
        val dur = (info?.duration ?: 0).toDouble()
        var t = max(0.0, current + d); if (dur > 0) t = min(t, dur)
        seek(t)
    }
    fun seek(t: Double) { player.seekTo((t * 1000).toLong()); current = t }

    // MARK: picture in picture
    val autoPipAllowed: Boolean get() = AppStore.settings.pip && video != null && state == State.Ready && isPlaying

    fun pipParams(): PictureInPictureParams = PictureInPictureParams.Builder().setAspectRatio(Rational(16, 9)).apply {
        if (Build.VERSION.SDK_INT >= 31) { setAutoEnterEnabled(autoPipAllowed); setSeamlessResizeEnabled(true) }
    }.build()

    fun togglePiP() {
        if (!AppStore.settings.pip) return
        val a = activity?.get() ?: return
        val ok = try { a.enterPictureInPictureMode(pipParams()) } catch (_: Exception) { false }
        if (!ok) flash(L("Chưa thể bật hình trong hình lúc này"))
    }

    // MARK: orientation / fullscreen
    val isTablet: Boolean get() = (activity?.get()?.resources?.configuration?.smallestScreenWidthDp ?: 0) >= 600
    private val isLandscape: Boolean get() = activity?.get()?.resources?.configuration?.orientation == Configuration.ORIENTATION_LANDSCAPE

    /** Phones: rotating is allowed only while a video is open in the expanded player; otherwise portrait. Tablets: anything. */
    private fun updateOrientationLock() {
        val a = activity?.get() ?: return
        a.requestedOrientation = when {
            isTablet -> ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
            presented && video != null -> forcedOrientation ?: ActivityInfo.SCREEN_ORIENTATION_USER
            else -> ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
        }
    }

    fun lockControls(on: Boolean) {
        if (locked == on) return
        locked = on
        flash(if (on) L("Đã khóa điều khiển") else L("Đã mở khóa"))
    }

    fun setFullscreen(on: Boolean) {
        if (locked) return
        if (isTablet) { tabletFull = on; return }
        forcedOrientation = if (on) ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE else ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
        updateOrientationLock()
    }
    fun toggleFullscreen() { if (isTablet) setFullscreen(!tabletFull) else setFullscreen(!isLandscape) }

    val behindLive: Double get() = liveRange?.let { max(0.0, it.endInclusive - current) } ?: 0.0
    fun goLive() { player.seekToDefaultPosition(); resume() }
    private fun updateLiveRange() {
        if (info?.live != true || player.currentTimeline.isEmpty) { liveRange = null; return }
        val w = player.currentTimeline.getWindow(player.currentMediaItemIndex, Timeline.Window())
        val d = w.durationMs
        liveRange = if (d != C.TIME_UNSET && d / 1000.0 > 15) 0.0..(d / 1000.0) else null
    }

    fun setSleep(minutes: Int?) { sleepAt = minutes?.let { System.currentTimeMillis() + it * 60_000L } }

    fun stop() {
        saveProgress()
        loadJob?.cancel()
        player.stop(); player.clearMediaItems()
        video = null; info = null; state = State.Idle; tabletFull = false; locked = false; chat.reset(); chatToken = null; chatOpen = false
        presented = false
    }

    fun playNext() {
        val recent = AppStore.history.take(5).map { it.id }.toSet()
        (related.firstOrNull { it.id !in recent } ?: related.firstOrNull())?.let { play(it) }
    }

    private fun finished() {
        val v = video ?: return
        if (state != State.Ready) return
        AppStore.setPosition(v.id, 0.0)
        if (AppStore.settings.autoplay && related.isNotEmpty()) playNext() else ended = true
    }

    fun saveProgress() {
        val v = video ?: return
        if (info?.live == true) return
        val dur = (info?.duration ?: v.duration).toDouble()
        if (current > 5) AppStore.setPosition(v.id, if (dur > 0 && current > dur - 15) 0.0 else current)
    }

    fun resumeAfterLockChange() { val v = video; if (state == State.Locked && Kids.lock == null && v != null) play(v) }

    private fun tick() {
        val t = player.currentPosition / 1000.0
        current = t
        updateLiveRange()
        if (player.isPlaying) {
            Kids.tick()
            if (Kids.lock != null) { player.pause(); state = State.Locked; return }
            if (Kids.eyeBreak) player.pause()
            ticks += 1
            if (ticks % 5 == 0) saveProgress()
            sponsor.firstOrNull { t >= it.start && t < it.end - 0.7 }?.let { seek(it.end); flash(L("Đã bỏ qua đoạn quảng cáo")) }
            sleepAt?.let { if (System.currentTimeMillis() >= it) { player.pause(); sleepAt = null; flash(L("Hẹn giờ tắt: đã dừng phát")) } }
        }
    }

    fun flash(s: String) {
        toast = s
        Ctx.scope.launch { delay(2500); if (toast == s) toast = null }
    }

    fun currentChapter(): Chapter? = info?.chapters?.lastOrNull { it.start <= current }
}
