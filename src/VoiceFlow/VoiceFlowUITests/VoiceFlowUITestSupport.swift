import XCTest

enum VoiceFlowUITestSuite {
    static let defaultTimeout: TimeInterval = 3
}

enum RecordingUIStatus {
    case recording
    case ready
}

extension XCTestCase {
    func launchVoiceFlowApp(
        language: String,
        locale: String,
        extraArguments: [String] = ["-uiTestMode"]
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = extraArguments + [
            "-uiTestResetPreferences",
            "-AppleLanguages",
            "(\(language))",
            "-AppleLocale",
            locale,
        ]
        app.launch()
        _ = app.buttons["record.startButton"].waitForExistence(timeout: 10)
        return app
    }

    func waitForRecordingState(
        _ status: RecordingUIStatus,
        in app: XCUIApplication,
        timeout: TimeInterval = VoiceFlowUITestSuite.defaultTimeout
    ) -> Bool {
        switch status {
        case .recording:
            return app.buttons["record.stopButton"].waitForExistence(timeout: timeout)
        case .ready:
            let deadline = Date().addingTimeInterval(timeout)
            while Date() < deadline {
                for label in ["Copied to clipboard.", "已复制到剪贴板。"] {
                    if app.staticTexts[label].exists {
                        return true
                    }
                }
                if app.buttons["record.startButton"].exists, !app.buttons["record.stopButton"].exists {
                    return true
                }
                RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            }
            return false
        }
    }

    func waitForValue(
        of element: XCUIElement,
        containing text: String,
        timeout: TimeInterval = VoiceFlowUITestSuite.defaultTimeout
    ) -> Bool {
        guard element.waitForExistence(timeout: timeout) else { return false }
        let predicate = NSPredicate(format: "value CONTAINS %@", text)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
    }

    func waitForLabel(
        of element: XCUIElement,
        containing text: String,
        timeout: TimeInterval = VoiceFlowUITestSuite.defaultTimeout
    ) -> Bool {
        // XCTest's existence wait plus predicate polling can spend two
        // seconds before its first label check, missing a two-second toast.
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if element.exists, element.label.contains(text) { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline
        return false
    }

    func openSettings(in app: XCUIApplication, label: String) {
        for candidate in ["tab.settings", label, "Settings", "设置"] {
            let button = app.tabBars.buttons[candidate]
            if button.waitForExistence(timeout: 1) {
                button.tap()
                return
            }
        }

        // In a vertical rail (iPhone Duo outer display) the tab bar is not
        // exposed as a tab bar element; its items are plain buttons.
        for candidate in ["tab.settings", label] {
            let railButton = app.buttons[candidate].firstMatch
            if railButton.waitForExistence(timeout: 1) {
                railButton.tap()
                return
            }
        }

        let tabBar = app.tabBars.firstMatch
        if tabBar.waitForExistence(timeout: 1) {
            tabBar.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5)).tap()
            return
        }

        XCTFail("Settings tab was not found")
    }

    func openRecord(in app: XCUIApplication, label: String) {
        for candidate in ["tab.record", label, "Record", "录音"] {
            let button = app.tabBars.buttons[candidate]
            if button.waitForExistence(timeout: 1) {
                button.tap()
                return
            }
        }

        // Vertical rail: match the tab by identifier only, because the
        // Record capsule on the page is also labelled "Record".
        let railButton = app.buttons["tab.record"].firstMatch
        if railButton.waitForExistence(timeout: 1) {
            railButton.tap()
            return
        }

        let tabBar = app.tabBars.firstMatch
        if tabBar.waitForExistence(timeout: 1) {
            tabBar.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)).tap()
            return
        }

        XCTFail("Record tab was not found")
    }

    func tapSegment(_ segmentedControl: XCUIElement, index: Int) {
        let segment = segmentedControl.buttons.element(boundBy: index)
        if segment.waitForExistence(timeout: 1) {
            segment.tap()
            return
        }
        let positions = [0.17, 0.5, 0.83]
        let position = positions[min(index, positions.count - 1)]
        segmentedControl.coordinate(withNormalizedOffset: CGVector(dx: position, dy: 0.5)).tap()
    }

    func scrollSettingsToTop(in app: XCUIApplication) {
        let scrollContainer = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.scrollViews.firstMatch
        guard scrollContainer.waitForExistence(timeout: 1) else { return }
        for _ in 0..<3 {
            scrollContainer.swipeDown()
        }
    }

    func reveal(_ element: XCUIElement, in app: XCUIApplication, attempts: Int = 4) -> Bool {
        if element.waitForExistence(timeout: 1) { return true }
        scrollSettingsToTop(in: app)
        if element.waitForExistence(timeout: 1) { return true }
        let scrollContainer = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.scrollViews.firstMatch
        for _ in 0..<attempts {
            scrollContainer.swipeUp()
            if element.waitForExistence(timeout: 1) { return true }
        }
        return false
    }
}
