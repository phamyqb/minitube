// SPDX-License-Identifier: GPL-3.0-only
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.
package com.local.minitube.core

import android.app.Notification
import android.content.Context
import android.util.Log
import androidx.annotation.OptIn
import androidx.compose.runtime.mutableStateMapOf
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.database.StandaloneDatabaseProvider
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.ResolvingDataSource
import androidx.media3.datasource.cache.Cache
import androidx.media3.datasource.cache.CacheDataSource
import androidx.media3.datasource.cache.NoOpCacheEvictor
import androidx.media3.datasource.cache.SimpleCache
import androidx.media3.datasource.okhttp.OkHttpDataSource
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.offline.Download
import androidx.media3.exoplayer.offline.DownloadHelper
import androidx.media3.exoplayer.offline.DownloadManager
import androidx.media3.exoplayer.offline.DownloadNotificationHelper
import androidx.media3.exoplayer.offline.DownloadRequest
import androidx.media3.exoplayer.offline.DownloadService
import androidx.media3.exoplayer.scheduler.Scheduler
import androidx.media3.exoplayer.trackselection.DefaultTrackSelector
import com.local.minitube.R
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import java.io.File
import java.io.IOException
import java.security.MessageDigest
import java.util.concurrent.Executors
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

// MARK: - SponsorBlock (4-char SHA-256 prefix lookup)
object SponsorBlock {
    suspend fun segments(videoId: String): List<SponsorSegment> = try {
        val hash = MessageDigest.getInstance("SHA-256").digest(videoId.toByteArray()).joinToString("") { "%02x".format(it) }
        val cats = java.net.URLEncoder.encode("[\"sponsor\",\"selfpromo\",\"interaction\",\"intro\",\"outro\"]", "UTF-8")
        val arr = Js.parse(InnerTube.get("https://sponsor.ajay.app/api/skipSegments/${hash.take(4)}?categories=$cats")).objs()
        arr.firstOrNull { it["videoID"] == videoId }?.get("segments").objs().mapNotNull { s ->
            val a = s["segment"].arr()?.mapNotNull { it.num() }
            if (a != null && a.size == 2) SponsorSegment(a[0], a[1]) else null
        }.sortedBy { it.start }
    } catch (e: CancellationException) { throw e } catch (_: Exception) { emptyList() }
}

// MARK: - Offline downloads (HLS segments into a Media3 download cache)
@OptIn(UnstableApi::class)
object Downloads {
    val progress = mutableStateMapOf<String, Float>()
    val errors = mutableStateMapOf<String, String>()
    lateinit var manager: DownloadManager; private set
    lateinit var cache: Cache; private set
    /** every googlevideo request carries the user agent of the client that issued the URL */
    lateinit var httpFactory: DataSource.Factory; private set
    private const val maxResumes = 3
    private val resumes = HashMap<String, Int>()

    fun init(ctx: Context) {
        val db = StandaloneDatabaseProvider(ctx)
        cache = SimpleCache(File(ctx.filesDir, "downloads"), NoOpCacheEvictor(), db)
        httpFactory = ResolvingDataSource.Factory(OkHttpDataSource.Factory(Http.client)) { spec ->
            spec.withAdditionalHeaders(mapOf("User-Agent" to InnerTube.userAgentFor(spec.uri.toString())))
        }
        manager = DownloadManager(ctx, db, cache, httpFactory, Executors.newFixedThreadPool(3)).apply {
            maxParallelDownloads = 2
            minRetryCount = 5
            addListener(object : DownloadManager.Listener {
                override fun onDownloadChanged(dm: DownloadManager, d: Download, finalException: Exception?) { changed(d, finalException) }
                override fun onDownloadRemoved(dm: DownloadManager, d: Download) { progress.remove(d.request.id) }
            })
        }
        Ctx.scope.launch {
            while (true) {
                delay(1000)
                for (d in manager.currentDownloads) {
                    if (d.state == Download.STATE_DOWNLOADING || d.state == Download.STATE_QUEUED) {
                        val p = d.percentDownloaded
                        progress[d.request.id] = if (p == C.PERCENTAGE_UNSET.toFloat()) 0f else (p / 100f).coerceIn(0f, 1f)
                    }
                }
            }
        }
    }

    fun isDownloaded(id: String) = AppStore.downloads.any { it.id == id && it.done }

    private fun completed(id: String): Download? =
        try { manager.downloadIndex.getDownload(id)?.takeIf { it.state == Download.STATE_COMPLETED } } catch (_: IOException) { null }

    /** media item + data source that plays a finished download without the network */
    fun offline(id: String): Pair<MediaItem, DataSource.Factory>? {
        if (!isDownloaded(id)) return null
        val d = completed(id) ?: return null
        val f = CacheDataSource.Factory().setCache(cache).setUpstreamDataSourceFactory(httpFactory).setCacheWriteDataSinkFactory(null)
        return d.request.toMediaItem() to f
    }

    /** Entries saved as finished but missing from the download index (app data cleared, …) show "Thử lại" again. */
    fun validate() {
        val broken = AppStore.downloads.filter { it.done && completed(it.id) == null }.map { it.id }.toSet()
        if (broken.isEmpty()) return
        AppStore.updateDownloads { l -> l.map { if (it.id in broken) it.copy(done = false) else it } }
        broken.forEach { errors[it] = L("Bản tải về chưa hoàn tất") }
    }

    fun start(v: VideoItem) {
        if (isDownloaded(v.id) || progress.containsKey(v.id)) return
        AppStore.updateDownloads { l -> if (l.any { it.id == v.id }) l.map { if (it.id == v.id) it.copy(done = false) else it } else l + DownloadEntry(v) }
        progress[v.id] = 0f; errors.remove(v.id); resumes.remove(v.id)
        enqueue(v)
    }

    private fun enqueue(v: VideoItem) {
        val ctx = Ctx.app
        val kbps = AppStore.settings.downloadKbps
        Ctx.scope.launch {
            try {
                val info = InnerTube.player(v.id)
                val hls = info.hls ?: throw AppError("Video này không hỗ trợ tải về")
                val req = request(ctx, v, hls, kbps)
                DownloadService.sendAddDownload(ctx, MiniDownloadService::class.java, req, false)
            } catch (e: CancellationException) { throw e
            } catch (e: Exception) {
                errors[v.id] = e.message ?: e.toString(); progress.remove(v.id)
            }
        }
    }

    /** picks the HLS variant that matches the "Chất lượng tải" setting */
    private suspend fun request(ctx: Context, v: VideoItem, hls: String, kbps: Int): DownloadRequest {
        val height = when { kbps <= 800 -> 360; kbps <= 1200 -> 480; kbps <= 2000 -> 720; else -> 1080 }
        val item = MediaItem.Builder().setUri(hls).setMimeType(MimeTypes.APPLICATION_M3U8).build()
        val params = DefaultTrackSelector.Parameters.Builder(ctx).setMaxVideoSize(Int.MAX_VALUE, height).build()
        @Suppress("DEPRECATION")
        val helper = DownloadHelper.forMediaItem(item, params, DefaultRenderersFactory(ctx), httpFactory)
        try {
            suspendCancellableCoroutine { cont ->
                helper.prepare(object : DownloadHelper.Callback {
                    override fun onPrepared(h: DownloadHelper, tracksInfoAvailable: Boolean) { cont.resume(Unit) }
                    override fun onPrepareError(h: DownloadHelper, e: IOException) { cont.resumeWithException(e) }
                })
            }
            return helper.getDownloadRequest(v.id, Js.codec.encodeToString(VideoItem.serializer(), v).toByteArray())
        } finally { helper.release() }
    }

    private fun changed(d: Download, e: Exception?) {
        val id = d.request.id
        when (d.state) {
            Download.STATE_COMPLETED -> {
                progress.remove(id); errors.remove(id); resumes.remove(id)
                AppStore.updateDownloads { l -> l.map { if (it.id == id) it.copy(done = true) else it } }
            }
            Download.STATE_FAILED -> {
                Log.w("MiniTube", "download $id failed", e)
                // YouTube URLs expire or answer 401 part way: fetch a fresh manifest and continue
                val n = (resumes[id] ?: 0) + 1
                resumes[id] = n
                val entry = AppStore.downloads.firstOrNull { it.id == id }
                if (n <= maxResumes && entry != null) { enqueue(entry.video); return }
                progress.remove(id)
                errors[id] = e?.message ?: L("Bản tải về chưa hoàn tất")
            }
        }
    }

    fun cancel(id: String) {
        DownloadService.sendRemoveDownload(Ctx.app, MiniDownloadService::class.java, id, false)
        progress.remove(id); errors.remove(id); resumes.remove(id)
        AppStore.updateDownloads { l -> l.filter { it.id != id } }
    }
}

@OptIn(UnstableApi::class)
class MiniDownloadService : DownloadService(
    1001, DEFAULT_FOREGROUND_NOTIFICATION_UPDATE_INTERVAL, "downloads", R.string.download_channel, 0,
) {
    private val helper by lazy { DownloadNotificationHelper(this, "downloads") }
    override fun getDownloadManager(): DownloadManager = Downloads.manager
    override fun getScheduler(): Scheduler? = null
    override fun getForegroundNotification(downloads: MutableList<Download>, notMetRequirements: Int): Notification =
        helper.buildProgressNotification(this, R.drawable.ic_notification, null, null, downloads, notMetRequirements)
}
