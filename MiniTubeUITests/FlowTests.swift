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
}
