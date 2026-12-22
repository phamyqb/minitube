// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Y Pham
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.

import Foundation
import Combine

/// Owns lyrics state for the video being played: finding, manual correction, remembered choices and sync offset.
@MainActor
final class LyricsStore: ObservableObject {
    static let shared = LyricsStore()

    enum Phase: Equatable { case idle, loading, loaded, choose, empty, failed(String) }

    /// A remembered selection for one video (automatic or chosen by the user).
    struct Saved: Codable, Equatable {
        var candidate: LyricsCandidate
        var offsetMs: Int
        var manual: Bool
        var savedAt: Date
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var parsed = ParsedLyrics()
    @Published private(set) var current: LyricsCandidate?
    @Published private(set) var choices: [ScoredCandidate] = []
    @Published private(set) var offsetMs = 0
    @Published private(set) var videoId = ""
    /// Best guess of "title"/"artist" to prefill manual search with.
    @Published private(set) var suggestedTitle = ""
    @Published private(set) var suggestedArtist = ""
    @Published private(set) var looksLikeCompilation = false

    let sync = LyricsSynchronizer()
    var finder: LyricsFinder
    private weak var player: PlayerModel?
    private var saved: [String: Saved]
    private var task: Task<Void, Never>?
    private let fileName: String
    private static let maxSaved = 300
    static let maxOffsetMs = 10_000

    init(finder: LyricsFinder = LyricsFinder(), fileName: String = "lyrics-choices.json") {
        self.finder = finder
        self.fileName = fileName
        self.saved = Persist.load(fileName, as: [String: Saved].self) ?? [:]
    }

    func attach(player: PlayerModel) {
        guard self.player == nil else { return }
        self.player = player
        sync.attach(player: player)
    }

    // MARK: loading

    /// Loads lyrics for `video`. A remembered choice is used immediately; otherwise the finder runs.
    func load(_ video: VideoInfo, force: Bool = false) {
        if !force, video.id == videoId, phase != .idle, !isFailed { return }
        task?.cancel()
        reset(for: video.id)
        if !force, let s = saved[video.id] {
            apply(s.candidate, offsetMs: s.offsetMs, persist: false, manual: s.manual)
            return
        }
        phase = .loading
        task = Task { [weak self] in
            guard let self else { return }
            let res = await self.finder.find(video)
            guard !Task.isCancelled, self.videoId == video.id else { return }
            self.absorb(res, manual: false)
        }
    }

    /// Manual correction: search for what the user typed (the video's own metadata is still used for scoring length/variant).
    func search(_ video: VideoInfo, title: String, artist: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let a = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        task?.cancel()
        choices = []
        phase = .loading
        let keepId = video.id
        task = Task { [weak self] in
            guard let self else { return }
            let res = await self.finder.find(video, extraQuery: (t, a))
            guard !Task.isCancelled, self.videoId == keepId else { return }
            self.absorb(res, manual: true)
        }
    }

    /// Lists alternatives for the current video without discarding what is shown until the user picks one.
    func showAlternatives(_ video: VideoInfo) {
        task?.cancel()
        let previous = current
        phase = .loading
        task = Task { [weak self] in
            guard let self else { return }
            let res = await self.finder.find(video)
            guard !Task.isCancelled, self.videoId == video.id else { return }
            self.choices = res.ranked
            if self.choices.isEmpty, let previous { self.apply(previous, offsetMs: self.offsetMs, persist: false, manual: true) }
            else { self.phase = self.choices.isEmpty ? .empty : .choose }
        }
    }

    func select(_ c: LyricsCandidate) {
        apply(c, offsetMs: offsetMs, persist: true, manual: true)
    }

    func retry(_ video: VideoInfo) { load(video, force: true) }

    func setOffset(ms: Int) {
        offsetMs = max(-Self.maxOffsetMs, min(Self.maxOffsetMs, ms))
        sync.setOffset(Double(offsetMs) / 1000)
        if var s = saved[videoId] { s.offsetMs = offsetMs; saved[videoId] = s; persist() }
    }

    /// Seeks the player so that `line` is heard now (lyric time = playback time - offset).
    func seek(to line: LyricLine) {
        player?.seek(line.start + Double(offsetMs) / 1000)
    }

    func forgetCurrent() {
        saved[videoId] = nil
        persist()
    }

    // MARK: internals

    private var isFailed: Bool { if case .failed = phase { return true } else { return false } }

    private func reset(for id: String) {
        videoId = id
        parsed = ParsedLyrics()
        current = nil
        choices = []
        offsetMs = 0
        looksLikeCompilation = false
        suggestedTitle = ""
        suggestedArtist = ""
        sync.reset()
    }

    private func absorb(_ res: LyricsMatchResult, manual: Bool) {
        if let g = res.identification.guesses.first {
            suggestedTitle = g.title
            suggestedArtist = g.artist
        } else {
            suggestedTitle = res.identification.cleanedTitle
        }
        looksLikeCompilation = res.identification.kind == .compilation
        choices = res.ranked
        if let best = res.best, !(manual && res.ranked.count > 1) {
            apply(best, offsetMs: offsetMs, persist: true, manual: manual)
        } else if let err = res.error {
            phase = .failed(err)
        } else {
            phase = res.ranked.isEmpty ? .empty : .choose
        }
    }

    private func apply(_ c: LyricsCandidate, offsetMs: Int, persist save: Bool, manual: Bool) {
        let p = LRCParser.parse(synced: c.syncedLyrics, plain: c.plainLyrics, lyricsfile: c.lyricsfile, duration: c.duration)
        current = c
        parsed = p
        self.offsetMs = offsetMs
        sync.setLines(p.lines)
        sync.setOffset(Double(offsetMs) / 1000)
        phase = .loaded
        if save {
            saved[videoId] = Saved(candidate: c, offsetMs: offsetMs, manual: manual, savedAt: Date())
            persist()
        }
    }

    private func persist() {
        if saved.count > Self.maxSaved {
            let keep = saved.sorted { $0.value.savedAt > $1.value.savedAt }.prefix(Self.maxSaved)
            saved = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
        }
        Persist.save(saved, fileName)
    }
}

extension PlayerModel {
    /// Metadata of the video being played, in the form the lyrics finder wants. nil until the stream info has arrived.
    var lyricsVideoInfo: VideoInfo? {
        guard let v = video, let i = info, i.id == v.id else { return nil }
        return VideoInfo(id: v.id, title: i.title.isEmpty ? v.title : i.title, channel: i.channel.isEmpty ? v.channel : i.channel,
                         description: i.description, duration: Double(i.duration > 0 ? i.duration : v.duration))
    }
}
