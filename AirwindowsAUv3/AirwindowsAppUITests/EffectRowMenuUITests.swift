//
//  EffectRowMenuUITests.swift
//  AirwindowsAppUITests
//
//  Touching and holding an effect in the browser list opens a menu with
//  shortcuts to the effect card's buttons. This checks that the menu
//  appears, that "Select" in it loads the effect, and — the part most
//  likely to break — that an ordinary tap on a row still behaves as before
//  (it raises the preview card instead of opening the menu).
//

import XCTest

final class EffectRowMenuUITests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    func testTouchAndHoldOnAnEffectRowOffersSelect() {
        let app = XCUIApplication()
        app.launch()

        // A fresh launch opens the browser; if an effect is already loaded
        // (a pinned default), open the browser from the header instead.
        let allRow = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@", "All")).firstMatch
        if !allRow.waitForExistence(timeout: 30) {
            app.buttons["Browse effects"].firstMatch.tap()
            XCTAssertTrue(allRow.waitForExistence(timeout: 10), "the browser's 'All' row should appear")
        }
        allRow.tap()
        let firstRow = app.descendants(matching: .any).matching(identifier: "effectRow").firstMatch
        XCTAssertTrue(firstRow.waitForExistence(timeout: 15), "the effect list should appear")

        // An ordinary tap still raises the preview card, not the menu.
        firstRow.tap()
        let cardSelect = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Select ")).firstMatch
        XCTAssertTrue(cardSelect.waitForExistence(timeout: 5), "a tap should raise the preview card with its Select button")
        XCTAssertFalse(app.buttons["Make Default Effect"].exists, "a tap should not open the touch-and-hold menu")

        // Touch and hold opens the menu; Select in it loads the effect.
        firstRow.press(forDuration: 1.0)
        let menuSelect = app.buttons["Select"].firstMatch
        XCTAssertTrue(menuSelect.waitForExistence(timeout: 5), "touch and hold should open a menu with Select")
        XCTAssertTrue(app.buttons["Add to Favorites"].exists || app.buttons["Remove from Favorites"].exists,
                      "the menu should offer the favorite toggle")
        menuSelect.tap()
        XCTAssertTrue(app.descendants(matching: .any)["effectDetailView"].waitForExistence(timeout: 15),
                      "choosing Select in the menu should load the effect")
    }
}
