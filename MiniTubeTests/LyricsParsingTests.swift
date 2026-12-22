// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Y Pham
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.


import XCTest
@testable import MiniTube

final class LRCParserTests: XCTestCase {
    func testStandardLRCAndMetadata() {
        let raw = """
        [ti:Test Song]
        [ar:Test Artist]
        [by:someone]
        [00:01.00]Hello
        [00:03.50]World
        [00:03.50]
        """
        let parsed = LRCParser.parse(synced: raw, plain: nil, duration: 8)
        XCTAssertEqual(parsed.lines.count, 2)
        XCTAssertEqual(parsed.lines[0].id, 0)
        XCTAssertEqual(parsed.lines[0].text, "Hello")
        XCTAssertEqual(parsed.lines[0].start, 1.0, accuracy: 0.001)
        XCTAssertEqual(parsed.lines[0].end, 3.5, accuracy: 0.001)
        XCTAssertEqual(parsed.lines[1].id, 1)
        XCTAssertEqual(parsed.lines[1].text, "World")
        XCTAssertEqual(parsed.lines[1].start, 3.5, accuracy: 0.001)
        XCTAssertEqual(parsed.lines[1].end, 8.0, accuracy: 0.001)
        XCTAssertFalse(parsed.hasWordTiming)
    }

    func testOffsetMultipleTimestampsAndHourFormat() {
        let raw = """
        [offset:+500]
        [00:10.00][00:20.00]Chorus
        [01:02:03.50]Hour line
        """
        let parsed = LRCParser.parse(synced: raw, plain: nil, duration: 4000)
        XCTAssertEqual(parsed.lines.count, 3)
        XCTAssertEqual(parsed.lines[0].start, 9.5, accuracy: 0.001)
        XCTAssertEqual(parsed.lines[0].text, "Chorus")
        XCTAssertEqual(parsed.lines[1].start, 19.5, accuracy: 0.001)
        XCTAssertEqual(parsed.lines[1].text, "Chorus")
        XCTAssertEqual(parsed.lines[1].end, 3723.0, accuracy: 0.01)
        XCTAssertEqual(parsed.lines[2].start, 3723.0, accuracy: 0.001)
        XCTAssertEqual(parsed.lines[2].text, "Hour line")
        // Negative offset appears later.
        let later = LRCParser.parse(synced: "[offset:-250]\n[00:10.00]Later", plain: nil)
        XCTAssertEqual(later.lines.first?.start ?? 0, 10.25, accuracy: 0.001)
    }

    func testEnhancedLRCWordTimestamps() {
        let raw = "[00:10.00]<00:10.00>Hello <00:10.50>world"
        let parsed = LRCParser.parse(synced: raw, plain: nil, duration: 20)
        let line = parsed.lines[0]
        XCTAssertEqual(line.text, "Hello world")
        XCTAssertEqual(line.words.count, 2)
        XCTAssertEqual(line.words[0].text, "Hello")
        XCTAssertEqual(line.words[0].start, 10.0, accuracy: 0.001)
        XCTAssertEqual(line.words[0].end, 10.5, accuracy: 0.001)
        XCTAssertEqual(line.words[1].text, "world")
        XCTAssertEqual(line.words[1].start, 10.5, accuracy: 0.001)
        XCTAssertGreaterThan(line.words[1].end, line.words[1].start)
        XCTAssertLessThanOrEqual(line.words[1].end, line.end)
        XCTAssertEqual(line.wordSeparator, " ")
        XCTAssertTrue(parsed.hasWordTiming)
    }

    func testEnhancedLRCLiteralAngleBracketsKeptWhenNotTimestamps() {
        let parsed = LRCParser.parse(synced: "[00:02.00]I <love> you", plain: nil)
        XCTAssertEqual(parsed.lines.first?.text, "I <love> you")
        XCTAssertTrue(parsed.lines.first?.words.isEmpty ?? false)
    }

    func testEnhancedLRCCJKHasNoSeparator() {
        let raw = "[00:05.00]<00:05.00>你<00:05.50>好"
        let parsed = LRCParser.parse(synced: raw, plain: nil)
        let line = parsed.lines[0]
        XCTAssertEqual(line.text, "你好")
        XCTAssertEqual(line.words.map(\.text), ["你", "好"])
        XCTAssertEqual(line.wordSeparator, "")
    }

    func testPlainFallbackWhenNoSyncedLines() {
        let plain = "\n  First line  \n\nSecond line\n"
        let parsed = LRCParser.parse(synced: nil, plain: plain)
        XCTAssertTrue(parsed.lines.isEmpty)
        XCTAssertEqual(parsed.plainLines, ["First line", "Second line"])
        XCTAssertFalse(parsed.hasSynced)
    }

    func testLyricsfileWordSync() {
        let file = """
        version: '1.0'
        metadata:
          title: Test
          instrumental: false
        lines:
        - text: You take a deep breath
          start_ms: 16310
          end_ms: 19272
          words:
          - text: 'You '
            start_ms: 16310
          - text: 'take '
            start_ms: 16452
          - text: 'It''s '
            start_ms: 17000
          - text: doors
            start_ms: 19206
        - text: It's the morning
          start_ms: 20140
          end_ms: 22947
          words:
          - text: 'It''s '
            start_ms: 20140
          - text: morning
            start_ms: 21500
        """
        let parsed = LRCParser.parse(synced: nil, plain: nil, lyricsfile: file, duration: 30)
        XCTAssertEqual(parsed.lines.count, 2)
        let first = parsed.lines[0]
        XCTAssertEqual(first.start, 16.31, accuracy: 0.001)
        XCTAssertEqual(first.end, 19.272, accuracy: 0.001)
        XCTAssertEqual(first.words.map(\.text), ["You", "take", "It's", "doors"])
        XCTAssertEqual(first.words[1].start, 16.452, accuracy: 0.001)
        XCTAssertEqual(first.words[0].end, first.words[1].start, accuracy: 0.001)
        XCTAssertEqual(first.wordSeparator, " ")
        XCTAssertEqual(first.words.last?.end ?? 0, first.end, accuracy: 0.001)
        XCTAssertEqual(parsed.lines[1].text, "It's the morning")
        XCTAssertEqual(parsed.lines[1].words.map(\.text), ["It's", "morning"])
        XCTAssertTrue(parsed.hasWordTiming)
    }

    func testInferredFinalWordUsesNaturalDurationInsteadOfWholeLine() {
        let raw = "[00:10.00]<00:10.00>Hello <00:10.50>world"
        let parsed = LRCParser.parse(synced: raw, plain: nil, duration: 30)
        let line = parsed.lines[0]
        XCTAssertEqual(line.end, 30.0, accuracy: 0.001)
        let last = line.words[1]
        XCTAssertLessThan(last.end, line.end - 1)
        XCTAssertGreaterThan(last.end, last.start)
        XCTAssertLessThanOrEqual(last.end - last.start, 2.5 + 0.001)
    }
}

// MARK: - Matching

final class LyricsTimelineTests: XCTestCase {
    private let lines = [
        LyricLine(id: 0, start: 0, end: 4, text: "One"),
        LyricLine(id: 1, start: 4, end: 8, text: "Two", words: [
            LyricWord(start: 4.0, end: 4.5, text: "Two"),
            LyricWord(start: 4.5, end: 5.0, text: "words"),
        ]),
        LyricLine(id: 2, start: 10, end: 12, text: "Three"),
    ]

    func testLineIndexBoundaries() {
        XCTAssertNil(LyricsTimeline.lineIndex(at: -0.1, in: lines))
        XCTAssertEqual(LyricsTimeline.lineIndex(at: 0, in: lines), 0)
        XCTAssertEqual(LyricsTimeline.lineIndex(at: 3.999, in: lines), 0)
        XCTAssertEqual(LyricsTimeline.lineIndex(at: 4, in: lines), 1)
        XCTAssertEqual(LyricsTimeline.lineIndex(at: 8, in: lines), nil)   // gap between lines
        XCTAssertEqual(LyricsTimeline.lineIndex(at: 10.5, in: lines), 2)
        XCTAssertNil(LyricsTimeline.lineIndex(at: 12.1, in: lines))
        XCTAssertNil(LyricsTimeline.lineIndex(at: 1, in: []))
    }

    func testWordIndexAndProgress() {
        let line = lines[1]
        XCTAssertNil(LyricsTimeline.activeWordIndex(at: 3.9, in: line))
        XCTAssertEqual(LyricsTimeline.activeWordIndex(at: 4.25, in: line), 0)
        XCTAssertEqual(LyricsTimeline.activeWordIndex(at: 4.5, in: line), 1)
        XCTAssertNil(LyricsTimeline.activeWordIndex(at: 5.5, in: line))
        XCTAssertEqual(LyricsTimeline.wordProgress(at: 3.0, word: line.words[0]), 0)
        XCTAssertEqual(LyricsTimeline.wordProgress(at: 4.25, word: line.words[0]), 0.5, accuracy: 0.001)
        XCTAssertEqual(LyricsTimeline.wordProgress(at: 5.0, word: line.words[0]), 1)
        let zero = LyricWord(start: 2, end: 2, text: "x")
        XCTAssertEqual(LyricsTimeline.wordProgress(at: 1.9, word: zero), 0)
        XCTAssertEqual(LyricsTimeline.wordProgress(at: 2, word: zero), 1)
    }
}
