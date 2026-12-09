//
//  ParameterStepping.swift
//  AirwindowsUI package — shared by AirwindowsApp + AirwindowsAUExtension
//
//  The arithmetic for moving a parameter one notch at a time, kept apart
//  from the views so it can be read (and tested) on its own.
//
//  Two things use it:
//
//  - VoiceOver. A fader or pot is an "adjustable" element: the user swipes
//    up or down with one finger and the value moves one notch. Dragging,
//    which is how a sighted user sets a value, is not available to them.
//  - The haptic tick. While a finger drags a stepped parameter, the phone
//    ticks each time the value crosses into a new case, so we need to know
//    which case a value belongs to.
//
//  Background on stepped parameters: Chris Johnson's effects store every
//  parameter as a number from 0 to 1. A parameter with N discrete choices
//  ("popup" parameters) splits that range into N equal bins; choice k owns
//  the bin from k/N to (k+1)/N, and its safest value is the bin's centre,
//  (k + 0.5) / N.
//

import Foundation

public enum ParameterStepping {
    /// How far one VoiceOver swipe moves a continuous parameter, as a
    /// fraction of its range. 5% is half the system slider's 10%: these
    /// are audio parameters, where a tenth of the range is a coarse jump.
    public static let continuousNotch: Double = 0.05

    /// Which case (0-based) a value falls in, for a parameter with
    /// `stepCount` cases. Returns nil for a continuous parameter.
    public static func stepIndex(of value: Double, stepCount: Int, in range: ClosedRange<Double> = 0...1) -> Int? {
        let span = range.upperBound - range.lowerBound
        guard stepCount >= 2, span > 0 else { return nil }
        let normalized = (value - range.lowerBound) / span
        return min(stepCount - 1, max(0, Int((normalized * Double(stepCount)).rounded(.down))))
    }

    /// The value at the centre of case `index`.
    public static func center(ofStep index: Int, stepCount: Int, in range: ClosedRange<Double> = 0...1) -> Double {
        let span = range.upperBound - range.lowerBound
        return range.lowerBound + (Double(index) + 0.5) / Double(stepCount) * span
    }

    /// The value one notch above (`up == true`) or below the given one.
    /// A stepped parameter moves to the neighbouring case's centre; a
    /// continuous one moves by `continuousNotch` of the range. The result
    /// never leaves the range.
    public static func nudged(
        _ value: Double,
        up: Bool,
        stepCount: Int,
        in range: ClosedRange<Double> = 0...1
    ) -> Double {
        if let index = stepIndex(of: value, stepCount: stepCount, in: range) {
            let next = min(stepCount - 1, max(0, index + (up ? 1 : -1)))
            return center(ofStep: next, stepCount: stepCount, in: range)
        }
        let notch = (range.upperBound - range.lowerBound) * continuousNotch
        return min(range.upperBound, max(range.lowerBound, value + (up ? notch : -notch)))
    }
}
