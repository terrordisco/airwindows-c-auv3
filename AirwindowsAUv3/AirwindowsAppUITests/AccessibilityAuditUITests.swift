//
//  AccessibilityAuditUITests.swift
//  AirwindowsAppUITests
//
//  Runs Apple's built-in accessibility audit (the same checks as Xcode's
//  Accessibility Inspector) on the three screens a person spends time in:
//  the effect page, the menu drawer and the browser drawer.
//
//  It is a tool for whoever is changing the UI, not a gate on releases:
//  opt in with TEST_RUNNER_ACCESSIBILITY_AUDIT=1, otherwise the test skips.
//  The reason is that the audit runs on whichever effect is first in the
//  list, and that changes most weeks when new effects arrive. A finding on
//  a new effect's page must not stop the unattended Monday release.
//
//      TEST_RUNNER_ACCESSIBILITY_AUDIT=1 xcodebuild test … \
//          -only-testing:AirwindowsAppUITests/AccessibilityAuditUITests
//
//  What is checked: that VoiceOver can find and describe every control,
//  that controls carry the right traits (button, adjustable …), and that
//  touch targets are big enough.
//
//  What is left out, and why:
//
//  - Dynamic Type. It flags every fixed font size. This UI uses fixed
//    sizes on purpose: they all multiply one scale, and the system text
//    size feeds into that scale (`UIScaleConfig.effectiveScale`).
//  - Contrast. It reports all the grey secondary text (value readouts,
//    parameter numbers, the description) as "nearly passed", and in the
//    drawers it also measures the dimmed page behind them. The secondary
//    grey is the system's own colour, which iOS darkens by itself when
//    Increase Contrast is on.
//  - Text clipped. It reports single-line labels that are not cut off, and
//    list rows that are merely scrolled half out of view.
//

import XCTest

final class AccessibilityAuditUITests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = true
    }

    private static let checks: XCUIAccessibilityAuditType = [
        .elementDetection, .hitRegion, .sufficientElementDescription, .trait
    ]

    func testEffectPageMenuAndBrowserPassTheAccessibilityAudit() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ACCESSIBILITY_AUDIT"] == "1",
                          "the accessibility audit runs only with TEST_RUNNER_ACCESSIBILITY_AUDIT=1")
        let app = XCUIApplication()
        app.launch()
        landOnEffectPage(app)
        try audit(app, screen: "effect page")

        app.buttons["Menu"].firstMatch.tap()
        let closeMenu = app.buttons["Close menu"].firstMatch
        XCTAssertTrue(closeMenu.waitForExistence(timeout: 5), "the menu should open")
        try audit(app, screen: "menu")
        closeMenu.tap()
        // The drawer takes a moment to slide away; wait until it is gone.
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: closeMenu)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 5), .completed, "the menu should close")

        app.buttons["Browse effects"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Close browser"].firstMatch.waitForExistence(timeout: 5), "the browser should open")
        try audit(app, screen: "browser")
    }

    /// Runs the audit and fails the test once per finding, naming the
    /// screen and the element so the failure says where to look.
    private func audit(_ app: XCUIApplication, screen: String) throws {
        try app.performAccessibilityAudit(for: Self.checks) { issue in
            let element = issue.element.map { "'\($0.label)' id='\($0.identifier)' frame=\($0.frame)" } ?? "no element"
            XCTFail("Accessibility audit, \(screen): \(issue.compactDescription) — \(element)")
            return true  // reported above with the screen's name; don't report twice
        }
    }

    /// Lands on an effect page: straight away if a default effect is set,
    /// otherwise through the browser (same path as FaderDragUITests).
    private func landOnEffectPage(_ app: XCUIApplication) {
        let detail = app.descendants(matching: .any)["effectDetailView"]
        if detail.waitForExistence(timeout: 15) { return }
        let allRow = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@", "All")).firstMatch
        XCTAssertTrue(allRow.waitForExistence(timeout: 30), "browser 'All' row should appear")
        allRow.tap()
        let firstRow = app.descendants(matching: .any).matching(identifier: "effectRow").firstMatch
        XCTAssertTrue(firstRow.waitForExistence(timeout: 15), "effect list should appear")
        firstRow.tap()
        let select = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Select ")).firstMatch
        if select.waitForExistence(timeout: 5) { select.tap() }
        XCTAssertTrue(detail.waitForExistence(timeout: 15), "effect page should appear")
    }
}
