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
struct LyricsCandidate: Equatable, Hashable, Identifiable {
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
