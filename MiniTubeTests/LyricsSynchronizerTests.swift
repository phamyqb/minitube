// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Y Pham
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.


import XCTest
@testable import MiniTube

final class LyricsSynchronizerOffsetTests: XCTestCase {
    private let lines = [
        LyricLine(id: 0, start: 0, end: 4, text: "One"),
        LyricLine(id: 1, start: 4, end: 8, text: "Two", words: [
            LyricWord(start: 4.0, end: 4.5, text: "Two"),
            LyricWord(start: 4.5, end: 5.0, text: "words"),
        ]),
        LyricLine(id: 2, start: 10, end: 12, text: "Three"),
    ]

    @MainActor
    func testSyncOffsetShiftsEffectiveTimeline() {
        let sync = LyricsSynchronizer()
        sync.setLines(lines)
        sync.update(time: 4.2)
        XCTAssertEqual(sync.activeLine, 1)
        XCTAssertEqual(sync.time, 4.2, accuracy: 0.001)

        // Positive offset delays lyrics: at 4.2s the effective lyric time is before line 1.
        sync.setOffset(0.5)
        XCTAssertEqual(sync.time, 3.7, accuracy: 0.001)
        XCTAssertEqual(sync.activeLine, 0)

        // Negative offset makes lyrics earlier: line 2 starts at 10s, so raw 9.6s reaches it.
        sync.setOffset(-0.5)
        sync.update(time: 9.6)
        XCTAssertEqual(sync.time, 10.1, accuracy: 0.001)
        XCTAssertEqual(sync.activeLine, 2)

        // Effective time never goes below zero.
        sync.setOffset(2)
        sync.update(time: 0.5)
        XCTAssertEqual(sync.time, 0, accuracy: 0.001)
}
