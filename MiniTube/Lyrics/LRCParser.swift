// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Y Pham
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.

import Foundation

/// Parses LRC (line and enhanced word timestamps) and LRCLIB's `lyricsfile` word-synced format.
enum LRCParser {

    /// - Parameters:
    ///   - synced: standard or enhanced LRC, may contain `[offset:ms]`, multiple timestamps and `<mm:ss.xx>` word tags.
    ///   - plain: unsynchronized lyrics used when no synchronized lines exist.
    ///   - lyricsfile: LRCLIB lyricsfile YAML-ish format (word timing, preferred when valid).
    ///   - duration: track duration in seconds, used to close the last line.
    static func parse(synced: String?, plain: String?, lyricsfile: String? = nil, duration: Double? = nil) -> ParsedLyrics {
        let plainLines = parsePlain(plain)
        if let file = lyricsfile, let fileLines = parseLyricsfile(file), !fileLines.isEmpty {
            return ParsedLyrics(lines: finalize(fileLines, duration: duration), plainLines: plainLines)
        }
        let lrc = parseLRC(synced ?? "", duration: duration)
        if !lrc.isEmpty { return ParsedLyrics(lines: lrc, plainLines: plainLines) }
        return ParsedLyrics(lines: [], plainLines: plainLines)
    }

    // MARK: plain text

    static func parsePlain(_ plain: String?) -> [String] {
        guard let plain else { return [] }
        return plain
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    // MARK: LRC

    private struct DraftLine {
        var start: Double
        var text: String
        var words: [DraftWord] = []
        var separator: String = " "
        var end: Double? = nil
    }
    private struct DraftWord {
        var start: Double
        var end: Double?
        var text: String
    }

    static func parseLRC(_ raw: String, duration: Double? = nil) -> [LyricLine] {
        let text = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }

        let offset = parseOffset(in: text)
        var drafts: [DraftLine] = []
        let wordRegex = try! NSRegularExpression(pattern: #"<([^>]+)>"#)

        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("[") else { continue }

            // Consume leading [..] tags.
            var times: [Double] = []
            var cursor = line.startIndex
            var metadataOnly = false
            while cursor < line.endIndex, line[cursor] == "[" {
                guard let close = line[cursor...].firstIndex(of: "]") else { break }
                let tag = String(line[line.index(after: cursor)..<close])
                if let t = parseTimestamp(tag) {
                    times.append(t)
                    cursor = line.index(after: close)
                } else if tag.lowercased().hasPrefix("offset:") {
                    cursor = line.index(after: close)
                } else {
                    // [ti:], [ar:], [by:], ... metadata line
                    metadataOnly = true
                    break
                }
            }
            if metadataOnly || times.isEmpty { continue }

            let rest = String(line[cursor...]).trimmingCharacters(in: .whitespaces)
            guard !rest.isEmpty else { continue }

            // Enhanced LRC word timestamps: <mm:ss.xx>word. Only consume the tags when at
            // least one is a valid timestamp; otherwise keep the literal text.
            let ns = rest as NSString
            let wordMatches = wordRegex.matches(in: rest, range: NSRange(location: 0, length: ns.length))
            var words: [DraftWord] = []
            var lineText = rest
            if !wordMatches.isEmpty {
                var built = ""
                var parsedWords: [DraftWord] = []
                for (i, m) in wordMatches.enumerated() {
                    let tag = ns.substring(with: m.range(at: 1))
                    let segStart = m.range.location + m.range.length
                    let segEnd = i + 1 < wordMatches.count ? wordMatches[i + 1].range.location : ns.length
                    let seg = segEnd > segStart ? ns.substring(with: NSRange(location: segStart, length: segEnd - segStart)) : ""
                    built += seg
                    let t = parseTimestamp(tag)
                    let word = seg.trimmingCharacters(in: .whitespacesAndNewlines)
                    if let t, !word.isEmpty {
                        parsedWords.append(DraftWord(start: t - offset, end: nil, text: word))
                    }
                }
                if !parsedWords.isEmpty {
                    words = parsedWords
                    lineText = built.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }

            // Word tags are absolute; only meaningful when the line has a single timestamp.
            let useWords = times.count == 1 ? words : []
            let separator = lineText.contains(" ") ? " " : ""

            for t in times {
                let start = max(0, t - offset)
                var shifted = useWords.map { DraftWord(start: max(0, $0.start), end: $0.end, text: $0.text) }
                shifted.sort { $0.start < $1.start }
                drafts.append(DraftLine(start: start, text: lineText, words: shifted, separator: separator))
            }
        }

        let lines = drafts.map { d in
            LyricLine(id: 0, start: d.start, end: 0, text: d.text,
                      words: d.words.map { LyricWord(start: $0.start, end: $0.end ?? $0.start, text: $0.text) },
                      wordSeparator: d.separator)
        }
        return finalize(lines, duration: duration)
    }

    /// `[offset:+500]` is milliseconds; a positive offset makes lyrics appear sooner.
    static func parseOffset(in text: String) -> Double {
        guard let r = text.range(of: #"\[offset:\s*([+-]?\d+)\s*\]"#, options: [.regularExpression, .caseInsensitive]) else { return 0 }
        let tag = text[r]
        let digits = tag.filter { $0.isNumber || $0 == "-" || $0 == "+" }
        return (Double(digits) ?? 0) / 1000
    }

    /// `[mm:ss.xx]`, `[mm:ss:xx]`, `[mm:ss]`, `[h:mm:ss.xx]`.
    static func parseTimestamp(_ raw: String) -> Double? {
        let s = raw.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        let parts = s.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2 || parts.count == 3 else { return nil }
        guard let first = Double(parts[0]) else { return nil }
        var h = 0.0, m = 0.0, sec = 0.0
        if parts.count == 3 {
            // h:mm:ss
            guard let mm = Double(parts[1]), let ss = Double(parts[2]) else { return nil }
            h = first; m = mm; sec = ss
        } else {
            guard let ss = Double(parts[1]) else { return nil }
            m = first; sec = ss
        }
        guard m >= 0, sec >= 0, h >= 0 else { return nil }
        return h * 3600 + m * 60 + sec
    }

    // MARK: lyricsfile (LRCLIB word-synced format)

    private static func yamlScalar(_ raw: String) -> String {
        let s = raw.trimmingCharacters(in: .whitespaces)
        if s.count >= 2, s.hasPrefix("'"), s.hasSuffix("'") {
            return String(s.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'")
        }
        if s.count >= 2, s.hasPrefix("\""), s.hasSuffix("\"") {
            return String(s.dropFirst().dropLast()).replacingOccurrences(of: "\\\"", with: "\"").replacingOccurrences(of: "\\\\", with: "\\")
        }
        return s
    }

    private static func splitKV(_ s: String) -> (String, String)? {
        guard let i = s.firstIndex(of: ":") else { return nil }
        let k = s[..<i].trimmingCharacters(in: .whitespaces)
        let v = String(s[s.index(after: i)...])
        return (k, v)
    }

    static func parseLyricsfile(_ raw: String) -> [LyricLine]? {
        let text = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        guard text.contains("lines:") else { return nil }
        var drafts: [DraftLine] = []
        var currentLine: DraftLine?
        var currentWord: DraftWord?
        var inLines = false

        func finishWord() {
            guard let w = currentWord else { return }
            currentWord = nil
            if !w.text.isEmpty { currentLine?.words.append(w) }
        }
        func finishLine() {
            finishWord()
            guard let l = currentLine else { return }
            currentLine = nil
            if !l.text.isEmpty || !l.words.isEmpty { drafts.append(l) }
        }

        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine)
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
            let indent = line.prefix { $0 == " " }.count

            if !inLines {
                if trimmed == "lines:" { inLines = true }
                continue
            }
            if indent == 0 {
                if trimmed.hasPrefix("- ") {
                    finishLine()
                    var d = DraftLine(start: 0, text: "")
                    if let (k, v) = splitKV(String(trimmed.dropFirst(2))), k == "text" {
                        d.text = yamlScalar(v)
                    }
                    currentLine = d
                }
                continue
            }
            if trimmed == "words:" {
                continue
            }
            if indent == 2 {
                if trimmed.hasPrefix("- ") {
                    guard currentLine != nil else { continue }
                    finishWord()
                    currentWord = DraftWord(start: 0, end: nil, text: "")
                    if let (k, v) = splitKV(String(trimmed.dropFirst(2))), k == "text" {
                        currentWord?.text = yamlScalar(v).trimmingCharacters(in: .whitespaces)
                    }
                } else if let (k, v) = splitKV(trimmed) {
                    let val = yamlScalar(v)
                    if k == "text" { currentLine?.text = val }
                    else if k == "start_ms", let ms = Double(val) { currentLine?.start = ms / 1000 }
                    else if k == "end_ms", let ms = Double(val) { currentLine?.end = ms / 1000 }
                }
            } else if indent >= 4, currentWord != nil, let (k, v) = splitKV(trimmed) {
                let val = yamlScalar(v)
                if k == "text" { currentWord?.text = val.trimmingCharacters(in: .whitespaces) }
                else if k == "start_ms", let ms = Double(val) { currentWord?.start = ms / 1000 }
                else if k == "end_ms", let ms = Double(val) { currentWord?.end = ms / 1000 }
            }
        }
        finishLine()
        guard !drafts.isEmpty else { return nil }
        let lines = drafts.map { d in
            let words = d.words
                .sorted { $0.start < $1.start }
                .map { LyricWord(start: $0.start, end: $0.end ?? $0.start, text: $0.text) }
            let sep = d.text.contains(" ") ? " " : ""
            return LyricLine(id: 0, start: d.start, end: d.end ?? 0, text: d.text, words: words, wordSeparator: sep)
        }
        return lines
    }

    // MARK: finalize (sort, assign ids, close line/word ranges)

    static func finalize(_ input: [LyricLine], duration: Double? = nil) -> [LyricLine] {
        var lines = input.sorted { $0.start < $1.start }
        guard !lines.isEmpty else { return [] }
        for i in lines.indices {
            let hadExplicitEnd = lines[i].end > lines[i].start + 0.0005
            let nextStart = i + 1 < lines.count ? lines[i + 1].start : nil
            var end = lines[i].end
            if end <= lines[i].start {
                if let nextStart, nextStart > lines[i].start { end = nextStart }
                else if let duration, duration > lines[i].start { end = duration }
                else { end = lines[i].start + 5 }
            }
            if let nextStart, nextStart > lines[i].start, end > nextStart { end = nextStart }
            lines[i].end = end
            lines[i].id = i
            if !lines[i].words.isEmpty {
                var words = lines[i].words.sorted { $0.start < $1.start }
                for j in words.indices {
                    let nextWord = j + 1 < words.count ? words[j + 1].start : nil
                    var wEnd = words[j].end
                    if let nextWord, nextWord > words[j].start, (wEnd <= words[j].start || wEnd > nextWord) {
                        wEnd = nextWord
                    }
                    if wEnd > lines[i].end, lines[i].end > words[j].start {
                        wEnd = lines[i].end
                    }
                    if wEnd <= words[j].start {
                        if j == words.count - 1 {
                            // Final word: trust an explicit line end (e.g. LRCLIB lyricsfile);
                            // for inferred LRC ends use a short natural duration so held words
                            // don't stay highlighted across long instrumental gaps.
                            if hadExplicitEnd {
                                wEnd = lines[i].end
                            } else {
                                let natural = words[j].start + max(0.45, 0.09 * Double(max(1, words[j].text.count)))
                                wEnd = min(lines[i].end, min(words[j].start + 2.5, max(words[j].start + 0.2, natural)))
                            }
                        } else if let nextWord, nextWord > words[j].start {
                            wEnd = nextWord
                        } else {
                            wEnd = min(lines[i].end, words[j].start + 0.2)
                        }
                    }
                    words[j].end = max(words[j].start, wEnd)
                }
                lines[i].words = words
            }
        }
        return lines
    }
}
