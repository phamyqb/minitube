// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Y Pham
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.

import Foundation

struct VideoItem: Identifiable, Codable, Hashable {
    var id: String
    var title: String
    var channel: String = ""
    var channelId: String = ""
    var duration: Int = 0          // seconds, 0 = unknown
    var viewsText: String = ""
    var publishedText: String = ""
    var live: Bool = false
    var watchedPct: Double = 0     // 0...100, from a signed-in account feed

    static func isValidId(_ s: String) -> Bool {
        s.utf8.count == 11 && s.utf8.allSatisfy { ($0 >= 48 && $0 <= 57) || ($0 >= 65 && $0 <= 90) || ($0 >= 97 && $0 <= 122) || $0 == 45 || $0 == 95 }
    }
    var thumb: URL { URL(string: "https://i.ytimg.com/vi/\(id)/mqdefault.jpg") ?? URL(string: "https://i.ytimg.com/")! }
    var shareURL: URL { URL(string: "https://youtu.be/\(id)") ?? URL(string: "https://youtu.be/")! }
    /// 1280x720 16:9 (no letterbox). Missing on some old videos: `Thumb` falls back to `thumb`.
    var thumbHQ: URL { URL(string: "https://i.ytimg.com/vi/\(id)/hq720.jpg") ?? thumb }
    var subtitleLine: String {
        [channel, viewsText, publishedText].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

struct ChannelItem: Identifiable, Codable, Hashable {
    var id: String                 // UC… browse id
    var name: String
    var avatar: String? = nil
    var handle: String = ""
    var subsText: String = ""
}

struct Chapter: Identifiable, Hashable { var id: Double { start }; var start: Double; var title: String }

struct SponsorSegment: Hashable { var start: Double; var end: Double }

struct PlayInfo {
    var id: String
    var title: String
    var channel: String
    var channelId: String
    var duration: Int
    var description: String
    var live: Bool
    var hls: URL?
    var fallbackVideo: URL?
    var fallbackAudio: URL?
    var chapters: [Chapter]
    var userAgent: String
}

struct Playlist: Identifiable, Codable, Hashable {
    var id = UUID().uuidString
    var name: String
    var videos: [VideoItem] = []
}

struct HistoryEntry: Identifiable, Codable, Hashable {
    var video: VideoItem
    var watchedAt: Date
    var position: Double = 0
    var id: String { video.id }
}

struct DownloadEntry: Identifiable, Codable, Hashable {
    var video: VideoItem
    var relativePath: String?      // relative to home dir once finished
    var done: Bool = false
    var id: String { video.id }
}

struct Chip: Identifiable, Codable, Hashable {
    var id = UUID().uuidString
    var name: String
    var query: String
}

enum AppError: LocalizedError {
    case msg(String)
    var errorDescription: String? { if case .msg(let m) = self { return m }; return nil }
}

// Relative time ("3 ngày trước", "2 weeks ago") -> seconds, for ordering the subscription feed
func relativeAgeSeconds(_ s: String) -> Double {
    let low = s.lowercased()
    let digits = low.filter { $0.isNumber }
    let n = Double(digits) ?? 1
    let units: [(String, Double)] = [("giây", 1), ("second", 1), ("phút", 60), ("minute", 60), ("giờ", 3600), ("hour", 3600),
        ("ngày", 86400), ("day", 86400), ("tuần", 604800), ("week", 604800), ("tháng", 2_592_000), ("month", 2_592_000),
        ("năm", 31_536_000), ("year", 31_536_000)]
    for (k, v) in units where low.contains(k) { return n * v }
    return 1e12
}

extension String {
    /// lowercase, diacritics removed (đ -> d): used for banned-word matching
    var folded: String {
        let s = self.replacingOccurrences(of: "đ", with: "d").replacingOccurrences(of: "Đ", with: "D")
        return s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi")).lowercased()
    }
}

func formatDuration(_ s: Int) -> String {
    let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
}
