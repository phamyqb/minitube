// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Y Pham
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.

import Foundation

/// Direct YouTube InnerTube access (same approach as the C app in ../src/innertube.c):
///  - WEB client for search / browse / next
///  - VISIONOS client for the player (HLS manifest, no JS player, no PO token)
final class InnerTube {
    static let shared = InnerTube()

    static let chromeUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/138.0.0.0 Safari/537.36"
    static let visionUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"
    static let producerUA = "com.google.ios.youtubeproducer/0.147.945 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)"
    static let androidUA = "com.google.android.youtube/20.10.38 (Linux; U; Android 11) gzip"
    static let iosUA = "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)"

    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 20
        c.httpAdditionalHeaders = ["Accept-Language": "vi-VN,vi;q=0.9,en;q=0.8"]
        return URLSession(configuration: c)
    }()
    private let lock = NSLock()
    private var _visitor = ""
    private var _webVersion = "2.20261202.10.00"
    private var _safety = false
    private var warming: Task<Bool, Never>?

    var safety: Bool { get { lock.lock(); defer { lock.unlock() }; return _safety } set { lock.lock(); _safety = newValue; lock.unlock() } }
    private var visitor: String { lock.lock(); defer { lock.unlock() }; return _visitor }
    private var webVersion: String { lock.lock(); defer { lock.unlock() }; return _webVersion }

    init() {
        let d = UserDefaults.standard
        if let v = d.string(forKey: "yt.visitor"), Date().timeIntervalSince1970 - d.double(forKey: "yt.visitorTime") < 5 * 86400 {
            _visitor = v
            _webVersion = d.string(forKey: "yt.webVersion") ?? _webVersion
        }
    }

    private func setIdentity(_ v: String, _ w: String?) {
        lock.lock(); defer { lock.unlock() }
        _visitor = v
        if let w = w { _webVersion = w }
    }

    // MARK: bot-check recovery
    private var _lastIdentityChange = Date.distantPast

    /// A bot check is a LOGIN_REQUIRED whose reason doesn't point at something else (age gate, private video).
    /// YouTube localises `reason` (we send hl=vi), but the word "bot" survives in the languages we request.
    private static func isBotCheck(_ r: [String: Any]) -> Bool {
        guard let ps = r["playabilityStatus"] as? [String: Any], ps["status"] as? String == "LOGIN_REQUIRED" else { return false }
        guard let reason = (ps["reason"] as? String)?.lowercased(), !reason.isEmpty else { return true }
        return reason.contains("bot")
    }

    /// Replace a visitor identity YouTube just refused. Prefers the identity handed back with the bot-check response
    /// (it is minted for the client that was refused) over scraping the homepage. Changes are rate-limited so several
    /// failing requests in flight share one new identity instead of each rotating it.
    private func replaceFlaggedIdentity(preferring fromResponse: String?) async {
        if identityChangedRecently() { return }
        if let v = fromResponse, !v.isEmpty, v != visitor {
            setIdentity(v, nil)
            let d = UserDefaults.standard
            d.set(v, forKey: "yt.visitor"); d.set(Date().timeIntervalSince1970, forKey: "yt.visitorTime")
        } else {
            _ = await warmup(force: true)
        }
        markIdentityChanged()
    }

    private func identityChangedRecently() -> Bool {
        lock.lock(); defer { lock.unlock() }
        return Date().timeIntervalSince(_lastIdentityChange) < 10
    }

    private func markIdentityChanged() {
        lock.lock(); defer { lock.unlock() }
        _lastIdentityChange = Date()
    }

    /// Drop the identity entirely (memory and disk) so neither a retry nor a relaunch reuses one YouTube keeps refusing.
    private func forgetIdentity() {
        lock.lock(); _visitor = ""; _lastIdentityChange = .distantPast; lock.unlock()
        let d = UserDefaults.standard
        d.removeObject(forKey: "yt.visitor"); d.removeObject(forKey: "yt.visitorTime")
    }

    // MARK: visitor identity
    @discardableResult
    func warmup(force: Bool = false) async -> Bool {
        if !force && !visitor.isEmpty { return true }
        if let w = warming { return await w.value }
        let t = Task<Bool, Never> { [self] in
            var req = URLRequest(url: URL(string: "https://www.youtube.com/?hl=en&gl=VN")!)
            req.setValue(Self.chromeUA, forHTTPHeaderField: "User-Agent")
            req.setValue("CONSENT=YES+1; SOCS=CAI", forHTTPHeaderField: "Cookie")
            guard let (data, _) = try? await session.data(for: req), let page = String(data: data, encoding: .utf8) else { return false }
            func grab(_ key: String) -> String? {
                guard let r = page.range(of: key) else { return nil }
                let rest = page[r.upperBound...]
                guard let end = rest.firstIndex(of: "\"") else { return nil }
                let s = String(rest[..<end]); return s.isEmpty ? nil : s
            }
            guard let v = grab("\"VISITOR_DATA\":\"") ?? grab("\"visitorData\":\"") else { return false }
            setIdentity(v, grab("\"INNERTUBE_CLIENT_VERSION\":\""))
            let d = UserDefaults.standard
            d.set(v, forKey: "yt.visitor"); d.set(webVersion, forKey: "yt.webVersion"); d.set(Date().timeIntervalSince1970, forKey: "yt.visitorTime")
            return true
        }
        warming = t
        let ok = await t.value
        warming = nil
        return ok
    }

    // MARK: raw calls
    private func call(_ path: String, _ extra: [String: Any], client: [String: Any], clientId: Int, clientVer: String, ua: String) async throws -> [String: Any] {
        await warmup()
        var c = client
        if !visitor.isEmpty { c["visitorData"] = visitor }
        var ctx: [String: Any] = ["client": c]
        if safety && clientId == 1 { ctx["user"] = ["enableSafetyMode": true] }
        var body = extra; body["context"] = ctx
        var req = URLRequest(url: URL(string: "https://www.youtube.com/youtubei/v1/\(path)?prettyPrint=false")!)
        req.httpMethod = "POST"
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(String(clientId), forHTTPHeaderField: "X-YouTube-Client-Name")
        req.setValue(clientVer, forHTTPHeaderField: "X-YouTube-Client-Version")
        req.setValue("https://www.youtube.com", forHTTPHeaderField: "Origin")
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        if !visitor.isEmpty { req.setValue(visitor, forHTTPHeaderField: "X-Goog-Visitor-Id") }
        let (data, resp) = try await session.data(for: req)
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AppError.msg("Phản hồi không hợp lệ (HTTP \((resp as? HTTPURLResponse)?.statusCode ?? 0))")
        }
        return obj
    }

    private func web(_ path: String, _ extra: [String: Any]) async throws -> [String: Any] {
        let v = webVersion
        return try await call(path, extra, client: ["clientName": "WEB", "clientVersion": v, "hl": "vi", "gl": "VN"],
                              clientId: 1, clientVer: v, ua: Self.chromeUA)
    }

    func webCall(_ path: String, _ extra: [String: Any]) async throws -> [String: Any] { try await web(path, extra) }

    // MARK: search
    struct Page { var videos: [VideoItem] = []; var channels: [ChannelItem] = []; var next: String? }

    struct SearchFilter: Equatable {
        var sort = 0      // 0 relevance, 3 date, 4 views, 2 rating
        var date = 0      // 1 hour, 2 today, 3 week, 4 month, 5 year
        var duration = 0  // 1 <4m, 3 4-20m, 2 >20m
        var channelsOnly = false
        var isDefault: Bool { sort == 0 && date == 0 && duration == 0 }
    }

    static func searchParams(_ f: SearchFilter) -> String {
        var inner = Data()
        if f.date > 0 { inner += [0x08, UInt8(f.date)] }
        inner += [0x10, f.channelsOnly ? 2 : 1]
        if f.duration > 0 { inner += [0x18, UInt8(f.duration)] }
        var d = Data()
        if f.sort > 0 { d += [0x08, UInt8(f.sort)] }
        d += [0x12, UInt8(inner.count)]; d += inner
        return d.base64EncodedString()
    }

    func search(_ q: String, filter: SearchFilter = .init(), continuation: String? = nil) async throws -> Page {
        var body: [String: Any] = [:]
        if let c = continuation { body["continuation"] = c } else { body["query"] = q; body["params"] = Self.searchParams(filter) }
        var r = try await web("search", body)
        var page = Parser.parse(r)
        // search shows some channels/videos only on the second request; keep it simple
        if page.videos.isEmpty && page.channels.isEmpty && continuation == nil && !visitor.isEmpty {
            await warmup(force: true)
            r = try await web("search", body); page = Parser.parse(r)
        }
        return page
    }

    func suggestions(_ q: String) async -> [String] {
        guard !q.isEmpty, var comps = URLComponents(string: "https://suggestqueries.google.com/complete/search") else { return [] }
        comps.queryItems = [.init(name: "client", value: "firefox"), .init(name: "ds", value: "yt"), .init(name: "hl", value: "vi"), .init(name: "q", value: q)]
        guard let url = comps.url, let (data, _) = try? await session.data(from: url),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [Any], arr.count > 1, let list = arr[1] as? [String] else { return [] }
        return Array(list.prefix(8))
    }

    // MARK: channel
    struct ChannelPage { var channel: ChannelItem; var page: Page }

    func channel(_ id: String) async throws -> ChannelPage {
        let r = try await web("browse", ["browseId": id, "params": "EgZ2aWRlb3PyBgQKAjoA"])
        var ch = Parser.channelHeader(r, id: id)
        if ch.name.isEmpty { ch.name = id }
        return ChannelPage(channel: ch, page: Parser.parse(r))
    }

    func more(_ token: String, via: String = "browse") async throws -> Page {
        Parser.parse(try await web(via, ["continuation": token]))
    }

    // MARK: related
    func related(_ videoId: String) async throws -> Page {
        Parser.parse(try await web("next", ["videoId": videoId]))
    }

    // MARK: player
    func player(_ videoId: String) async throws -> PlayInfo {
        var r = try await playerCall(videoId, visionos: true)
        var status = (r["playabilityStatus"] as? [String: Any])?["status"] as? String
        if Self.isBotCheck(r) {
            await replaceFlaggedIdentity(preferring: (r["responseContext"] as? [String: Any])?["visitorData"] as? String)
            try? await Task.sleep(nanoseconds: 600_000_000)   // don't hammer: the retry and fallbacks below follow back-to-back
            r = try await playerCall(videoId, visionos: true)
            status = (r["playabilityStatus"] as? [String: Any])?["status"] as? String
        }
        var sd = r["streamingData"] as? [String: Any]
        var hlsUA = Self.visionUA
        if status != "OK" || sd?["hlsManifestUrl"] == nil,
           let rp = try? await playerCallProducer(videoId), (rp["playabilityStatus"] as? [String: Any])?["status"] as? String == "OK",
           let psd = rp["streamingData"] as? [String: Any], psd["hlsManifestUrl"] != nil {
            // "Made for kids" videos are UNPLAYABLE for VISIONOS (and IOS has no HLS for them). The IOS_PRODUCER client — what yt-dlp
            // falls back to — returns an HLS manifest up to 1080p, no JS, no PO token.
            r = rp; sd = psd; status = "OK"; hlsUA = Self.producerUA
        }
        if status != "OK" || (sd?["hlsManifestUrl"] == nil) {
            // second chance: iOS client (adaptive mp4 URLs)
            if let r2 = try? await playerCall(videoId, visionos: false), (r2["playabilityStatus"] as? [String: Any])?["status"] as? String == "OK" {
                if status != "OK" || sd == nil { r = r2; sd = r2["streamingData"] as? [String: Any]; status = "OK" }
                else if sd?["hlsManifestUrl"] == nil { sd = r2["streamingData"] as? [String: Any]; r["streamingData"] = sd }
            }
        }
        guard status == "OK", let sd = sd else {
            let ps = r["playabilityStatus"] as? [String: Any]
            let why: String
            if Self.isBotCheck(r) {
                // Still refused after a fresh identity and every fallback client: forget it so the next attempt (or launch) starts clean.
                forgetIdentity()
                why = "YouTube đang yêu cầu xác minh thiết bị (chống bot). Ứng dụng đã đổi Visitor ID và thử lại nhưng vẫn bị từ chối. Hãy thử phát lại (sẽ dùng định danh mới), hoặc chờ vài phút / đổi mạng."
            } else {
                why = (ps?["reason"] as? String) ?? (ps?["status"] as? String) ?? "Không phát được video"
            }
            throw AppError.msg(why)
        }
        let vd = r["videoDetails"] as? [String: Any] ?? [:]
        let desc = vd["shortDescription"] as? String ?? ""
        var info = PlayInfo(id: videoId, title: vd["title"] as? String ?? "", channel: vd["author"] as? String ?? "",
                            channelId: vd["channelId"] as? String ?? "", duration: Int(vd["lengthSeconds"] as? String ?? "") ?? 0,
                            description: desc, live: (vd["isLive"] as? Bool) ?? false, hls: nil, fallbackVideo: nil, fallbackAudio: nil,
                            chapters: Self.chapters(desc), userAgent: hlsUA)
        if let h = sd["hlsManifestUrl"] as? String { info.hls = URL(string: h) }
        if info.hls == nil, let m = await androidMuxed(videoId) {
            // Kids / restricted videos have no HLS. The IOS adaptive URLs (itag 137/140) are unusable without a PO token: AVPlayer's
            // open-ended range gets HTTP 403, and even byte-bounded chunks are refused after the first ~5 MB (video) / ~1 MB (audio).
            // The ANDROID client's muxed itag 18 (ratebypass, 360p) streams the whole file.
            info.fallbackVideo = m; info.userAgent = Self.androidUA
        }
        if info.hls == nil && info.fallbackVideo == nil {
            let ad = (sd["adaptiveFormats"] as? [[String: Any]]) ?? []
            let vids = ad.filter { ($0["mimeType"] as? String ?? "").contains("avc1") && $0["url"] != nil }
                .sorted { ($0["height"] as? Int ?? 0) < ($1["height"] as? Int ?? 0) }
            let pick = vids.last { ($0["height"] as? Int ?? 0) <= 1080 }
            let aud = ad.first { ($0["mimeType"] as? String ?? "").contains("mp4a") && ($0["itag"] as? Int) == 140 && $0["url"] != nil }
            if let u = pick?["url"] as? String, let a = aud?["url"] as? String { info.fallbackVideo = URL(string: u); info.fallbackAudio = URL(string: a); info.userAgent = Self.iosUA }
            else if let f = (sd["formats"] as? [[String: Any]])?.last, let u = f["url"] as? String { info.fallbackVideo = URL(string: u); info.userAgent = Self.iosUA }
        }
        if info.hls == nil && info.fallbackVideo == nil { throw AppError.msg("Không có luồng phát khả dụng") }
        return info
    }

    private func playerCallProducer(_ id: String) async throws -> [String: Any] {
        let body: [String: Any] = ["videoId": id, "contentCheckOk": true, "racyCheckOk": true]
        return try await call("player", body, client: ["clientName": "IOS_PRODUCER", "clientVersion": "0.147.945", "deviceMake": "Apple", "deviceModel": "iPhone16,2",
            "userAgent": Self.producerUA, "osName": "iPhone", "osVersion": "18.3.2.22D82", "hl": "vi"],
            clientId: 92, clientVer: "0.147.945", ua: Self.producerUA)
    }

    /// Progressive muxed mp4 (video+audio, usually itag 18) from the ANDROID client; nil if unavailable.
    private func androidMuxed(_ id: String) async -> URL? {
        let body: [String: Any] = ["videoId": id, "contentCheckOk": true, "racyCheckOk": true]
        guard let r = try? await call("player", body, client: ["clientName": "ANDROID", "clientVersion": "20.10.38", "androidSdkVersion": 30,
                                                                  "osName": "Android", "osVersion": "11", "hl": "vi"],
                                      clientId: 3, clientVer: "20.10.38", ua: Self.androidUA),
              (r["playabilityStatus"] as? [String: Any])?["status"] as? String == "OK",
              let fm = (r["streamingData"] as? [String: Any])?["formats"] as? [[String: Any]] else { return nil }
        let pick = fm.first { ($0["itag"] as? Int) == 18 && $0["url"] != nil } ?? fm.last { $0["url"] != nil }
        return (pick?["url"] as? String).flatMap(URL.init(string:))
    }

    private func playerCall(_ id: String, visionos: Bool) async throws -> [String: Any] {
        let body: [String: Any] = ["videoId": id, "contentCheckOk": true, "racyCheckOk": true,
                                   "playbackContext": ["contentPlaybackContext": ["html5Preference": "HTML5_PREF_WANTS"]]]
        if visionos {
            return try await call("player", body, client: ["clientName": "VISIONOS", "clientVersion": "1.02", "deviceMake": "Apple", "deviceModel": "RealityDevice17,1",
                "userAgent": Self.visionUA, "osName": "visionOS", "osVersion": "26.5.23O471", "hl": "vi", "timeZone": "UTC", "utcOffsetMinutes": 0],
                clientId: 101, clientVer: "1.02", ua: Self.visionUA)
        }
        return try await call("player", body, client: ["clientName": "IOS", "clientVersion": "20.10.4", "deviceMake": "Apple", "deviceModel": "iPhone16,2",
            "osName": "iPhone", "osVersion": "18.3.2.22D82", "hl": "vi"], clientId: 5, clientVer: "20.10.4", ua: Self.iosUA)
    }

    /// chapters from the description ("0:00 Intro" lines)
    static func chapters(_ desc: String) -> [Chapter] {
        var out: [Chapter] = []
        for line in desc.split(separator: "\n") {
            let s = line.trimmingCharacters(in: .whitespaces)
            guard let first = s.split(separator: " ", maxSplits: 1).first, first.contains(":") || (first.hasPrefix("(") && first.contains(":")) else { continue }
            let stamp = first.trimmingCharacters(in: CharacterSet(charactersIn: "()[]-–"))
            let parts = stamp.split(separator: ":").map { Double($0) }
            guard parts.count >= 2, parts.count <= 3, !parts.contains(where: { $0 == nil }) else { continue }
            let secs = parts.compactMap { $0 }.reduce(0) { $0 * 60 + $1 }
            let title = s.dropFirst(first.count).trimmingCharacters(in: CharacterSet(charactersIn: " -–—:"))
            if !title.isEmpty { out.append(Chapter(start: secs, title: title)) }
        }
        guard out.count >= 3, out.first?.start == 0 else { return [] }
        return out
    }

    // MARK: plain GETs
    func get(_ url: URL, ua: String = chromeUA) async throws -> Data {
        var req = URLRequest(url: url); req.setValue(ua, forHTTPHeaderField: "User-Agent")
        return try await session.data(for: req).0
    }
}
