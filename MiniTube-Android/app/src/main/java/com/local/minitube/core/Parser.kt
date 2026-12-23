// SPDX-License-Identifier: GPL-3.0-only
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.
package com.local.minitube.core

data class Page(val videos: List<VideoItem> = emptyList(), val channels: List<ChannelItem> = emptyList(), val next: String? = null)

/**
 * Walks any InnerTube answer and collects videos, channels and the next continuation token.
 * Only known renderers are picked up (ads and other promos fall out on their own).
 * Shorts are dropped here (shelves, reels, /shorts/ links, SHORTS overlays) so they can never reach a list.
 */
object Parser {
    private class Acc { val videos = ArrayList<VideoItem>(); val channels = ArrayList<ChannelItem>(); var next: String? = null; var prio = 0 }

    fun parse(root: Any?): Page {
        val a = Acc()
        walk(root, null, a, 0)
        val seen = HashSet<String>()
        return Page(a.videos.filter { seen.add(it.id) }, a.channels, a.next)
    }

    private val skipKeys = setOf("shortsLockupViewModel", "reelItemRenderer", "reelShelfRenderer", "richShelfRenderer", "gridShelfViewModel")
    private val videoKeys = listOf("videoRenderer", "compactVideoRenderer", "gridVideoRenderer", "playlistVideoRenderer")

    /** the list's own "next page" token wins over a shelf's (horizontal) one */
    private fun listKey(k: String?): Boolean =
        k != null && listOf("sectionList", "gridRenderer", "gridContinuation", "SurfaceContent", "richGrid", "playlistVideoList", "itemSection").any { k.contains(it) }

    private fun walk(v: Any?, key: String?, p: Acc, depth: Int) {
        if (depth > 60) return
        val o = v.obj()
        if (o != null) {
            o["tileRenderer"].obj()?.let { t -> tile(t)?.let { p.videos.add(it) }; return }
            for (k in videoKeys) o[k].obj()?.let { vr -> videoRenderer(vr)?.let { p.videos.add(it) }; return }
            o["lockupViewModel"].obj()?.let { l -> lockup(l)?.let { p.videos.add(it) }; return }
            o["channelRenderer"].obj()?.let { c -> channelRenderer(c)?.let { p.channels.add(it) }; return }
            o["continuations"].arr()?.let { cs ->                 // TV style
                for (ce in cs.objs()) {
                    val t = (dig(ce, "nextContinuationData", "continuation") ?: dig(ce, "reloadContinuationData", "continuation")).str()
                    val pr = if (listKey(key)) 2 else 1
                    if (t != null && pr > p.prio) { p.next = t; p.prio = pr }
                }
            }
            o["continuationItemRenderer"].obj()?.let { c ->
                val t = dig(c, "continuationEndpoint", "continuationCommand", "token").str()
                if (t != null && 1 > p.prio) { p.next = t; p.prio = 1 }
                return
            }
            for ((k, x) in o) if (k !in skipKeys) walk(x, k, p, depth + 1)
        } else if (v is List<*>) {
            for (x in v) walk(x, key, p, depth + 1)
        }
    }

    /** YouTube TV "tile" (signed-in feeds) */
    fun tile(t: J): VideoItem? {
        t["style"].str()?.let { if (it.contains("SHORTS")) return null }
        t["contentType"].str()?.let { if (!it.contains("VIDEO")) return null }
        val id = (dig(t, "onSelectCommand", "watchEndpoint", "videoId").str() ?: t["contentId"].str())?.takeIf { VideoItem.isValidId(it) } ?: return null
        val meta = dig(t, "metadata", "tileMetadataRenderer").obj() ?: return null
        val lines = meta["lines"].objs().take(2).map { ln ->
            dig(ln, "lineRenderer", "items").objs().joinToString("") { text(dig(it, "lineItemRenderer", "text")) }
        }
        val l0 = lines.firstOrNull() ?: ""; val l1 = lines.getOrNull(1) ?: ""
        var item = VideoItem(id = id, title = text(meta["title"]))
        item = if (l1.isEmpty()) item.copy(viewsText = l0) else item.copy(channel = l0, viewsText = l1)
        for (ov in dig(t, "header", "tileHeaderRenderer", "thumbnailOverlays").objs()) {
            val ts = ov["thumbnailOverlayTimeStatusRenderer"].obj() ?: continue
            val st = ts["style"].str() ?: ""
            if (st.contains("SHORTS")) return null
            if (st.contains("LIVE")) item = item.copy(live = true)
            item = item.copy(duration = parseDuration(text(ts["text"])))
        }
        t["header"]?.let { h -> pct(h, 0)?.let { if (!item.live) item = item.copy(watchedPct = it) } }
        return if (item.title.isEmpty()) null else item
    }

    fun pct(v: Any?, depth: Int): Double? {
        if (depth > 10) return null
        when (v) {
            is Map<*, *> -> {
                v["percentDurationWatched"].num()?.let { return it }
                v["startPercent"].num()?.let { return it }
                for (x in v.values) pct(x, depth + 1)?.let { if (it > 0) return it }
            }
            is List<*> -> for (x in v) pct(x, depth + 1)?.let { if (it > 0) return it }
        }
        return null
    }

    fun parseDuration(s: String): Int {
        if (!s.contains(":")) return 0
        return s.split(":").mapNotNull { part -> part.filter { it.isDigit() }.toIntOrNull() }.fold(0) { acc, x -> acc * 60 + x }
    }

    fun videoRenderer(v: J): VideoItem? {
        val id = v["videoId"].str()?.takeIf { VideoItem.isValidId(it) } ?: return null
        dig(v, "navigationEndpoint", "commandMetadata", "webCommandMetadata", "url").str()?.let { if (it.startsWith("/shorts/")) return null }
        if (v["thumbnailOverlays"].objs().any { dig(it, "thumbnailOverlayTimeStatusRenderer", "style") == "SHORTS" }) return null
        var item = VideoItem(id = id, title = text(v["title"]))
        val owner = (v["ownerText"] ?: v["longBylineText"] ?: v["shortBylineText"]).obj()
        owner?.get("runs").objs().firstOrNull()?.let { run ->
            item = item.copy(channel = run["text"].str() ?: "", channelId = dig(run, "navigationEndpoint", "browseEndpoint", "browseId").str() ?: "")
        }
        val len = text(v["lengthText"])
        val short = text(v["shortViewCountText"])
        item = item.copy(duration = parseDuration(len), viewsText = short.ifEmpty { text(v["viewCountText"]) }, publishedText = text(v["publishedTimeText"]))
        if (len.isEmpty() && (item.viewsText.contains("watching") || item.viewsText.contains("đang xem"))) item = item.copy(live = true)
        if (v["badges"].objs().any { (dig(it, "metadataBadgeRenderer", "style").str() ?: "").contains("LIVE") }) item = item.copy(live = true)
        return if (item.title.isEmpty()) null else item
    }

    fun lockup(l: J): VideoItem? {
        val id = l["contentId"].str()?.takeIf { VideoItem.isValidId(it) } ?: return null
        val type = l["contentType"].str() ?: ""
        if (type.isNotEmpty() && type != "LOCKUP_CONTENT_TYPE_VIDEO") return null
        if (containsString(l, "/shorts/")) return null
        val meta = dig(l, "metadata", "lockupMetadataViewModel").obj() ?: return null
        var item = VideoItem(id = id, title = text(meta["title"]))
        val hasChannelRow = meta["image"] != null     // channel pages omit the avatar and the channel row
        dig(meta, "metadata", "contentMetadataViewModel", "metadataRows").objs().forEachIndexed { i, row ->
            val parts = row["metadataParts"].objs().map { text(it["text"]) }
            val idx = if (hasChannelRow) i else i + 1
            if (idx == 0) item = item.copy(channel = parts.firstOrNull() ?: "")
            else if (idx == 1) item = item.copy(viewsText = parts.firstOrNull() ?: "", publishedText = parts.getOrNull(1) ?: "")
        }
        find(l["contentImage"] ?: emptyMap<String, Any?>(), "thumbnailBadgeViewModel").obj()?.let { b ->
            val t = text(b["text"])
            item = item.copy(duration = parseDuration(t))
            if ((b["badgeStyle"].str() ?: "").contains("LIVE") || t.uppercase().contains("LIVE") || t.uppercase().contains("TRỰC TIẾP")) item = item.copy(live = true)
        }
        find(meta, "browseId").str()?.let { item = item.copy(channelId = it) }
        if (item.viewsText.contains("watching") || item.viewsText.contains("đang xem")) item = item.copy(live = true)
        return if (item.title.isEmpty()) null else item
    }

    fun avatarURL(v: Any?): String? {
        val src = find(v, "sources").objs()
        if (src.isEmpty()) return null
        val urls = src.mapNotNull { it["url"].str() }
        val u = urls.lastOrNull { it.contains("yt3") || it.contains("ggpht") || it.contains("googleusercontent") } ?: urls.lastOrNull() ?: return null
        return if (u.startsWith("//")) "https:$u" else u
    }

    fun channelRenderer(c: J): ChannelItem? {
        val id = c["channelId"].str() ?: return null
        var avatar = dig(c, "thumbnail", "thumbnails").objs().lastOrNull()?.get("url").str()
        if (avatar != null && avatar.startsWith("//")) avatar = "https:$avatar"
        val sub = text(c["videoCountText"]); val sub2 = text(c["subscriberCountText"])
        return ChannelItem(
            id = id, name = text(c["title"]), avatar = avatar,
            handle = if (sub.startsWith("@")) sub else if (sub2.startsWith("@")) sub2 else "",
            subsText = if (sub2.startsWith("@")) sub else sub2,
        )
    }

    fun channelHeader(r: J, id: String): ChannelItem {
        var ch = ChannelItem(id = id, name = "")
        val h = find(r, "pageHeaderRenderer").obj()
        if (h != null) {
            ch = ch.copy(name = h["pageTitle"].str() ?: "", avatar = avatarURL(h))
            for (row in find(h, "metadataRows").objs()) {
                for (part in row["metadataParts"].objs()) {
                    val t = text(part["text"])
                    if (t.startsWith("@")) ch = ch.copy(handle = t)
                    else if (t.lowercase().contains("subscriber") || t.contains("người đăng ký")) ch = ch.copy(subsText = t)
                }
            }
        } else {
            dig(r, "metadata", "channelMetadataRenderer").obj()?.let { ch = ch.copy(name = it["title"].str() ?: "") }
        }
        if (ch.name.isEmpty()) dig(r, "metadata", "channelMetadataRenderer", "title").str()?.let { ch = ch.copy(name = it) }
        return ch
    }
}
