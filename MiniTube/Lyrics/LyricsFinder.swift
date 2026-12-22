// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Y Pham
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.

import Foundation

struct ScoredCandidate: Equatable {
    var candidate: LyricsCandidate
    var score: Double
    var titleEvidence: Double
    var artistEvidence: Double
    var durationDelta: Double?
    var durationTolerance: Double
    var durationMismatch: Bool
    var variantConflict: Bool
    var confident: Bool
}

struct LyricsMatchResult {
    var identification: TrackIdentification
    /// Set only when the match is confident enough to show without asking the user.
    var best: LyricsCandidate?
    /// Plausible alternatives (best first) for manual selection.
    var ranked: [ScoredCandidate]
    /// Set when providers failed and nothing was found, so the UI can offer retry instead of "no lyrics".
    var error: String?
}

/// Finds lyrics for a video by trying several hypotheses about the song and scoring every result
/// against the video's own title/channel (not against one guessed split), so a wrong
/// "Artist - Title" orientation cannot hide the right track.
struct LyricsFinder {
    var providers: [LyricsProvider]
    /// Max exact/structured lookups per phase, keeps request volume polite.
    var maxGuessesPerPhase = 2
    var maxConcurrent = 2

    init(providers: [LyricsProvider] = [LRCLIBProvider()]) { self.providers = providers }

    func find(_ video: VideoInfo, extraQuery: (title: String, artist: String)? = nil) async -> LyricsMatchResult {
        var ident = TrackIdentifier.identify(video)
        if let extra = extraQuery {
            // Manual correction from the user outranks every automatic guess.
            ident.kind = .track
            ident.guesses.insert(TrackGuess(title: extra.title, artist: extra.artist, prior: 1.0, origin: .description), at: 0)
            ident.cleanedTitle = [extra.artist, extra.title].filter { !$0.isEmpty }.joined(separator: " ")
        }
        guard ident.kind == .track else {
            return LyricsMatchResult(identification: ident, best: nil, ranked: [], error: nil)
        }

        var pool = [String: LyricsCandidate]()
        var errors = [String]()
        func absorb(_ r: Result<[LyricsCandidate], Error>) {
            switch r {
            case .success(let list): for c in list { pool[c.id] = c }
            case .failure(let e): if !(e is CancellationError) { errors.append(e.localizedDescription) }
            }
        }

        // Phase 1: exact lookups + structured search for the best guesses.
        let top = Array(ident.guesses.prefix(maxGuessesPerPhase))
        for r in await run(phase1Tasks(top, video, ident)) { absorb(r) }
        var ranked = rank(Array(pool.values), video: video, ident: ident)
        if let best = Self.bestMatch(ranked) { return done(ident, best, ranked, errors, pool) }

        // Phase 2: title-only searches and free text, which cover wrong splits and unspaced "Title-Artist".
        for r in await run(phase2Tasks(ident, video)) { absorb(r) }
        ranked = rank(Array(pool.values), video: video, ident: ident)
        return done(ident, Self.bestMatch(ranked), ranked, errors, pool)
    }

    // MARK: requests

    private typealias Task = @Sendable () async -> Result<[LyricsCandidate], Error>

    private func phase1Tasks(_ guesses: [TrackGuess], _ video: VideoInfo, _ ident: TrackIdentification) -> [Task] {
        var tasks = [Task]()
        for p in providers {
            for g in guesses where !g.artist.isEmpty {
                tasks.append { await Self.capture { try await p.get(title: g.title, artist: g.artist, duration: video.duration).map { [$0] } ?? [] } }
            }
            if let g = guesses.first { tasks.append { await Self.capture { try await p.search(title: g.title, artist: g.artist) } } }
            let full = ident.cleanedTitle
            if !full.isEmpty { tasks.append { await Self.capture { try await p.searchText(full) } } }
        }
        return tasks
    }

    private func phase2Tasks(_ ident: TrackIdentification, _ video: VideoInfo) -> [Task] {
        var titles = [String]()
        for g in ident.guesses {
            let n = TextNorm.normalize(g.title)
            if !titles.contains(where: { TextNorm.normalize($0) == n }) { titles.append(g.title) }
            if titles.count >= 3 { break }
        }
        var tasks = [Task]()
        for p in providers {
            for t in titles { tasks.append { await Self.capture { try await p.search(title: t, artist: "") } } }
            if let g = ident.guesses.first, !g.artist.isEmpty {
                let q = g.artist + " " + g.title
                tasks.append { await Self.capture { try await p.searchText(q) } }
            }
        }
        return tasks
    }

    private static func capture(_ f: () async throws -> [LyricsCandidate]) async -> Result<[LyricsCandidate], Error> {
        do { return .success(try await f()) } catch { return .failure(error) }
    }

    /// Runs at most `maxConcurrent` requests at once; LRCLIB rate-limits bursts.
    private func run(_ tasks: [Task]) async -> [Result<[LyricsCandidate], Error>] {
        await withTaskGroup(of: Result<[LyricsCandidate], Error>.self) { group in
            var out = [Result<[LyricsCandidate], Error>]()
            var next = 0
            func startNext() { if next < tasks.count { let t = tasks[next]; next += 1; group.addTask { await t() } } }
            for _ in 0..<min(maxConcurrent, tasks.count) { startNext() }
            for await r in group { out.append(r); startNext() }
            return out
        }
    }

    private func done(_ ident: TrackIdentification, _ best: LyricsCandidate?, _ ranked: [ScoredCandidate],
                      _ errors: [String], _ pool: [String: LyricsCandidate]) -> LyricsMatchResult {
        let err = pool.isEmpty && !errors.isEmpty ? errors[0] : nil
        return LyricsMatchResult(identification: ident, best: best, ranked: ranked.filter(Self.plausible), error: err)
    }

    // MARK: scoring

    /// Track name without version tags and without the artist's own name ("Artist - Title (Official Video)" rows).
    static func coreTitle(_ trackName: String, artist: String) -> String {
        let stripped = TrackIdentifier.preprocess(trackName).stripped
        let artists = TrackIdentifier.splitNames(artist) + [artist]
        let segs = TrackIdentifier.splitSegments(stripped).filter { seg in
            !artists.contains { a in
                let c1 = TextNorm.compact(seg), c2 = TextNorm.compact(a)
                return !c2.isEmpty && (c1 == c2 || TrackIdentifier.similarity(seg, a) >= 0.85)
            }
        }
        let core = segs.joined(separator: " - ")
        return core.isEmpty ? (stripped.isEmpty ? trackName : stripped) : core
    }

    func rank(_ candidates: [LyricsCandidate], video: VideoInfo, ident: TrackIdentification) -> [ScoredCandidate] {
        candidates.filter { $0.hasAnyLyrics }.map { Self.score($0, video: video, ident: ident) }.sorted {
            if abs($0.score - $1.score) > 0.0001 { return $0.score > $1.score }
            return ($0.durationDelta ?? .infinity) < ($1.durationDelta ?? .infinity)
        }
    }

    /// Fraction of the candidate's tokens that appear in `text` (token set), 1 when the phrase appears verbatim.
    static func coverage(of phrase: String, in textNorm: String) -> Double {
        let p = TextNorm.normalize(phrase)
        guard !p.isEmpty else { return 0 }
        if (" " + textNorm + " ").contains(" " + p + " ") { return 1 }
        let tt = Set(textNorm.split(separator: " "))
        let pt = p.split(separator: " ")
        return Double(pt.filter(tt.contains).count) / Double(pt.count)
    }

    static func score(_ c: LyricsCandidate, video: VideoInfo, ident: TrackIdentification) -> ScoredCandidate {
        let titleText = TextNorm.normalize(ident.cleanedTitle + " " + video.title)
        let channelNorm = TextNorm.normalize(ident.channelArtist)
        let haystack = titleText + " " + channelNorm
        let haystackCompact = haystack.replacingOccurrences(of: " ", with: "")

        // Track name: drop bracketed version tags before comparing ("Lạc Trôi (Live)").
        let trackCore = coreTitle(c.trackName, artist: c.artistName)
        var titleEv = coverage(of: trackCore, in: titleText)

        // Artist: any listed artist found in title/channel (also compact: "TheWeekndVEVO").
        let artistParts = TrackIdentifier.splitNames(c.artistName)
        var artistEv = 0.5
        if !artistParts.isEmpty {
            artistEv = artistParts.map { part -> Double in
                var best = coverage(of: part, in: haystack)
                let compact = TextNorm.compact(part)
                if compact.count >= 4, haystackCompact.contains(compact) { best = 1 }
                return best
            }.max() ?? 0
        }

        // Evidence from explicit guesses (e.g. description metadata) can rescue odd spellings.
        for g in ident.guesses where g.prior >= 0.85 {
            let t = TrackIdentifier.similarity(g.title, trackCore)
            let a = g.artist.isEmpty ? 0.5 : max(TrackIdentifier.similarity(g.artist, c.artistName),
                                                  artistParts.map { TrackIdentifier.similarity(g.artist, $0) }.max() ?? 0)
            if t >= 0.9 { titleEv = max(titleEv, t * g.prior) ; artistEv = max(artistEv, a * g.prior) }
        }

        // Duration
        var delta: Double?
        var tol = 0.0
        var mismatch = false
        var durScore = 0.5
        if video.duration > 0, c.duration > 0 {
            let d = abs(video.duration - c.duration)
            delta = d
            tol = max(6.0, min(15.0, video.duration * 0.06))
            if d > tol { mismatch = true; durScore = 0 } else { durScore = max(0.6, 1 - d / (tol * 2.5)) }
        }

        // Recording variants must agree (live/remix/cover/... vs studio).
        let candVariants = TrackIdentifier.preprocess(c.trackName + " " + (c.albumName ?? "")).variants
        let conflict = candVariants != ident.variants

        var total = 0.55 * titleEv + 0.30 * artistEv + 0.15 * durScore
        if mismatch { total *= 0.6 }
        if conflict { total -= 0.2 }

        // Very short names ("Perfect", "Sakura") match almost any title: demand artist proof.
        let coreTokens = TextNorm.tokens(trackCore)
        let shortName = coreTokens.count <= 1 && (coreTokens.first?.count ?? 0) < 8
        let artistNeeded = shortName ? 0.8 : 0.6
        let hasArtistInfo = !ident.channelArtist.isEmpty || ident.guesses.contains { !$0.artist.isEmpty }
        let artistOK = artistEv >= artistNeeded || (!hasArtistInfo && !shortName && artistEv >= 0.5)
        let confident = !mismatch && !conflict && titleEv >= 0.85 && artistOK && total >= 0.8
        return ScoredCandidate(candidate: c, score: total, titleEvidence: titleEv, artistEvidence: artistEv, durationDelta: delta,
                               durationTolerance: tol, durationMismatch: mismatch, variantConflict: conflict, confident: confident)
    }

    /// Worth listing for manual choice. Includes the original song for remixes/covers/live videos
    /// (title and artist fit, but version or length differs) so the user can still pick it.
    static func plausible(_ s: ScoredCandidate) -> Bool {
        (s.score >= 0.45 && s.titleEvidence >= 0.75) || (s.titleEvidence >= 0.85 && s.artistEvidence >= 0.6)
    }

    // MARK: choosing

    /// Auto-select only when the top result is confident and no recording of a *different length* competes closely.
    /// Rows with the same duration that also fit the video are duplicates (LRCLIB has many, often mis-tagged):
    /// they carry the same lyrics and timing, so the best-featured one is used without bothering the user.
    static func bestMatch(_ ranked: [ScoredCandidate]) -> LyricsCandidate? {
        guard let top = ranked.first, top.confident else { return nil }
        let close = ranked.dropFirst().filter { $0.confident && $0.score > top.score - 0.06 }
        func sameLength(_ o: ScoredCandidate) -> Bool {
            top.candidate.duration > 0 && o.candidate.duration > 0 && abs(top.candidate.duration - o.candidate.duration) <= 3
        }
        let same = close.filter(sameLength)
        let different = close.filter { !sameLength($0) }
        if !different.isEmpty {
            guard let topDelta = top.durationDelta, topDelta <= max(3, top.durationTolerance * 0.5),
                  different.allSatisfy({ ($0.durationDelta ?? .infinity) >= topDelta + 2 }) else { return nil }
        }
        return ([top] + same).map(\.candidate).reduce(top.candidate) { prefers($1, over: $0) ? $1 : $0 }
    }

    /// Among duplicates: word-synced > line-synced > plain; real lyrics over instrumental; stable by id.
    static func prefers(_ a: LyricsCandidate, over b: LyricsCandidate) -> Bool {
        if a.hasAnyLyrics != b.hasAnyLyrics { return a.hasAnyLyrics }
        if a.instrumental != b.instrumental { return !a.instrumental }
        if a.hasWordSync != b.hasWordSync { return a.hasWordSync }
        if a.hasSynced != b.hasSynced { return a.hasSynced }
        if a.hasPlain != b.hasPlain { return a.hasPlain }
        return a.id < b.id
    }
}
