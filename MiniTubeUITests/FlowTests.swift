// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Y Pham
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.

import XCTest

final class FlowTests: XCTestCase {
    let out = NSTemporaryDirectory() + "minitube-ui"
    func shot(_ app: XCUIApplication, _ name: String) {
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(out)/\(name).png"))
    }

    func testPlayerGestures() {
        let app = XCUIApplication()
        app.launchEnvironment["MINI_AUTOPLAY"] = "dQw4w9WgXcQ"
        app.launch()
        sleep(10)
        shot(app, "1_expanded")
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap()
        sleep(1)
        shot(app, "1b_controls")
        // swipe down on the video => mini player
        let w = app.windows.firstMatch
        let top = w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.18))
        top.press(forDuration: 0.1, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)))
        sleep(2)
        shot(app, "2_mini")
        // swipe up on the mini player => expanded again
        let mini = w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.865))
        mini.press(forDuration: 0.1, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)))
        sleep(2)
        shot(app, "3_expanded_again")
    }

    func testLoginSheet() {
        let app = XCUIApplication()
        app.launch()
        sleep(3)
        app.tabBars.buttons.element(boundBy: 3).tap()
        sleep(1)
        shot(app, "4_settings")
        let btn = app.buttons.containing(NSPredicate(format: "label CONTAINS 'YouTube'")).firstMatch
        if btn.waitForExistence(timeout: 3) { btn.tap() }
        sleep(6)
        shot(app, "5_login")
    }

    func testHeaderSearchAndFullscreen() {
        let app = XCUIApplication()
        app.launch()
        sleep(6)
        shot(app, "6_home_header")
        app.buttons["home.search"].tap()      // header search icon
        sleep(1)
        app.typeText("peppa pig")
        sleep(2)
        shot(app, "7_header_search_typing")
        app.typeText("\n")
        sleep(5)
        shot(app, "8_search_results")
    }

    func testSwipeUpFullscreen() {
        let app = XCUIApplication()
        app.launchEnvironment["MINI_AUTOPLAY"] = "dQw4w9WgXcQ"
        app.launch()
        sleep(10)
        let w = app.windows.firstMatch
        w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).press(forDuration: 0.1, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)))
        sleep(6)
        XCTAssertGreaterThan(app.windows.firstMatch.frame.width, app.windows.firstMatch.frame.height, "swipe up should rotate to landscape")
        shot(app, "9_fullscreen")
        w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).press(forDuration: 0.1, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)))
        sleep(3)
        shot(app, "10_after_swipe_down")
    }

    func testLiveControls() {
        let app = XCUIApplication()
        app.launchEnvironment["MINI_AUTOPLAY"] = "p1Z574C09KU"
        app.launch()
        sleep(14)
        let w = app.windows.firstMatch
        w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap()
        sleep(1)
        shot(app, "11_live_controls")
        // drag the seek bar towards the start of the DVR window
        w.coordinate(withNormalizedOffset: CGVector(dx: 0.60, dy: 0.2705)).press(forDuration: 0.1, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.18, dy: 0.2705)))
        sleep(4)
        w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap()
        sleep(1)
        shot(app, "12_live_rewound")
    }

    func testComments() {
        let app = XCUIApplication()
        app.launchEnvironment["MINI_AUTOPLAY"] = "dQw4w9WgXcQ"
        app.launch()
        sleep(10)
        let btn = app.buttons["Bình luận"].firstMatch
        XCTAssertTrue(btn.waitForExistence(timeout: 10))
        btn.tap()
        sleep(6)
        shot(app, "13_comments")
        let more = app.buttons.matching(NSPredicate(format: "label CONTAINS 'phản hồi'")).firstMatch
        if more.waitForExistence(timeout: 3) { more.tap(); sleep(4) }
        shot(app, "14_comment_replies")
    }

    /// run on an iPad simulator: grid on Home + two-column player in landscape
    func testPadLayout() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchEnvironment["MINI_AUTOPLAY"] = "dQw4w9WgXcQ"
        app.launch()
        sleep(12)
        shot(app, "20_pad_player_landscape")
        if ProcessInfo.processInfo.environment["HOLD"] != nil { sleep(45) }   // time to take a real screenshot with simctl
        let w = app.windows.firstMatch
        w.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.2)).press(forDuration: 0.1, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.85)))
        sleep(2)
        shot(app, "21_pad_home_grid_landscape")
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        shot(app, "22_pad_home_grid_portrait")
    }

    func testPadHome() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launch()
        sleep(9)
        shot(app, "23_pad_home_portrait")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(3)
        if ProcessInfo.processInfo.environment["HOLD"] != nil { sleep(40) }
    }

    func testLiveChat() {
        let app = XCUIApplication()
        app.launchEnvironment["MINI_AUTOPLAY"] = ProcessInfo.processInfo.environment["LIVE_ID"] ?? "_MxajSocWuk"
        app.launch()
        sleep(12)
        let chat = app.buttons["Chat trực tiếp"].firstMatch
        XCTAssertTrue(chat.waitForExistence(timeout: 12), "live chat row")
        chat.tap()
        sleep(8)
        shot(app, "30_live_chat")
    }

    func testLiveComments() {
        let app = XCUIApplication()
        app.launchEnvironment["MINI_AUTOPLAY"] = "p1Z574C09KU"
        app.launch()
        sleep(12)
        let btn = app.buttons["Bình luận"].firstMatch
        XCTAssertTrue(btn.waitForExistence(timeout: 10), "comments row on live")
        btn.tap()
        sleep(5)
        shot(app, "31_live_comments")
    }

    func testPullToRefresh() {
        let app = XCUIApplication()
        app.launch()
        sleep(9)
        shot(app, "40_home_before")
        let w = app.windows.firstMatch
        w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.30)).press(forDuration: 0.1, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.80)))
        sleep(1)
        shot(app, "41_home_pulling")
        sleep(8)
        shot(app, "42_home_after")
        XCTAssertFalse(app.staticTexts["Không có video nào"].exists, "list must not be empty after pull to refresh")
    }
}

final class OrientationLockCheck: XCTestCase {
    override func tearDown() { XCUIDevice.shared.orientation = .portrait }
    func isLandscape(_ app: XCUIApplication) -> Bool { let f = app.windows.firstMatch.frame; return f.width > f.height }
    func rotate(_ o: UIDeviceOrientation) { XCUIDevice.shared.orientation = o; sleep(3) }

    func testBrowsingStaysPortrait() {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication(); app.launch(); sleep(4)
        rotate(.landscapeLeft)
        XCTAssertFalse(isLandscape(app), "home must stay portrait")
        print("CHECK home landscape-device -> portrait OK")
    }

    func testPlayerRotatesAndMiniLocks() {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchEnvironment["MINI_AUTOPLAY"] = "dQw4w9WgXcQ"
        app.launch(); sleep(10)
        rotate(.landscapeLeft)
        XCTAssertTrue(isLandscape(app), "expanded player should rotate"); print("CHECK expanded -> landscape OK")
        rotate(.portrait)
        XCTAssertFalse(isLandscape(app)); print("CHECK back -> portrait OK")
        let w = app.windows.firstMatch
        w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.18)).press(forDuration: 0.1, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)))
        sleep(2)
        rotate(.landscapeLeft)
        XCTAssertFalse(isLandscape(app), "mini player must stay portrait"); print("CHECK mini -> portrait OK")
        rotate(.portrait)
        // expand from the mini bar, device still portrait, then rotate
        w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.865)).press(forDuration: 0.1, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)))
        sleep(2)
        rotate(.landscapeRight)
        XCTAssertTrue(isLandscape(app), "re-expanded player should rotate"); print("CHECK re-expanded -> landscape OK")
    }

    func testFullscreenButtonThenMinimize() {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchEnvironment["MINI_AUTOPLAY"] = "dQw4w9WgXcQ"
        app.launchEnvironment["MINI_FULLSCREEN"] = "1"
        app.launch(); sleep(14)
        XCTAssertTrue(isLandscape(app), "fullscreen request should rotate"); print("CHECK fullscreen button -> landscape OK")
        // controls -> chevron.down (minimise) while landscape
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); sleep(1)
        app.buttons["chevron.down"].firstMatch.tap(); sleep(3)
        XCTAssertFalse(isLandscape(app), "minimising must return to portrait"); print("CHECK minimise from fullscreen -> portrait OK")
    }
}
