import XCTest

// Run only on a dedicated simulator. The real app's saved preferences stay untouched.
@MainActor
final class ChartLookUITests: XCTestCase {
    private lazy var app = XCUIApplication()

    private func open(_ language: String, large: Bool = false, useSavedProfile: Bool = false) throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Use an isolated simulator")
        #else
        continueAfterFailure = false
        app.launchArguments = ["-AppleLanguages", "(\(language))", "-AppleLocale", language == "ko" ? "ko_KR" : "en_US",
                               "-look.city", "shotguide-golden_years_film", "-look.amount", "8"]
        if large {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
        } else if !useSavedProfile {
            app.launchArguments += ["-look.camera", "P3", "-look.log", "YES"]
        }
        app.launch()
        let check = app.buttons[language == "ko" ? "점검" : "Check"].firstMatch
        XCTAssertTrue(check.waitForExistence(timeout: 15))
        check.tap()
        let legacy = app.buttons["home.legacy"]
        XCTAssertTrue(legacy.waitForExistence(timeout: 8))
        legacy.tap()
        let start = app.buttons["look.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 12))
        start.tap()
        #endif
    }

    private func reveal(_ element: XCUIElement) {
        for _ in 0..<5 {
            if element.waitForExistence(timeout: 1), element.isHittable { return }
            app.swipeUp()
        }
        XCTAssertTrue(element.isHittable)
    }

    private func capture(_ name: String) {
        #if targetEnvironment(simulator)
        let frame = XCTAttachment(screenshot: app.screenshot())
        frame.name = name
        frame.lifetime = .keepAlways
        add(frame)
        #endif
    }

    func testFullscreenControls() throws {
        #if targetEnvironment(simulator)
        continueAfterFailure = false
        for id in ["one", "cc24_after2014"] {
            app.launchArguments = ["-chart.home.selection", id]
            app.launch()
            let full = app.buttons["home.full"]
            XCTAssertTrue(full.waitForExistence(timeout: 15))
            full.tap()
            let close = app.buttons["chart.close"]
            XCTAssertFalse(close.waitForExistence(timeout: 1))
            let center = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            center.tap()
            XCTAssertTrue(close.waitForExistence(timeout: 2))
            XCTAssertTrue(app.buttons["chart.send"].exists)
            close.tap()
            XCTAssertTrue(full.waitForExistence(timeout: 3))
            full.tap()
            app.swipeDown()
            XCTAssertTrue(full.waitForExistence(timeout: 3))
            app.terminate()
        }
        #endif
    }

    func testFullscreenTouchLock() throws {
        #if targetEnvironment(simulator)
        continueAfterFailure = false
        for id in ["one", "cc24_after2014"] {
            app.launchArguments = ["-chart.home.selection", id]
            app.launch()
            let full = app.buttons["home.full"]
            XCTAssertTrue(full.waitForExistence(timeout: 15))
            full.tap()
            let center = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            center.tap()
            let lock = app.buttons["chart.touch.lock"]
            XCTAssertTrue(lock.waitForExistence(timeout: 3))
            lock.tap()
            center.tap()
            XCTAssertFalse(app.buttons["chart.close"].exists)
            app.swipeDown()
            let unlock = app.buttons["chart.touch.unlock"]
            XCTAssertTrue(unlock.waitForExistence(timeout: 2))
            XCTAssertTrue(unlock.isHittable)
            center.press(forDuration: 1.5)
            XCTAssertTrue(app.buttons["chart.close"].waitForExistence(timeout: 3))
            app.buttons["chart.close"].tap()
            XCTAssertTrue(full.waitForExistence(timeout: 3))
            app.terminate()
        }
        #else
        throw XCTSkip("Dedicated simulator only")
        #endif
    }

    func testFirstSharePreservesSelection() throws {
        #if targetEnvironment(simulator)
        continueAfterFailure = false
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-chart.home.selection", "one"]
        app.launch()
        let send = app.buttons["home.send"]
        XCTAssertTrue(send.waitForExistence(timeout: 15))
        send.tap()
        let size = app.staticTexts.matching(NSPredicate(format: "label CONTAINS '1280' AND label CONTAINS 'BOKKI ONE CHART'")).firstMatch
        reveal(size)
        capture("first-share")
        let format = app.buttons["send.format.pdf"]
        reveal(format)
        format.tap()
        let paper = app.descendants(matching: .any)["send.paper.one"].firstMatch
        reveal(paper)
        capture("print-preview")
        #else
        throw XCTSkip("Dedicated simulator only")
        #endif
    }

    func testFilmAndReopenFromHelp() throws {
        try open("ko")
        let show = app.buttons["look.show"]
        XCTAssertTrue(show.waitForExistence(timeout: 8))
        reveal(show)
        capture("look")
        show.tap()
        let slate = app.descendants(matching: .any)["look.slate"].firstMatch
        XCTAssertTrue(slate.waitForExistence(timeout: 8))
        let filmed = slate.label
        XCTAssertTrue(filmed.contains("Rome") && filmed.contains("8/10") && filmed.contains("D-Log M"))
        capture("qr")
        slate.tap()
        let help = app.buttons["Filter가 QR을 읽지 못했나요?"]
        reveal(help)
        capture("guide")
        help.tap()
        let retry = app.buttons["look.reopen"]
        reveal(retry)
        capture("retry")
        retry.tap()
        XCTAssertTrue(slate.waitForExistence(timeout: 8))
        XCTAssertEqual(slate.label, filmed)
        slate.tap()
        XCTAssertTrue(app.buttons["look.filter"].waitForExistence(timeout: 8))
    }

    func testLargeTypeNormalAndMissingFilter() throws {
        try open("en", large: true)
        let normal = app.buttons["Normal"]
        reveal(normal)
        normal.tap()
        XCTAssertTrue(normal.isSelected)
        let guide = app.buttons["look.guide"]
        reveal(guide)
        capture("large")
        guide.tap()
        let open = app.buttons["look.filter"]
        XCTAssertTrue(open.waitForExistence(timeout: 8))
        XCTAssertFalse(app.descendants(matching: .any)["Download the conversion LUT from DJI"].exists)
        capture("normal")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Normal'")).firstMatch.exists)
        open.tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 8))
        capture("missing")
        app.alerts.firstMatch.buttons.firstMatch.tap()
        XCTAssertTrue(open.waitForExistence(timeout: 5))
    }

    func testSaveAndRestoreAction6AfterRelaunch() throws {
        try open("ko", useSavedProfile: true)
        let camera = app.buttons["Osmo Action 6"]
        XCTAssertTrue(camera.waitForExistence(timeout: 8))
        camera.tap()
        app.buttons["D-Log M"].tap()
        let save = app.buttons["현재 촬영 설정 저장"]
        let remove = app.buttons["저장한 설정 삭제"]
        let added = save.waitForExistence(timeout: 2)
        if added { save.tap() }
        XCTAssertTrue(remove.waitForExistence(timeout: 4))
        app.buttons["Osmo Pocket 3"].tap()
        app.buttons["Normal"].tap()
        app.terminate()

        try open("ko", useSavedProfile: true)
        XCTAssertTrue(app.buttons["Normal"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Normal"].isSelected)
        let bookmark = app.buttons.matching(NSPredicate(
            format: "label CONTAINS 'Rome' AND label CONTAINS '8/10' AND label CONTAINS 'Osmo Action 6' AND label CONTAINS 'D-Log M'"
        )).firstMatch
        // XCTest can report a partially visible row as hittable even when its
        // centre is behind the pinned QR button on a small screen.
        XCTAssertTrue(bookmark.waitForExistence(timeout: 5))
        let footer = app.buttons["look.guide"]
        if bookmark.frame.maxY >= footer.frame.minY {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.61))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.23))
            start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.25)
        }
        XCTAssertLessThan(bookmark.frame.midY, footer.frame.minY)
        XCTAssertTrue(bookmark.isHittable)
        bookmark.tap()
        app.swipeDown()
        XCTAssertTrue(camera.isSelected && app.buttons["D-Log M"].isSelected)
        if added {
            remove.tap()
            XCTAssertTrue(save.waitForExistence(timeout: 4))
        }
        app.buttons["look.guide"].tap()
        XCTAssertTrue(app.buttons["look.filter"].waitForExistence(timeout: 8))
        capture("action")
        reveal(app.staticTexts["DJI OSMO Action 6 D-LogM to Rec.709 LUT-11.17.cube"])
        XCTAssertFalse(app.staticTexts["DJI OSMO Pocket 3 D-Log M to Rec.709 V1.cube"].exists)
    }
}

extension ChartLookUITests {
    // Run on an isolated simulator with the indicated companion installation.
    func testAgentMenuWithoutManager() throws { try checkAgentMenu(installed: false) }
    func testAgentConnectionScreen() throws { try checkAgentMenu(installed: true) }

    private func checkAgentMenu(installed: Bool) throws {
        #if targetEnvironment(simulator)
        continueAfterFailure = false
        app.launchArguments = ["-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        app.launch()
        let settings = app.buttons["home.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 15))
        settings.tap()
        XCTAssertTrue(app.navigationBars["설정"].waitForExistence(timeout: 5))
        let agents = app.buttons["chart.agent.settings"]
        if !installed {
            XCTAssertFalse(agents.waitForExistence(timeout: 3))
            XCTAssertFalse(app.staticTexts["AI Agents"].exists)
            return
        }
        XCTAssertTrue(agents.waitForExistence(timeout: 5))
        agents.tap()
        XCTAssertTrue(app.collectionViews["chart.agent.list"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.switches["chart.agent.requests"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["chart.agent.qr"].exists)
        #else
        throw XCTSkip("Dedicated simulator only")
        #endif
    }

}
