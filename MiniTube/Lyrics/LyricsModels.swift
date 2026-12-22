// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Y Pham
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.

import Foundation

/// What we know about the video being played.
struct VideoInfo: Equatable {
    var id: String = ""
    var title: String
    var channel: String
    var description: String = ""
    var duration: Double
}

/// One result from a lyrics provider. Provider-neutral so non-LRCLIB sources can fill it too.
struct LyricsCandidate: Codable, Equatable, Hashable, Identifiable {
    var provider: String
    var providerId: String
    var trackName: String
    var artistName: String
    var albumName: String?
    var duration: Double
    var instrumental: Bool = false
    var plainLyrics: String?
    var syncedLyrics: String?
    /// LRCLIB's word-level (karaoke) data, when present.
    var lyricsfile: String?
    var wordSyncFlag: Bool?

    var id: String { provider + ":" + providerId }

    private static func nonEmpty(_ s: String?) -> Bool {
        !(s ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    var hasSynced: Bool { Self.nonEmpty(syncedLyrics) || Self.nonEmpty(lyricsfile) }
    var hasPlain: Bool { Self.nonEmpty(plainLyrics) }
    /// Enhanced LRC carries `<mm:ss.xx>` word tags.
    var hasWordSync: Bool {
        wordSyncFlag == true || Self.nonEmpty(lyricsfile)
            || (syncedLyrics ?? "").range(of: #"<\d{1,3}:\d{1,2}"#, options: .regularExpression) != nil
    }
    var hasAnyLyrics: Bool { instrumental || hasSynced || hasPlain }
}

// MARK: - Parsed lyrics

struct LyricWord: Equatable, Hashable {
    var start: Double
    var end: Double
    var text: String
}

struct LyricLine: Equatable, Hashable, Identifiable {
    var id: Int
    var start: Double
    var end: Double
    var text: String
    var words: [LyricWord] = []
    /// " " for space-separated languages, "" for CJK where word chunks join without spaces.
    var wordSeparator: String = " "
}

struct ParsedLyrics: Equatable {
    var lines: [LyricLine] = []
    var plainLines: [String] = []
    var hasSynced: Bool { !lines.isEmpty }
    var hasWordTiming: Bool { lines.contains { !$0.words.isEmpty } }
}

/// Pure timeline math shared by the synchronizer and tests.
enum LyricsTimeline {
    /// Last line whose start <= time, provided time is still inside that line's range.
    static func lineIndex(at time: Double, in lines: [LyricLine]) -> Int? {
        guard !lines.isEmpty else { return nil }
        var lo = 0, hi = lines.count - 1
        var ans: Int?
        while lo <= hi {
            let mid = (lo + hi) / 2
            if lines[mid].start <= time { ans = mid; lo = mid + 1 } else { hi = mid - 1 }
        }
        guard let idx = ans, time < lines[idx].end - 0.000_001 else { return nil }
        return idx
    }

    static func activeWordIndex(at time: Double, in line: LyricLine) -> Int? {
        guard !line.words.isEmpty else { return nil }
        var lo = 0, hi = line.words.count - 1
        var ans: Int?
        while lo <= hi {
            let mid = (lo + hi) / 2
            if line.words[mid].start <= time { ans = mid; lo = mid + 1 } else { hi = mid - 1 }
        }
        guard let idx = ans, time < line.words[idx].end - 0.000_001 else { return nil }
        return idx
    }

    static func wordProgress(at time: Double, word: LyricWord) -> Double {
        let span = word.end - word.start
        guard span > 0.0001 else { return time >= word.end ? 1 : 0 }
        return min(1, max(0, (time - word.start) / span))
    }
}
