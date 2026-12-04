// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Y Pham
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.

import Foundation

/// Walks any InnerTube answer and collects videos, channels and the next continuation token.
/// Shorts are dropped here (shelves, reels, /shorts/ links, SHORTS overlays) so they can never reach a list.
enum Parser {
    typealias J = [String: Any]

    static func parse(_ root: Any) -> InnerTube.Page {
        var p = InnerTube.Page()
        var prio = 0
        walk(root, nil, &p, &prio, 0)
        var seen = Set<String>()
        p.videos = p.videos.filter { seen.insert($0.id).inserted }
        return p
    }

    private static let skipKeys: Set<String> = ["shortsLockupViewModel", "reelItemRenderer", "reelShelfRenderer", "richShelfRenderer", "gridShelfViewModel"]

    /// the list's own "next page" token wins over a shelf's (horizontal) one
    private static func listKey(_ k: String?) -> Bool {
        guard let k else { return false }
        return ["sectionList", "gridRenderer", "gridContinuation", "SurfaceContent", "richGrid", "playlistVideoList", "itemSection"].contains { k.contains($0) }
    }

    private static func walk(_ v: Any, _ key: String?, _ p: inout InnerTube.Page, _ prio: inout Int, _ depth: Int) {
        if depth > 60 { return }
        if let o = v as? J {
            if let t = o["tileRenderer"] as? J { if let item = tile(t) { p.videos.append(item) }; return }
            for k in ["videoRenderer", "compactVideoRenderer", "gridVideoRenderer", "playlistVideoRenderer"] {
                if let vr = o[k] as? J { if let item = videoRenderer(vr) { p.videos.append(item) }; return }
            }
            if let l = o["lockupViewModel"] as? J { if let item = lockup(l) { p.videos.append(item) } ; return }
            if let c = o["channelRenderer"] as? J { if let ch = channelRenderer(c) { p.channels.append(ch) }; return }
            if let cs = o["continuations"] as? [J] {          // TV style
                for ce in cs {
                    let t = (dig(ce, ["nextContinuationData", "continuation"]) ?? dig(ce, ["reloadContinuationData", "continuation"])) as? String
                    let pr = listKey(key) ? 2 : 1
                    if let t, pr > prio { p.next = t; prio = pr }
                }
            }
            if let c = o["continuationItemRenderer"] as? J {
                if let t = dig(c, ["continuationEndpoint", "continuationCommand", "token"]) as? String, 1 > prio { p.next = t; prio = 1 }
                return
            }
            for (k, x) in o where !skipKeys.contains(k) { walk(x, k, &p, &prio, depth + 1) }
        } else if let a = v as? [Any] {
            for x in a { walk(x, key, &p, &prio, depth + 1) }
        }
    }

    /// YouTube TV "tile" (signed-in feeds)
    static func tile(_ t: J) -> VideoItem? {
        if let style = t["style"] as? String, style.contains("SHORTS") { return nil }
        if let ct = t["contentType"] as? String, !ct.contains("VIDEO") { return nil }
        guard let id = (dig(t, ["onSelectCommand", "watchEndpoint", "videoId"]) as? String) ?? (t["contentId"] as? String), VideoItem.isValidId(id) else { return nil }
        guard let meta = dig(t, ["metadata", "tileMetadataRenderer"]) as? J else { return nil }
        var item = VideoItem(id: id, title: text(meta["title"]))
        var lines: [String] = []
        for ln in (meta["lines"] as? [J] ?? []).prefix(2) {
            let items = dig(ln, ["lineRenderer", "items"]) as? [J] ?? []
            lines.append(items.map { text(dig($0, ["lineItemRenderer", "text"])) }.joined())
        }
        let l0 = lines.first ?? "", l1 = lines.count > 1 ? lines[1] : ""
        if l1.isEmpty { item.viewsText = l0 } else { item.channel = l0; item.viewsText = l1 }
        for ov in (dig(t, ["header", "tileHeaderRenderer", "thumbnailOverlays"]) as? [J]) ?? [] {
            guard let ts = ov["thumbnailOverlayTimeStatusRenderer"] as? J else { continue }
            let st = ts["style"] as? String ?? ""
            if st.contains("SHORTS") { return nil }
            if st.contains("LIVE") { item.live = true }
            item.duration = parseDuration(text(ts["text"]))
        }
        if let h = t["header"], let pct = pct(h, 0), !item.live { item.watchedPct = pct }
        return item.title.isEmpty ? nil : item
    }

    static func pct(_ v: Any, _ depth: Int) -> Double? {
        if depth > 10 { return nil }
        if let o = v as? J {
            if let n = o["percentDurationWatched"] as? Double { return n }
            if let n = o["startPercent"] as? Double { return n }
            for (_, x) in o { if let r = pct(x, depth + 1), r > 0 { return r } }
        } else if let a = v as? [Any] {
            for x in a { if let r = pct(x, depth + 1), r > 0 { return r } }
        }
        return nil
    }

    // MARK: helpers
    static func dig(_ o: Any?, _ path: [String]) -> Any? {
        var cur: Any? = o
        for k in path {
            if let d = cur as? J { cur = d[k] }
            else if let a = cur as? [Any], let i = Int(k), a.indices.contains(i) { cur = a[i] }
            else { return nil }
        }
        return cur
    }

    static func text(_ v: Any?) -> String {
        guard let o = v as? J else { return (v as? String) ?? "" }
        if let s = o["simpleText"] as? String { return s }
        if let c = o["content"] as? String { return c }
        if let runs = o["runs"] as? [J] { return runs.compactMap { $0["text"] as? String }.joined() }
        return ""
    }

    /// first value for `key` anywhere inside
    static func find(_ v: Any, key: String, depth: Int = 0) -> Any? {
        if depth > 14 { return nil }
        if let o = v as? J {
            if let x = o[key] { return x }
            for x in o.values { if let r = find(x, key: key, depth: depth + 1) { return r } }
        } else if let a = v as? [Any] {
            for x in a { if let r = find(x, key: key, depth: depth + 1) { return r } }
        }
        return nil
    }

    static func containsString(_ v: Any, prefix: String, depth: Int = 0) -> Bool {
        if depth > 14 { return false }
        if let s = v as? String { return s.hasPrefix(prefix) }
        if let o = v as? J { return o.values.contains { containsString($0, prefix: prefix, depth: depth + 1) } }
        if let a = v as? [Any] { return a.contains { containsString($0, prefix: prefix, depth: depth + 1) } }
        return false
    }

    static func parseDuration(_ s: String) -> Int {
        guard s.contains(":") else { return 0 }
        let parts = s.split(separator: ":").compactMap { Int($0.filter { $0.isNumber }) }
        return parts.reduce(0) { $0 * 60 + $1 }
    }

    // MARK: renderers
    static func videoRenderer(_ v: J) -> VideoItem? {
        guard let id = v["videoId"] as? String, VideoItem.isValidId(id) else { return nil }
        if let url = dig(v, ["navigationEndpoint", "commandMetadata", "webCommandMetadata", "url"]) as? String, url.hasPrefix("/shorts/") { return nil }
        if let overlays = v["thumbnailOverlays"] as? [J],
           overlays.contains(where: { (dig($0, ["thumbnailOverlayTimeStatusRenderer", "style"]) as? String) == "SHORTS" }) { return nil }
        var item = VideoItem(id: id, title: text(v["title"]))
        let owner = (v["ownerText"] ?? v["longBylineText"] ?? v["shortBylineText"]) as? J
        if let run = (owner?["runs"] as? [J])?.first {
            item.channel = run["text"] as? String ?? ""
            item.channelId = dig(run, ["navigationEndpoint", "browseEndpoint", "browseId"]) as? String ?? ""
        }
        let len = text(v["lengthText"])
        item.duration = parseDuration(len)
        item.viewsText = text(v["shortViewCountText"]).isEmpty ? text(v["viewCountText"]) : text(v["shortViewCountText"])
        item.publishedText = text(v["publishedTimeText"])
        if len.isEmpty && (item.viewsText.contains("watching") || item.viewsText.contains("đang xem")) { item.live = true }
        if let badges = v["badges"] as? [J], badges.contains(where: { ((dig($0, ["metadataBadgeRenderer", "style"]) as? String) ?? "").contains("LIVE") }) { item.live = true }
        return item.title.isEmpty ? nil : item
    }

    static func lockup(_ l: J) -> VideoItem? {
        guard let id = l["contentId"] as? String, VideoItem.isValidId(id) else { return nil }
        let type = l["contentType"] as? String ?? ""
        guard type.isEmpty || type == "LOCKUP_CONTENT_TYPE_VIDEO" else { return nil }
        if containsString(l, prefix: "/shorts/") { return nil }
        guard let meta = dig(l, ["metadata", "lockupMetadataViewModel"]) as? J else { return nil }
        var item = VideoItem(id: id, title: text(meta["title"]))
        let hasChannelRow = meta["image"] != nil     // channel pages omit the avatar and the channel row
        if let rows = dig(meta, ["metadata", "contentMetadataViewModel", "metadataRows"]) as? [J] {
            for (i, row) in rows.enumerated() {
                let parts = (row["metadataParts"] as? [J])?.map { text($0["text"]) } ?? []
                let idx = hasChannelRow ? i : i + 1
                if idx == 0 { item.channel = parts.first ?? "" }
                else if idx == 1 { item.viewsText = parts.first ?? ""; item.publishedText = parts.count > 1 ? parts[1] : "" }
            }
        }
        if let b = find(l["contentImage"] ?? [:], key: "thumbnailBadgeViewModel") as? J {
            let t = text(b["text"]); item.duration = parseDuration(t)
            if (b["badgeStyle"] as? String ?? "").contains("LIVE") || t.uppercased().contains("LIVE") || t.uppercased().contains("TRỰC TIẾP") { item.live = true }
        }
        if let bid = find(meta, key: "browseId") as? String { item.channelId = bid }
        if item.viewsText.contains("watching") || item.viewsText.contains("đang xem") { item.live = true }
        return item.title.isEmpty ? nil : item
    }

    static func avatarURL(_ v: Any) -> String? {
        if let src = find(v, key: "sources") as? [J] {
            let urls = src.compactMap { $0["url"] as? String }
            if let u = urls.last(where: { $0.contains("yt3") || $0.contains("ggpht") || $0.contains("googleusercontent") }) ?? urls.last { return u.hasPrefix("//") ? "https:" + u : u }
        }
        return nil
    }

    static func channelRenderer(_ c: J) -> ChannelItem? {
        guard let id = c["channelId"] as? String else { return nil }
        var ch = ChannelItem(id: id, name: text(c["title"]))
        ch.avatar = (dig(c, ["thumbnail", "thumbnails"]) as? [J])?.last?["url"] as? String
        if let a = ch.avatar, a.hasPrefix("//") { ch.avatar = "https:" + a }
        let sub = text(c["videoCountText"]), sub2 = text(c["subscriberCountText"])
        ch.handle = sub.hasPrefix("@") ? sub : (sub2.hasPrefix("@") ? sub2 : "")
        ch.subsText = sub2.hasPrefix("@") ? sub : sub2
        return ch
    }

    static func channelHeader(_ r: J, id: String) -> ChannelItem {
        var ch = ChannelItem(id: id, name: "")
        if let h = find(r, key: "pageHeaderRenderer") as? J {
            ch.name = (h["pageTitle"] as? String) ?? ""
            ch.avatar = avatarURL(h)
            if let rows = find(h, key: "metadataRows") as? [J] {
                for row in rows {
                    for part in (row["metadataParts"] as? [J]) ?? [] {
                        let t = text(part["text"])
                        if t.hasPrefix("@") { ch.handle = t }
                        else if t.lowercased().contains("subscriber") || t.contains("người đăng ký") { ch.subsText = t }
                    }
                }
            }
        } else if let m = dig(r, ["metadata", "channelMetadataRenderer"]) as? J {
            ch.name = m["title"] as? String ?? ""
        }
        if ch.name.isEmpty, let m = dig(r, ["metadata", "channelMetadataRenderer", "title"]) as? String { ch.name = m }
        return ch
    }
}
