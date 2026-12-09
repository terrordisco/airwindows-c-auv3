//
//  SystemAccessibility.swift
//  AirwindowsUI package — shared by AirwindowsApp + AirwindowsAUExtension
//
//  How the plugin answers three of the system's accessibility settings.
//  Views read the setting from the environment and pass it to a helper
//  here, so each rule is written once.
//
//  1. Reduce Motion (Settings › Accessibility › Motion). People turn it on because sliding and zooming
//  screens make them dizzy or nauseous. Apple's guidance is to keep the
//  change visible but replace the movement with a fade.
//
//  The drawers and browser pages slide in from an edge. Each of those
//  transitions is written `.slide(from: .trailing, reduceMotion: reduceMotion)`
//  so that with the setting on, the same panel fades in where it stands.
//
//  2. Increase Contrast (Settings › Accessibility › Display & Text Size).
//     Faint grey outlines and tracks are drawn darker: `outlineOpacity`.
//     The menu's unchosen options are drawn readable: `unchosenOptionInk`.
//
//  3. Larger Text (same settings page, or the Text Size control). The
//     plugin has its own size slider in the menu; the system's text size
//     multiplies it: `UIScaleConfig.textSizeFactor` in UIScale.swift.
//

import SwiftUI

/// Opacity for the faint grey lines the eye uses to find a control: the
/// unlit part of a fader track or pot arc, and button outlines. With the
/// system's "Increase Contrast" on (Settings › Accessibility › Display &
/// Text Size) they are drawn clearly darker, because at their normal
/// strength a person with low vision cannot see where the track runs.
public func outlineOpacity(_ normal: Double, contrast: ColorSchemeContrast) -> Double {
    contrast == .increased ? max(normal, 0.7) : normal
}

/// Ink for the options that are NOT chosen in the menu's "A / B / C"
/// indicators ("Auto / Night / Day"). Normally faint, so the chosen one
/// stands out; with Increase Contrast on they must still be readable, so
/// they use the full secondary colour and the chosen one is told apart by
/// its darker primary ink alone.
public func unchosenOptionInk(contrast: ColorSchemeContrast) -> Color {
    Color.secondary.opacity(contrast == .increased ? 1.0 : 0.6)
}

public extension AnyTransition {
    /// Slides in from `edge`, or just fades when Reduce Motion is on.
    /// Pass the view's `@Environment(\.accessibilityReduceMotion)` value.
    static func slide(from edge: Edge, reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .move(edge: edge)
    }
}
