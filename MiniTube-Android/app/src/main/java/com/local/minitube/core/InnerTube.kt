// SPDX-License-Identifier: GPL-3.0-only
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.
package com.local.minitube.core

import android.content.SharedPreferences
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.HttpUrl.Companion.toHttpUrl
import java.util.Base64

/**
 * Direct YouTube InnerTube access (same approach as the iOS app's InnerTube.swift):
 *  - WEB client for search / browse / next
 *  - VISIONOS → IOS_PRODUCER → IOS → ANDROID clients for the player (HLS manifest, no JS player, no PO token)
 */
object InnerTube {
    const val chromeUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/138.0.0.0 Safari/537.36"
    const val visionUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"
    const val producerUA = "com.google.ios.youtubeproducer/0.147.945 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)"
    const val androidUA = "com.google.android.youtube/20.10.38 (Linux; U; Android 11) gzip"
    const val iosUA = "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)"

    /** user agent a googlevideo URL must be fetched with (the client that made it is in the URL) */
    fun userAgentFor(url: String): String = when {
        url.contains("IOS_PRODUCER") -> producerUA
        url.contains("VISIONOS") -> visionUA
        url.contains("ANDROID") -> androidUA
        url.contains("/c/IOS/") || url.contains("c=IOS&") -> iosUA
        else -> visionUA
    }

    @Volatile var safety = false
    @Volatile private var visitor = ""
    @Volatile private var webVersion = "2.20261202.10.00"
    private var warming: CompletableDeferred<Boolean>? = null
    private val prefs: SharedPreferences by lazy { Ctx.app.getSharedPreferences("yt", 0) }

    fun loadIdentity() {
        val v = prefs.getString("visitor", null)
        if (v != null && System.currentTimeMillis() / 1000.0 - prefs.getFloat("visitorTime", 0f) < 5 * 86400) {
            visitor = v
            webVersion = prefs.getString("webVersion", null) ?: webVersion
        }
    }

    private fun saveIdentity() {
        prefs.edit().putString("visitor", visitor).putString("webVersion", webVersion)
            .putFloat("visitorTime", (System.currentTimeMillis() / 1000.0).toFloat()).apply()
    }

    // MARK: visitor identity
    suspend fun warmup(force: Boolean = false): Boolean {
        if (!force && visitor.isNotEmpty()) return true
        val running = synchronized(this) {
            warming ?: run { warming = CompletableDeferred(); null }
        }
        if (running != null) return running.await()
        val ok = try {
            val r = Http.get("https://www.youtube.com/?hl=en&gl=VN", chromeUA, mapOf("Cookie" to "CONSENT=YES+1; SOCS=CAI"))
            val page = r.body
            fun grab(key: String): String? {
                val i = page.indexOf(key); if (i < 0) return null
                val start = i + key.length
                val end = page.indexOf('"', start); if (end < 0) return null
                return page.substring(start, end).ifEmpty { null }
            }
            val v = grab("\"VISITOR_DATA\":\"") ?: grab("\"visitorData\":\"")
            if (v == null) false else {
                visitor = v
                grab("\"INNERTUBE_CLIENT_VERSION\":\"")?.let { webVersion = it }
                saveIdentity()
                true
            }
        } catch (e: Exception) { false }
        synchronized(this) { warming?.complete(ok); warming = null }
        return ok
    }

    // MARK: raw calls
    private suspend fun call(path: String, extra: Map<String, Any?>, client: Map<String, Any?>, clientId: Int, clientVer: String, ua: String): J {
        warmup()
        val c = client.toMutableMap()
        if (visitor.isNotEmpty()) c["visitorData"] = visitor
        val ctx = mutableMapOf<String, Any?>("client" to c)
        if (safety && clientId == 1) ctx["user"] = mapOf("enableSafetyMode" to true)
        val body = extra.toMutableMap(); body["context"] = ctx
        val headers = mutableMapOf(
            "Content-Type" to "application/json",
            "X-YouTube-Client-Name" to clientId.toString(),
            "X-YouTube-Client-Version" to clientVer,
            "Origin" to "https://www.youtube.com",
            "User-Agent" to ua,
        )
        if (visitor.isNotEmpty()) headers["X-Goog-Visitor-Id"] = visitor
        val r = Http.postJson("https://www.youtube.com/youtubei/v1/$path?prettyPrint=false", body, headers)
        return withContext(Dispatchers.Default) { Js.parse(r.body).obj() } ?: throw AppError("Phản hồi không hợp lệ (HTTP ${r.status})")
    }

    private suspend fun web(path: String, extra: Map<String, Any?>): J {
        val v = webVersion
        return call(path, extra, mapOf("clientName" to "WEB", "clientVersion" to v, "hl" to "vi", "gl" to "VN"), 1, v, chromeUA)
    }

    suspend fun webCall(path: String, extra: Map<String, Any?>): J = web(path, extra)

    // MARK: search
    data class SearchFilter(
        val sort: Int = 0,      // 0 relevance, 3 date, 4 views, 2 rating
        val date: Int = 0,      // 1 hour, 2 today, 3 week, 4 month, 5 year
        val duration: Int = 0,  // 1 <4m, 3 4-20m, 2 >20m
        val channelsOnly: Boolean = false,
    ) { val isDefault: Boolean get() = sort == 0 && date == 0 && duration == 0 }

    fun searchParams(f: SearchFilter): String {
        val inner = ArrayList<Byte>()
        if (f.date > 0) { inner += 0x08; inner += f.date.toByte() }
        inner += 0x10; inner += (if (f.channelsOnly) 2 else 1).toByte()
        if (f.duration > 0) { inner += 0x18; inner += f.duration.toByte() }
        val d = ArrayList<Byte>()
        if (f.sort > 0) { d += 0x08; d += f.sort.toByte() }
        d += 0x12; d += inner.size.toByte(); d.addAll(inner)
        return Base64.getEncoder().encodeToString(d.toByteArray())
    }

    suspend fun search(q: String, filter: SearchFilter = SearchFilter(), continuation: String? = null): Page {
        val body: Map<String, Any?> = if (continuation != null) mapOf("continuation" to continuation) else mapOf("query" to q, "params" to searchParams(filter))
        var page = withContext(Dispatchers.Default) { Parser.parse(web("search", body)) }
        if (page.videos.isEmpty() && page.channels.isEmpty() && continuation == null && visitor.isNotEmpty()) {
            warmup(force = true)
            page = Parser.parse(web("search", body))
        }
        return page
    }

    suspend fun suggestions(q: String): List<String> {
        if (q.isEmpty()) return emptyList()
        return try {
            val url = "https://suggestqueries.google.com/complete/search".toHttpUrl().newBuilder()
                .addQueryParameter("client", "firefox").addQueryParameter("ds", "yt").addQueryParameter("hl", "vi").addQueryParameter("q", q).build()
            val arr = Js.parse(Http.get(url.toString(), chromeUA).body).arr() ?: return emptyList()
            arr.getOrNull(1).arr()?.mapNotNull { it.str() }?.take(8) ?: emptyList()
        } catch (e: Exception) { emptyList() }
    }

    // MARK: channel
    data class ChannelPage(val channel: ChannelItem, val page: Page)

    suspend fun channel(id: String): ChannelPage {
        val r = web("browse", mapOf("browseId" to id, "params" to "EgZ2aWRlb3PyBgQKAjoA"))
        return withContext(Dispatchers.Default) {
            var ch = Parser.channelHeader(r, id)
            if (ch.name.isEmpty()) ch = ch.copy(name = id)
            ChannelPage(ch, Parser.parse(r))
        }
    }

    suspend fun more(token: String, via: String = "browse"): Page = Parser.parse(web(via, mapOf("continuation" to token)))

    suspend fun related(videoId: String): Page = withContext(Dispatchers.Default) { Parser.parse(web("next", mapOf("videoId" to videoId))) }

    // MARK: player
    private fun status(r: J?): String? = dig(r, "playabilityStatus", "status").str()

    suspend fun player(videoId: String): PlayInfo {
        var r = playerCall(videoId, visionos = true)
        var status = status(r)
        if (status == "LOGIN_REQUIRED") {
            // YouTube sometimes returns a usable visitor identity with the bot-check response itself:
            // use it before fetching the homepage, which can fail or return a different identity.
            val responseVisitor = dig(r, "responseContext", "visitorData").str()
            if (visitor.isEmpty() && !responseVisitor.isNullOrEmpty()) { visitor = responseVisitor; saveIdentity() }
            else warmup(force = true)
            r = playerCall(videoId, visionos = true)
            status = status(r)
        }
        var sd = r["streamingData"].obj()
        var hlsUA = visionUA
        if (status != "OK" || sd?.get("hlsManifestUrl") == null) {
            // "Made for kids" videos are UNPLAYABLE for VISIONOS (and IOS has no HLS for them). The IOS_PRODUCER client returns an HLS
            // manifest up to 1080p, no JS, no PO token.
            val rp = runCatching { playerCallProducer(videoId) }.getOrNull()
            val psd = rp?.get("streamingData").obj()
            if (rp != null && status(rp) == "OK" && psd?.get("hlsManifestUrl") != null) { r = rp; sd = psd; status = "OK"; hlsUA = producerUA }
        }
        if (status != "OK" || sd?.get("hlsManifestUrl") == null) {
            // second chance: iOS client (adaptive mp4 URLs)
            val r2 = runCatching { playerCall(videoId, visionos = false) }.getOrNull()
            if (r2 != null && status(r2) == "OK") {
                if (status != "OK" || sd == null) { r = r2; sd = r2["streamingData"].obj(); status = "OK" }
                else if (sd["hlsManifestUrl"] == null) sd = r2["streamingData"].obj()
            }
        }
        if (status != "OK" || sd == null) {
            val ps = r["playabilityStatus"].obj()
            throw AppError(
                if (status == "LOGIN_REQUIRED") "YouTube đang yêu cầu xác minh thiết bị (chống bot). Ứng dụng đã cập nhật Visitor ID và thử lại nhưng vẫn bị từ chối. Hãy thử lại sau hoặc đổi mạng; một số video có thể bị YouTube giới hạn."
                else ps?.get("reason").str() ?: ps?.get("status").str() ?: "Không phát được video"
            )
        }
        val vd = r["videoDetails"].obj() ?: emptyMap()
        val desc = vd["shortDescription"].str() ?: ""
        var info = PlayInfo(
            id = videoId, title = vd["title"].str() ?: "", channel = vd["author"].str() ?: "", channelId = vd["channelId"].str() ?: "",
            duration = vd["lengthSeconds"].str()?.toIntOrNull() ?: 0, description = desc, live = vd["isLive"].bool() ?: false,
            hls = sd["hlsManifestUrl"].str(), chapters = chapters(desc), userAgent = hlsUA,
        )
        if (info.hls == null) {
            // Kids / restricted videos have no HLS. Adaptive IOS URLs need a PO token; the ANDROID client's muxed itag 18
            // (ratebypass, 360p) streams the whole file.
            androidMuxed(videoId)?.let { info = info.copy(fallbackVideo = it, userAgent = androidUA) }
        }
        if (info.hls == null && info.fallbackVideo == null) {
            val ad = sd["adaptiveFormats"].objs()
            val pick = ad.filter { (it["mimeType"].str() ?: "").contains("avc1") && it["url"] != null }
                .sortedBy { it["height"].int() ?: 0 }.lastOrNull { (it["height"].int() ?: 0) <= 1080 }
            val aud = ad.firstOrNull { (it["mimeType"].str() ?: "").contains("mp4a") && it["itag"].int() == 140 && it["url"] != null }
            val u = pick?.get("url").str(); val a = aud?.get("url").str()
            if (u != null && a != null) info = info.copy(fallbackVideo = u, fallbackAudio = a, userAgent = iosUA)
            else sd["formats"].objs().lastOrNull()?.get("url").str()?.let { info = info.copy(fallbackVideo = it, userAgent = iosUA) }
        }
        if (info.hls == null && info.fallbackVideo == null) throw AppError("Không có luồng phát khả dụng")
        return info
    }

    private suspend fun playerCallProducer(id: String): J =
        call("player", mapOf("videoId" to id, "contentCheckOk" to true, "racyCheckOk" to true),
            mapOf("clientName" to "IOS_PRODUCER", "clientVersion" to "0.147.945", "deviceMake" to "Apple", "deviceModel" to "iPhone16,2",
                "userAgent" to producerUA, "osName" to "iPhone", "osVersion" to "18.3.2.22D82", "hl" to "vi"),
            92, "0.147.945", producerUA)

    /** Progressive muxed mp4 (video+audio, usually itag 18) from the ANDROID client; null if unavailable. */
    private suspend fun androidMuxed(id: String): String? {
        val r = runCatching {
            call("player", mapOf("videoId" to id, "contentCheckOk" to true, "racyCheckOk" to true),
                mapOf("clientName" to "ANDROID", "clientVersion" to "20.10.38", "androidSdkVersion" to 30, "osName" to "Android", "osVersion" to "11", "hl" to "vi"),
                3, "20.10.38", androidUA)
        }.getOrNull() ?: return null
        if (status(r) != "OK") return null
        val fm = dig(r, "streamingData", "formats").objs()
        val pick = fm.firstOrNull { it["itag"].int() == 18 && it["url"] != null } ?: fm.lastOrNull { it["url"] != null }
        return pick?.get("url").str()
    }

    private suspend fun playerCall(id: String, visionos: Boolean): J {
        val body = mapOf("videoId" to id, "contentCheckOk" to true, "racyCheckOk" to true,
            "playbackContext" to mapOf("contentPlaybackContext" to mapOf("html5Preference" to "HTML5_PREF_WANTS")))
        return if (visionos) call("player", body,
            mapOf("clientName" to "VISIONOS", "clientVersion" to "1.02", "deviceMake" to "Apple", "deviceModel" to "RealityDevice17,1",
                "userAgent" to visionUA, "osName" to "visionOS", "osVersion" to "26.5.23O471", "hl" to "vi", "timeZone" to "UTC", "utcOffsetMinutes" to 0),
            101, "1.02", visionUA)
        else call("player", body,
            mapOf("clientName" to "IOS", "clientVersion" to "20.10.4", "deviceMake" to "Apple", "deviceModel" to "iPhone16,2",
                "osName" to "iPhone", "osVersion" to "18.3.2.22D82", "hl" to "vi"),
            5, "20.10.4", iosUA)
    }

    /** chapters from the description ("0:00 Intro" lines) */
    fun chapters(desc: String): List<Chapter> {
        val out = ArrayList<Chapter>()
        for (line in desc.split("\n")) {
            val s = line.trim()
            val first = s.split(" ", limit = 2).firstOrNull()?.takeIf { it.isNotEmpty() } ?: continue
            if (!first.contains(":")) continue
            val stamp = first.trim('(', ')', '[', ']', '-', '–')
            val parts = stamp.split(":").map { it.toDoubleOrNull() }
            if (parts.size !in 2..3 || parts.any { it == null }) continue
            val secs = parts.filterNotNull().fold(0.0) { a, x -> a * 60 + x }
            val title = s.drop(first.length).trim(' ', '-', '–', '—', ':')
            if (title.isNotEmpty()) out += Chapter(secs, title)
        }
        if (out.size < 3 || out.first().start != 0.0) return emptyList()
        return out
    }

    // MARK: plain GETs
    suspend fun get(url: String, ua: String = chromeUA): String = Http.get(url, ua).body
}
