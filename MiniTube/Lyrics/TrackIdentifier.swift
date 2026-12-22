// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Y Pham
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.

import Foundation

/// Text helpers shared by identification and scoring.
enum TextNorm {
    /// Lowercase, strip diacritics (incl. Vietnamese đ), keep letters/digits only, single spaces.
    static func normalize(_ s: String) -> String {
        let folded = s.replacingOccurrences(of: "đ", with: "d").replacingOccurrences(of: "Đ", with: "d")
            .folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        var out = String.UnicodeScalarView()
        for u in folded.lowercased().unicodeScalars {
            out.append(CharacterSet.alphanumerics.contains(u) ? u : " ")
        }
        return String(out).split(separator: " ").joined(separator: " ")
    }

    static func tokens(_ s: String) -> [String] { normalize(s).split(separator: " ").map(String.init) }
    static func compact(_ s: String) -> String { normalize(s).replacingOccurrences(of: " ", with: "") }
}

/// Differences that make a different recording from the studio original (lyrics timing may not fit).
enum RecordingVariant: String, CaseIterable {
    case live, remix, cover, acoustic, instrumental, slowed
}

/// One hypothesis about what song the video is.
struct TrackGuess: Equatable {
    enum Origin: String { case description, quoted, titleSplit, titleOnly }
    var title: String
    var artist: String   // may be empty when unknown
    var prior: Double    // 0...1
    var origin: Origin
}

struct TrackIdentification: Equatable {
    enum Kind: Equatable { case track, compilation }
    var kind: Kind
    var guesses: [TrackGuess]
    /// Title with noise removed but otherwise intact; used for free-text search and coverage scoring.
    var cleanedTitle: String
    var channelArtist: String
    var variants: Set<RecordingVariant>
    var isKaraoke: Bool
    var featured: [String]
}

/// Turns messy YouTube metadata into ranked "title + artist" guesses.
enum TrackIdentifier {

    // MARK: public

    static func identify(_ video: VideoInfo) -> TrackIdentification {
        let channelArtist = cleanArtist(video.channel)
        let channelIsGeneric = isGenericChannel(video.channel)
        let pre = preprocess(video.title)

        let kind: TrackIdentification.Kind = isCompilation(title: video.title, duration: video.duration) ? .compilation : .track
        var out = TrackIdentification(kind: kind, guesses: [], cleanedTitle: pre.clean, channelArtist: channelArtist,
                                      variants: pre.variants, isKaraoke: pre.karaoke, featured: pre.feats)
        guard kind == .track else { return out }

        var guesses = [TrackGuess]()

        // 1. Description: auto-generated "Topic" uploads and many label uploads state the song explicitly.
        guesses += descriptionGuesses(video.description)

        // 2. Quoted title: `BLACKPINK - 'How You Like That' M/V`
        let q = extractQuoted(pre.stripped)
        if let quoted = q.quoted {
            let rest = splitSegments(q.rest).first(where: { !isNoise($0) }) ?? ""
            let artist = rest.isEmpty ? (channelIsGeneric ? "" : channelArtist) : stripFeat(rest).main
            guesses.append(TrackGuess(title: quoted, artist: artist, prior: 0.85, origin: .quoted))
        }

        // 3. Segments split on "-", "|", ...
        let segments = splitSegments(pre.stripped).map { stripFeat($0).main }.filter { !$0.isEmpty }
        let chanNorm = TextNorm.normalize(channelArtist)
        let chanCompact = TextNorm.compact(channelArtist)
        func matchesChannel(_ seg: String) -> Bool {
            guard !chanNorm.isEmpty, !channelIsGeneric else { return false }
            let n = TextNorm.normalize(seg), c = TextNorm.compact(seg)
            if n.isEmpty { return false }
            return n == chanNorm || c == chanCompact
                || (c.count >= 4 && chanCompact.count >= 4 && (chanCompact.contains(c) || c.contains(chanCompact)))
                || similarity(n, chanNorm) >= 0.8
        }
        let limited = Array(segments.prefix(4))
        if limited.count == 1 {
            let t = limited[0]
            if !channelIsGeneric && !chanNorm.isEmpty && !matchesChannel(t) {
                guesses.append(TrackGuess(title: t, artist: channelArtist, prior: 0.55, origin: .titleOnly))
            }
            guesses.append(TrackGuess(title: t, artist: "", prior: 0.45, origin: .titleOnly))
        } else if limited.count >= 2 {
            for i in limited.indices {
                for j in limited.indices where i != j {
                    // i = title, j = artist
                    var p = 0.4
                    if i == 0 && j == 1 { p = 0.5 }        // "Title - Artist"
                    if i == 1 && j == 0 { p = 0.58 }       // "Artist - Title" (most common)
                    if matchesChannel(limited[j]) { p += 0.3 }
                    if matchesChannel(limited[i]) { p -= 0.2 }
                    guesses.append(TrackGuess(title: limited[i], artist: limited[j], prior: min(0.95, p), origin: .titleSplit))
                }
            }
            // Title alone, channel (if a real artist) as artist.
            if !channelIsGeneric, !chanNorm.isEmpty {
                for s in limited where !matchesChannel(s) {
                    guesses.append(TrackGuess(title: s, artist: channelArtist, prior: 0.42, origin: .titleOnly))
                }
            }
        }

        // 4. Same, with parenthetical translations kept ("ĐỪNG HỎI EM (DON'T ASK ME)" → both forms exist on LRCLIB).
        out.guesses = dedupe(guesses.sorted { $0.prior > $1.prior })
        return out
    }

    // MARK: description

    static func descriptionGuesses(_ description: String) -> [TrackGuess] {
        var out = [TrackGuess]()
        let lines = description.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        // "Provided to YouTube by X" / blank / "Title · Artist · Artist"
        if let i = lines.firstIndex(where: { $0.lowercased().hasPrefix("provided to youtube by") }) {
            if let line = lines[(i + 1)...].first(where: { !$0.isEmpty }) {
                let parts = line.components(separatedBy: "·").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                if parts.count >= 2 {
                    out.append(TrackGuess(title: parts[0], artist: parts[1], prior: 1.0, origin: .description))
                }
            }
        }
        // Labelled fields.
        let titleKeys = ["song", "track", "title", "tên bài hát", "bài hát", "ca khúc", "tên ca khúc", "tên bài"]
        let artistKeys = ["artist", "artists", "singer", "performed by", "ca sĩ", "ca sỹ", "trình bày", "thể hiện", "nghệ sĩ", "nghệ sỹ", "performer"]
        var t: String?, a: String?
        for line in lines {
            guard let r = line.firstIndex(where: { $0 == ":" || $0 == "：" }) else { continue }
            let key = String(line[..<r]).trimmingCharacters(in: CharacterSet(charactersIn: " -•*▶►♪♫🎵🎤🎶")).lowercased()
            let val = String(line[line.index(after: r)...]).trimmingCharacters(in: .whitespaces)
            guard !val.isEmpty, val.count < 80 else { continue }
            if t == nil, titleKeys.contains(key) { t = val }
            if a == nil, artistKeys.contains(key) { a = stripFeat(val).main }
        }
        if let t { out.append(TrackGuess(title: preprocess(t).stripped, artist: a ?? "", prior: a == nil ? 0.7 : 0.92, origin: .description)) }
        return out
    }

    // MARK: compilation detection

    static func isCompilation(title: String, duration: Double) -> Bool {
        if duration > 900 { return true }
        let n = " " + TextNorm.normalize(title) + " "
        let phrases = [" tong hop ", " playlist ", " nonstop ", " lien khuc ", " mashup ", " medley ", " full album ", " tuyen tap ",
                       " compilation ", " top 10 ", " top 20 ", " top 30 ", " top 50 ", " top 100 ", " nhung ban ", " nhung ca khuc ",
                       " hay nhat ", " best of ", " non stop "]
        if phrases.contains(where: n.contains) { return true }
        if duration > 600, n.contains(" mix ") || n.contains(" lofi ") { return true }
        return false
    }

    // MARK: title preprocessing

    private static let variantWords: [(RecordingVariant, [String])] = [
        (.live, ["live", "concert", "liveshow", "truc tiep", "live at", "live in"]),
        (.remix, ["remix", "bootleg", "dj", "edm"]),
        (.cover, ["cover"]),
        (.acoustic, ["acoustic", "unplugged"]),
        (.instrumental, ["guitar", "piano", "fingerstyle", "saxophone", "violin", "instrumental", "solo", "orchestra", "ukulele", "inst", "off vocal", "no vocals", "backing track"]),
        (.slowed, ["slowed", "reverb", "nightcore", "sped up", "speed up", "8d"]),
    ]

    /// Words that never belong to a song title when found in a bracket or on the edge of a segment.
    static let noiseTokens: Set<String> = [
        "official", "video", "videos", "audio", "lyric", "lyrics", "visualizer", "visualiser", "music", "mv", "m", "v",
        "hd", "fhd", "4k", "8k", "hq", "color", "colour", "coded", "vietsub", "engsub", "eng", "english", "sub", "subs",
        "version", "topic", "clip", "full", "lyricvideo", "musicvideo", "karaoke", "kara", "beat", "tone", "nam", "nu",
        "phoi", "chuan", "remastered", "remaster", "quality", "performance", "dance", "teaser", "trailer", "goc", "ha",
        "tong", "de", "hat", "tiktok", "trend", "hot", "viral", "premiere", "ost", "mp3", "lofi",
    ]

    /// If any of these appears inside brackets, the whole bracket is dropped from the title.
    private static let bracketNoise: Set<String> = [
        "official", "video", "audio", "lyric", "lyrics", "visualizer", "visualiser", "music", "mv", "m", "hd", "fhd", "4k", "8k", "hq",
        "color", "colour", "coded", "vietsub", "engsub", "eng", "english", "sub", "subs", "version", "topic", "clip", "lyricvideo",
        "musicvideo", "karaoke", "kara", "beat", "tone", "quality", "performance", "dance", "teaser", "trailer", "remastered",
        "remaster", "premiere", "tiktok", "viral", "ost", "mp3",
    ]

    /// Strong edge noise safe to trim without damaging real title words.
    private static let edgeNoise: Set<String> = [
        "official", "video", "audio", "lyric", "lyrics", "visualizer", "visualiser", "mv", "m", "v", "hd", "fhd", "4k", "8k", "hq",
        "vietsub", "engsub", "karaoke", "kara", "beat", "lyricvideo", "musicvideo", "remastered", "premiere", "music",
    ]

    struct Pre {
        var clean: String       // noise removed, informative brackets kept
        var stripped: String    // noise removed, all brackets removed
        var feats: [String]
        var variants: Set<RecordingVariant>
        var karaoke: Bool
    }

    static func preprocess(_ raw: String) -> Pre {
        var s = raw
        s = s.replacingOccurrences(of: #"#\S+"#, with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: #"[\u{1F000}-\u{1FFFF}\u{2600}-\u{27BF}♪♫♬★☆•●▶►]"#, with: " ", options: .regularExpression)

        let folded = " " + TextNorm.normalize(s) + " "
        var variants = Set<RecordingVariant>()
        for (v, words) in variantWords where words.contains(where: { folded.contains(" " + $0 + " ") }) { variants.insert(v) }
        let karaoke = folded.contains(" karaoke ") || folded.contains(" beat ") || folded.contains(" kara ")

        var feats = [String]()
        let bracket = try! NSRegularExpression(pattern: #"[\(\[\{【（「『《〈<][^\)\]\}】）」』》〉>]*[\)\]\}】）」』》〉>]"#)
        let ns = s as NSString
        var keepInner = s      // noise brackets dropped, informative brackets unwrapped
        var stripped = s       // every bracket dropped
        for m in bracket.matches(in: s, range: NSRange(location: 0, length: ns.length)).reversed() {
            let inner = String(ns.substring(with: m.range).dropFirst().dropLast())
            let words = TextNorm.tokens(inner)
            let isFeat = words.first.map { ["ft", "feat", "featuring", "prod", "x"].contains($0) } ?? false
            if isFeat { feats.append(contentsOf: splitNames(inner)) }
            let noisy = words.isEmpty || isFeat
                || words.contains(where: { bracketNoise.contains($0) })
                || words.allSatisfy({ $0.allSatisfy(\.isNumber) })
                || variantWords.contains { $0.1.contains(where: { words.contains($0) }) }
            let r = m.range
            keepInner = (keepInner as NSString).replacingCharacters(in: r, with: noisy ? " " : " " + inner + " ")
            stripped = (stripped as NSString).replacingCharacters(in: r, with: " ")
        }
        keepInner = trimEdges(collapse(keepInner))
        stripped = trimEdges(collapse(stripped))
        return Pre(clean: keepInner, stripped: stripped, feats: feats, variants: variants, karaoke: karaoke)
    }

    private static func collapse(_ s: String) -> String {
        s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }

    /// Trim noise words from the ends of each separator-delimited segment and drop empty / pure-noise segments.
    private static func trimEdges(_ s: String) -> String {
        let segs = splitSegments(s)
        guard !segs.isEmpty else { return s.trimmingCharacters(in: .whitespaces) }
        return segs.joined(separator: " - ")
    }

    // MARK: segments

    static func isNoise(_ seg: String) -> Bool {
        let t = TextNorm.tokens(seg)
        return t.isEmpty || t.allSatisfy { noiseTokens.contains($0) }
    }

    /// Splits on spaced dashes/pipes/slashes, trims edge noise, removes pure-noise segments.
    static func splitSegments(_ s: String) -> [String] {
        let pattern = #"\s+[-–—―~/]+\s+|\s*[|｜‖]+\s*|\s*//\s*|\s+:\s+|\s*：\s*"#
        let parts = s.replacingOccurrences(of: pattern, with: "\u{1}", options: .regularExpression)
            .components(separatedBy: "\u{1}")
        var out = [String]()
        for p in parts {
            var words = p.split(separator: " ").map(String.init)
            func isEdge(_ w: String) -> Bool {
                let n = TextNorm.normalize(w)
                return n.isEmpty || edgeNoise.contains(n) || w == "M/V" || w.lowercased() == "m/v"
            }
            while let f = words.first, isEdge(f), words.count > 1 { words.removeFirst() }
            while let l = words.last, isEdge(l), words.count > 1 { words.removeLast() }
            let seg = words.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " \t-–—|:~.,"))
            if !seg.isEmpty, !isNoise(seg) { out.append(seg) }
        }
        return out
    }

    static func extractQuoted(_ s: String) -> (quoted: String?, rest: String) {
        let pairs: [(String, String)] = [("'", "'"), ("\"", "\""), ("“", "”"), ("‘", "’"), ("「", "」"), ("『", "』"), ("《", "》")]
        for (o, c) in pairs {
            guard let a = s.range(of: o), let b = s.range(of: c, range: a.upperBound..<s.endIndex) else { continue }
            let inner = String(s[a.upperBound..<b.lowerBound]).trimmingCharacters(in: .whitespaces)
            // Avoid apostrophes inside words ("Don't Ask") being treated as quotes.
            if o == "'", a.lowerBound > s.startIndex, s[s.index(before: a.lowerBound)].isLetter { continue }
            guard inner.count >= 2 else { continue }
            let rest = String(s[..<a.lowerBound]) + " " + String(s[b.upperBound...])
            return (inner, collapse(rest).trimmingCharacters(in: .whitespaces))
        }
        return (nil, s)
    }

    // MARK: featuring

    static func stripFeat(_ s: String) -> (main: String, feats: [String]) {
        let pattern = #"\s+(?:ft\.?|feat\.?|featuring)\s+"#
        guard let r = s.range(of: pattern, options: [.regularExpression, .caseInsensitive]) else {
            return (s.trimmingCharacters(in: .whitespaces), [])
        }
        let main = String(s[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
        return (main, splitNames(String(s[r.upperBound...])))
    }

    static func splitNames(_ s: String) -> [String] {
        var t = s
        for lead in ["ft.", "ft", "feat.", "feat", "featuring", "prod.", "prod"] where t.lowercased().hasPrefix(lead + " ") {
            t = String(t.dropFirst(lead.count))
        }
        return t.replacingOccurrences(of: #"\s*(,|&|/|;|\sx\s|×|\sand\s|\svà\s)\s*"#, with: "|", options: [.regularExpression, .caseInsensitive])
            .split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    // MARK: channel

    static func cleanArtist(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let patterns = [#"\s*-\s*Topic$"#, #"\s*VEVO$"#, #"\s*-\s*Official(?:\s+Artist)?\s+Channel$"#,
                        #"\s+Official(?:\s+Channel|\s+Music|\s+Artist)?$"#, #"\s*-\s*Official$"#, #"\s*\(.*\)$"#]
        for p in patterns {
            if let r = s.range(of: p, options: [.regularExpression, .caseInsensitive]) { s = String(s[..<r.lowerBound]) }
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let genericWords: Set<String> = [
        "youtube", "vevo", "topic", "records", "record", "music", "tv", "channel", "official", "label", "entertainment", "media",
        "networks", "network", "studios", "studio", "productions", "production", "company", "group", "universal", "sony", "warner",
        "atlantic", "interscope", "columbia", "republic", "rca", "capitol", "polydor", "island", "empire", "exclusive", "licensed",
        "distributed", "orchard", "concord", "virgin", "emi", "umg", "wmg", "sme", "lyrics", "lyric", "karaoke", "beat", "nhac",
        "hay", "mix", "chill", "ballad", "viral", "trend", "clouds", "deep", "ocean", "vlog", "songs", "hits", "world", "hub",
    ]

    /// Label, lyric-uploader, or aggregator channels whose name is not the performing artist.
    static func isGenericChannel(_ channel: String) -> Bool {
        let tokens = TextNorm.tokens(cleanArtist(channel))
        if tokens.isEmpty { return true }
        let strong: Set<String> = ["sony", "universal", "warner", "atlantic", "interscope", "columbia", "republic", "rca", "capitol", "polydor", "island", "virgin", "emi", "umg", "wmg", "sme"]
        let specific = tokens.filter { !genericWords.contains($0) && $0.count >= 4 }
        if tokens.contains(where: strong.contains), specific.count <= 1 { return true }
        return tokens.contains(where: genericWords.contains) && specific.isEmpty
    }

    // MARK: similarity

    /// Token Dice coefficient with a containment bonus. Diacritic- and case-insensitive.
    static func similarity(_ a: String, _ b: String) -> Double {
        let na = TextNorm.normalize(a), nb = TextNorm.normalize(b)
        if na.isEmpty || nb.isEmpty { return 0 }
        if na == nb { return 1 }
        let ta = Set(na.split(separator: " ")), tb = Set(nb.split(separator: " "))
        let inter = ta.intersection(tb).count
        var dice = 2 * Double(inter) / Double(ta.count + tb.count)
        if na.contains(nb) || nb.contains(na) {
            let ratio = Double(min(na.count, nb.count)) / Double(max(1, max(na.count, nb.count)))
            if ratio >= 0.45 { dice = max(dice, 0.82 + 0.18 * ratio) }
        }
        return min(1, dice)
    }

    private static func dedupe(_ guesses: [TrackGuess]) -> [TrackGuess] {
        var seen = Set<String>()
        var out = [TrackGuess]()
        for g in guesses {
            let key = TextNorm.normalize(g.title) + "|" + TextNorm.normalize(g.artist)
            if TextNorm.normalize(g.title).isEmpty || !seen.insert(key).inserted { continue }
            out.append(g)
        }
        return out
    }
}
