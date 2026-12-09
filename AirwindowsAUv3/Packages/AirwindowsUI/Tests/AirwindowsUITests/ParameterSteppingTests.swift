//
//  ParameterSteppingTests.swift
//  AirwindowsUI package tests
//
//  Checks the arithmetic behind VoiceOver's swipe-to-adjust and the haptic
//  tick (ParameterStepping), and how the system text size feeds the UI
//  scale (UIScaleConfig). Run from Packages/AirwindowsUI on a simulator:
//  xcodebuild test -scheme AirwindowsUI -destination 'platform=iOS Simulator,name=<an installed iPad>'
//

import SwiftUI
import XCTest
@testable import AirwindowsUI

final class ParameterSteppingTests: XCTestCase {
    func testContinuousParameterMovesFivePercentPerNotch() {
        XCTAssertEqual(ParameterStepping.nudged(0.50, up: true, stepCount: 0), 0.55, accuracy: 1e-9)
        XCTAssertEqual(ParameterStepping.nudged(0.50, up: false, stepCount: 0), 0.45, accuracy: 1e-9)
    }

    func testContinuousParameterStopsAtTheEndsOfItsRange() {
        XCTAssertEqual(ParameterStepping.nudged(0.98, up: true, stepCount: 0), 1.0)
        XCTAssertEqual(ParameterStepping.nudged(0.02, up: false, stepCount: 0), 0.0)
    }

    func testWiderRangeMovesFivePercentOfThatRange() {
        // The In / Out level pots run 0...2, so one notch is 0.1.
        XCTAssertEqual(ParameterStepping.nudged(1.0, up: true, stepCount: 0, in: 0...2), 1.1, accuracy: 1e-9)
        XCTAssertEqual(ParameterStepping.nudged(1.95, up: true, stepCount: 0, in: 0...2), 2.0)
    }

    func testSteppedParameterMovesToTheNeighbouringCaseCentre() {
        // Four cases: centres at 0.125, 0.375, 0.625, 0.875.
        XCTAssertEqual(ParameterStepping.nudged(0.125, up: true, stepCount: 4), 0.375, accuracy: 1e-9)
        XCTAssertEqual(ParameterStepping.nudged(0.625, up: false, stepCount: 4), 0.375, accuracy: 1e-9)
    }

    func testSteppedParameterSnapsEvenFromAnOffCentreValue() {
        // 0.30 lies in case 1 (0.25 ..< 0.50); one notch up is case 2's centre.
        XCTAssertEqual(ParameterStepping.nudged(0.30, up: true, stepCount: 4), 0.625, accuracy: 1e-9)
    }

    func testSteppedParameterStaysOnTheFirstAndLastCase() {
        XCTAssertEqual(ParameterStepping.nudged(0.875, up: true, stepCount: 4), 0.875, accuracy: 1e-9)
        XCTAssertEqual(ParameterStepping.nudged(0.125, up: false, stepCount: 4), 0.125, accuracy: 1e-9)
    }

    func testStepIndexNamesTheCaseAValueFallsIn() {
        XCTAssertEqual(ParameterStepping.stepIndex(of: 0.0, stepCount: 4), 0)
        XCTAssertEqual(ParameterStepping.stepIndex(of: 0.49, stepCount: 4), 1)
        XCTAssertEqual(ParameterStepping.stepIndex(of: 0.50, stepCount: 4), 2)
        XCTAssertEqual(ParameterStepping.stepIndex(of: 1.0, stepCount: 4), 3)
    }

    func testStepIndexIsNilForAContinuousParameter() {
        XCTAssertNil(ParameterStepping.stepIndex(of: 0.5, stepCount: 0))
        XCTAssertNil(ParameterStepping.stepIndex(of: 0.5, stepCount: 1))
    }
}

final class TextSizeScaleTests: XCTestCase {
    func testDefaultTextSizeLeavesTheScaleAlone() {
        XCTAssertEqual(UIScaleConfig.effectiveScale(base: 1.0, textSize: .large), 1.0)
        XCTAssertEqual(UIScaleConfig.effectiveScale(base: 0.9, textSize: .large), 0.9, accuracy: 1e-9)
    }

    func testLargerTextMakesTheUILarger() {
        XCTAssertGreaterThan(UIScaleConfig.effectiveScale(base: 1.0, textSize: .xxxLarge), 1.0)
        XCTAssertGreaterThan(
            UIScaleConfig.effectiveScale(base: 1.0, textSize: .accessibility3),
            UIScaleConfig.effectiveScale(base: 1.0, textSize: .xxxLarge)
        )
    }

    func testSmallerTextMakesTheUISmallerButNotBelowTheSlidersMinimum() {
        XCTAssertLessThan(UIScaleConfig.effectiveScale(base: 1.0, textSize: .xSmall), 1.0)
        XCTAssertEqual(UIScaleConfig.effectiveScale(base: UIScaleConfig.minimum, textSize: .xSmall), UIScaleConfig.minimum)
    }

    func testLargestTextIsCappedSoControlsStillFitASmallHostWindow() {
        XCTAssertEqual(
            UIScaleConfig.effectiveScale(base: UIScaleConfig.maximum, textSize: .accessibility5),
            UIScaleConfig.maximumWithLargerText
        )
    }
}
