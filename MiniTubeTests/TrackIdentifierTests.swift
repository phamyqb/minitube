// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Y Pham
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.

import XCTest
@testable import MiniTube

final class TrackIdentifierTests: XCTestCase {
    private func ident(_ title: String, _ channel: String, _ dur: Double = 240, desc: String = "") -> TrackIdentification {
        TrackIdentifier.identify(VideoInfo(title: title, channel: channel, description: desc, duration: dur))
    }
    private func has(_ i: TrackIdentification, title: String, artist: String) -> Bool {
        i.guesses.contains { TextNorm.normalize($0.title) == TextNorm.normalize(title) && TextNorm.normalize($0.artist) == TextNorm.normalize(artist) }
    }

    func testArtistDashTitleWithNoise() {
        let i = ident("The Weeknd - Blinding Lights (Official Video)", "TheWeekndVEVO")
        XCTAssertTrue(has(i, title: "Blinding Lights", artist: "The Weeknd"))
        XCTAssertEqual(i.guesses.first?.title, "Blinding Lights")
    }

    func testTitleDashArtistVietnamese() {
        let i = ident("Em Của Ngày Hôm Qua - Sơn Tùng MTP [OFFICIAL MV]", "Sơn Tùng M-TP")
        XCTAssertTrue(has(i, title: "Em Của Ngày Hôm Qua", artist: "Sơn Tùng MTP"))
    }

    func testPipeSeparatedAndChannelAsArtist() {
        let i = ident("LẠC TRÔI | OFFICIAL MUSIC VIDEO | SƠN TÙNG M-TP", "Sơn Tùng M-TP Official")
        XCTAssertTrue(has(i, title: "LẠC TRÔI", artist: "SƠN TÙNG M-TP"))
    }

    func testFeaturingIsStrippedFromArtist() {
        let i = ident("Đen ft. MIN - Bài Này Chill Phết (M/V)", "Đen Vâu Official")
        XCTAssertTrue(has(i, title: "Bài Này Chill Phết", artist: "Đen"))
        XCTAssertTrue(i.guesses.allSatisfy { !$0.artist.lowercased().contains("min") })
    }

    func testQuotedTitle() {
        let i = ident("BLACKPINK - 'How You Like That' M/V", "BLACKPINK")
        XCTAssertTrue(has(i, title: "How You Like That", artist: "BLACKPINK"))
    }

    func testApostropheIsNotAQuote() {
        let i = ident("Mỹ Tâm - Don't Ask Me", "Mỹ Tâm")
        XCTAssertTrue(has(i, title: "Don't Ask Me", artist: "Mỹ Tâm"))
    }

    func testKaraokeNoiseSegmentsDropped() {
        let i = ident("SƠN TÙNG M-TP | CHÚNG TA CỦA HIỆN TẠI Beat | Karaoke Phối chuẩn (Tone Nam)", "Anton Duy Trần")
        XCTAssertTrue(has(i, title: "CHÚNG TA CỦA HIỆN TẠI", artist: "SƠN TÙNG M-TP"))
        XCTAssertTrue(i.isKaraoke)
    }

    func testRealWordsAreNotTreatedAsNoise() {
        // "Hát" / "Nam" appear in real Vietnamese titles.
        let i = ident("Việt Nam Tôi Yêu - Đàm Vĩnh Hưng", "Đàm Vĩnh Hưng")
        XCTAssertTrue(has(i, title: "Việt Nam Tôi Yêu", artist: "Đàm Vĩnh Hưng"))
    }

    func testDescriptionProvidedToYouTube() {
        let desc = "Provided to YouTube by Universal Music Group\n\nBlinding Lights · The Weeknd\n\nAfter Hours\n\n℗ 2020"
        let i = ident("Blinding Lights", "The Weeknd - Topic", desc: desc)
        XCTAssertEqual(i.guesses.first?.origin, .description)
        XCTAssertEqual(i.guesses.first?.artist, "The Weeknd")
    }

    func testDescriptionLabelledFields() {
        let desc = "Ca sĩ: Mỹ Tâm\nBài hát: Đừng Hỏi Em\nSáng tác: Mỹ Tâm"
        let i = ident("Mỹ Tâm Live 2019", "Random Channel", desc: desc)
        XCTAssertTrue(has(i, title: "Đừng Hỏi Em", artist: "Mỹ Tâm"))
    }

    func testCompilationsAreNotGuessed() {
        XCTAssertEqual(ident("Nhạc Trẻ Hay Nhất 2026 - Top 20 Ca Khúc", "X", 3000).kind, .compilation)
        XCTAssertEqual(ident("Mashup 8x 9x", "X", 300).kind, .compilation)
        XCTAssertEqual(ident("Blinding Lights", "The Weeknd", 200).kind, .track)
        XCTAssertTrue(ident("Blinding Lights", "X", 3000).guesses.isEmpty)
    }

    func testVariantsDetected() {
        XCTAssertTrue(ident("Lạc Trôi (Triple D Remix)", "Sơn Tùng M-TP").variants.contains(.remix))
        XCTAssertTrue(ident("Queen - Bohemian Rhapsody (Live Aid 1985)", "Live Aid").variants.contains(.live))
        XCTAssertTrue(ident("Lạc Trôi (Fingerstyle Guitar)", "X").variants.contains(.instrumental))
        XCTAssertTrue(ident("Perfect - Ed Sheeran", "Ed Sheeran").variants.isEmpty)
    }

    func testGenericChannels() {
        XCTAssertTrue(TrackIdentifier.isGenericChannel("Sony Music Vietnam"))
        XCTAssertFalse(TrackIdentifier.isGenericChannel("Sơn Tùng M-TP"))
        XCTAssertEqual(TrackIdentifier.cleanArtist("TheWeekndVEVO"), "TheWeeknd")
        XCTAssertEqual(TrackIdentifier.cleanArtist("Rsp - Topic"), "Rsp")
    }
}

final class LyricsFinderScoringTests: XCTestCase {
    private func cand(_ id: Int, _ track: String, _ artist: String, _ dur: Double, words: Bool = true, instrumental: Bool = false) -> LyricsCandidate {
        LyricsCandidate(provider: "T", providerId: String(id), trackName: track, artistName: artist, albumName: nil, duration: dur,
                        instrumental: instrumental, plainLyrics: "la la", syncedLyrics: words ? "[00:01.00] <00:01.00> la" : "[00:01.00] la")
    }
    private func rank(_ v: VideoInfo, _ cs: [LyricsCandidate]) -> [ScoredCandidate] {
        LyricsFinder(providers: []).rank(cs, video: v, ident: TrackIdentifier.identify(v))
    }

    func testPicksCorrectSongRegardlessOfOrientation() {
        let v = VideoInfo(title: "Hãy Trao Cho Anh - Sơn Tùng M-TP", channel: "Lyrics Channel", duration: 253)
        let r = rank(v, [cand(1, "Nơi Này Có Anh", "Sơn Tùng M-TP", 260), cand(2, "Hãy Trao Cho Anh", "Son Tung M-TP", 253)])
        XCTAssertEqual(LyricsFinder.bestMatch(r)?.providerId, "2")
    }

    func testMisTaggedDuplicatesOfSameLengthAreNotAmbiguous() {
        let v = VideoInfo(title: "Ed Sheeran - Shape of You (Lyrics)", channel: "7clouds", duration: 231)
        let r = rank(v, [cand(1, "Shape of You", "Ed Sheeran", 233, words: false), cand(2, "Ed Sheeran - Shape of You", "7clouds", 233),
                         cand(3, "Shape of You", "Ed Sheeran", 233)])
        XCTAssertNotNil(LyricsFinder.bestMatch(r))
        XCTAssertTrue(LyricsFinder.bestMatch(r)!.hasWordSync)
    }

    func testDifferentLengthVersionsDecidedByDuration() {
        let v = VideoInfo(title: "Queen - Bohemian Rhapsody", channel: "Queen Official", duration: 359)
        let r = rank(v, [cand(1, "Bohemian Rhapsody", "Queen", 354), cand(2, "Bohemian Rhapsody", "Queen", 359)])
        XCTAssertEqual(LyricsFinder.bestMatch(r)?.providerId, "2")
    }

    func testAmbiguousDifferentLengthsAskUser() {
        let v = VideoInfo(title: "Queen - Bohemian Rhapsody", channel: "Queen Official", duration: 356)
        let r = rank(v, [cand(1, "Bohemian Rhapsody", "Queen", 354), cand(2, "Bohemian Rhapsody", "Queen", 358)])
        XCTAssertNil(LyricsFinder.bestMatch(r))
    }

    func testLiveVideoDoesNotAutoPickStudioAndViceVersa() {
        let live = VideoInfo(title: "Đen - Bài Này Chill Phết (Live at Show của Đen 2019)", channel: "Đen Vâu Official", duration: 299)
        XCTAssertNil(LyricsFinder.bestMatch(rank(live, [cand(1, "Bài Này Chill Phết", "Đen", 295)])))
        let studio = VideoInfo(title: "Đen - Bài Này Chill Phết (M/V)", channel: "Đen Vâu Official", duration: 273)
        XCTAssertNil(LyricsFinder.bestMatch(rank(studio, [cand(1, "Bài Này Chill Phết (Live)", "Đen", 273)])))
    }

    func testInstrumentalRowIsNotPicked() {
        let v = VideoInfo(title: "BLACKPINK - How You Like That (Lyrics)", channel: "7clouds", duration: 177)
        let r = rank(v, [cand(1, "How You Like That (inst.)", "BLACKPINK", 179), cand(2, "How You Like That", "BLACKPINK", 176)])
        XCTAssertEqual(LyricsFinder.bestMatch(r)?.providerId, "2")
    }

    func testWrongSongWithSharedArtistIsNotPlausible() {
        let v = VideoInfo(title: "SƠN TÙNG M-TP | HÃY TRAO CHO ANH ft. Snoop Dogg", channel: "Sơn Tùng M-TP Official", duration: 263)
        let r = rank(v, [cand(1, "Nơi Này Có Anh - Sơn Tùng M-TP", "Sơn Tùng M-TP", 260)])
        XCTAssertNil(LyricsFinder.bestMatch(r))
        XCTAssertTrue(r.filter(LyricsFinder.plausible).isEmpty)
    }

    func testShortTitleNeedsArtistProof() {
        let v = VideoInfo(title: "Perfect", channel: "Some Random Channel", duration: 263)
        let r = rank(v, [cand(1, "Perfect", "Ed Sheeran", 263)])
        XCTAssertNil(LyricsFinder.bestMatch(r))
    }

    func testDurationMismatchIsNeverAutoSelected() {
        let v = VideoInfo(title: "Mỹ Tâm - Đừng Hỏi Em", channel: "Mỹ Tâm", duration: 708)
        XCTAssertNil(LyricsFinder.bestMatch(rank(v, [cand(1, "Đừng Hỏi Em", "Mỹ Tâm", 265)])))
    }
}
