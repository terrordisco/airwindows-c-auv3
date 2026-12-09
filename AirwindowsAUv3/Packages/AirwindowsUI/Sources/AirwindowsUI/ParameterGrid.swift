//
//  ParameterGrid.swift
//  AirwindowsUI package — shared by AirwindowsApp + AirwindowsAUExtension
//
//  Lays out the current effect's parameters inside EffectDetailView,
//  one ParameterRow per parameter. Each row picks LinearFader or
//  RotaryPot based on the useRotaryPots flag, which originates in
//  AirwindowsAUView's auto/sliders/pots preference.
//

import SwiftUI

/// A single parameter row: enclosed-alphanumeric glyph + name + (value + label),
/// with either a horizontal slider (default) or a rotary pot below — chosen
/// by the `useRotaryPots` flag, which the user toggles via the chip in
/// EffectDetailView's header. The pot variant uses a smaller, centered
/// RotaryPot that takes up less vertical real estate; layout-wise the row
/// still reserves the same vertical strip so the grid doesn't reflow when
/// the user toggles.
public struct ParameterRow: View {
    public let index: Int  // 0-based, used for the numbered glyph
    public let name: String
    public let displayValue: String
    public let label: String
    public let useRotaryPots: Bool
    /// 0 = continuous parameter; N≥2 = stepped/popup. Forwarded to the
    /// LinearFader / RotaryPot so they render step dots and snap on release.
    public let stepCount: Int
    /// The value a fresh instance of this effect assigns to this parameter.
    /// Double-tapping the fader or pot resets to it.
    public let defaultValue: Double
    /// Locked: keeps its value through Randomize / Reset. Draws dimmed with a
    /// padlock. Still adjustable by hand.
    public let isLocked: Bool
    /// Long-press handler (toggles the lock). nil = the setting is off.
    public let onToggleLock: (() -> Void)?
    @Binding public var value: Double

    /// Global UI scale — multiplies this row's fonts, glyph circle, pot size,
    /// and internal spacing so the whole row grows/shrinks as one piece.
    @Environment(\.uiScale) private var uiScale

    public init(
        index: Int,
        name: String,
        displayValue: String,
        label: String,
        value: Binding<Double>,
        useRotaryPots: Bool = false,
        stepCount: Int = 0,
        defaultValue: Double = 0.5,
        isLocked: Bool = false,
        onToggleLock: (() -> Void)? = nil
    ) {
        self.index = index
        self.name = name
        self.displayValue = displayValue
        self.label = label
        self.useRotaryPots = useRotaryPots
        self.stepCount = stepCount
        self.defaultValue = defaultValue
        self.isLocked = isLocked
        self.onToggleLock = onToggleLock
        self._value = value
    }

    /// Long press toggles the lock when the setting is on. Simultaneous with
    /// the control's own drag: a still finger for 0.6s locks, a moving one
    /// adjusts. A LOCKED control is disabled — no drag, no double-tap reset —
    /// and dims to read as "held"; only the long press (attached outside the
    /// disabled subtree) still works, to unlock it.
    ///
    /// VoiceOver sees the whole thing as one adjustable element, described
    /// here rather than on the control inside, because a locked control is
    /// disabled and a disabled view cannot offer the "Unlock" action.
    @ViewBuilder
    private func lockable<V: View>(_ control: V, identifier: String) -> some View {
        control
            .disabled(isLocked)
            .opacity(isLocked ? 0.45 : 1)
            .contentShape(Rectangle())
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.6)
                    .onEnded { _ in onToggleLock?() },
                // `.subviews` keeps the control's own drag and double-tap
                // alive while the long press is off. `.none` disables every
                // gesture in the subtree, the control's included; iOS 17 honours
                // that literally and the fader goes dead (iOS 18+ let the drag
                // through anyway, which hid it until 2026-11-02).
                including: onToggleLock == nil ? .subviews : .all
            )
            .accessibilityElement()
            .accessibilityIdentifier(identifier)
            .accessibilityLabel(name)
            .accessibilityValue(isLocked ? "\(formattedValue), locked" : formattedValue)
            // One-finger swipe up / down moves the value one notch: the
            // VoiceOver equivalent of dragging. A locked parameter stays put.
            .accessibilityAdjustableAction { direction in
                guard !isLocked else { return }
                switch direction {
                case .increment: value = ParameterStepping.nudged(value, up: true, stepCount: stepCount)
                case .decrement: value = ParameterStepping.nudged(value, up: false, stepCount: stepCount)
                @unknown default: break
                }
            }
            // The two touch-only gestures, offered by name in VoiceOver's
            // actions rotor: double-tap (reset) and long press (lock).
            .accessibilityAction(named: Text("Reset to Default")) {
                guard !isLocked else { return }
                value = defaultValue
            }
            .modifier(LockAccessibilityAction(isLocked: isLocked, onToggleLock: onToggleLock))
    }

    /// Small padlock beside the value when locked.
    @ViewBuilder
    private var lockGlyph: some View {
        if isLocked {
            Image(systemName: "lock.fill")
                .font(.system(size: 11 * uiScale, weight: .semibold))
                .foregroundStyle(.secondary)
                .accessibilityLabel("Locked")
        }
    }

    public var body: some View {
        Group {
            if useRotaryPots {
                potBody
            } else {
                sliderBody
            }
        }
        .helpTip(helpText)
    }

    /// What help mode says about this control (see HelpCopy).
    private var helpText: String {
        isLocked
            ? HelpCopy.lockedParameter(name: name)
            : HelpCopy.parameter(name: name, stepCount: stepCount, lockingEnabled: onToggleLock != nil)
    }

    /// Pot layout — compact, vertical, designed to tile in a flowing grid:
    /// ```
    ///     [#] Name           ← centered as a unit; name left-aligned
    ///     [#] Reaction         within itself so it wraps cleanly
    ///         Speed
    ///       [ pot ]
    ///        value
    /// ```
    /// The number+name pair is centered horizontally as one unit (Spacers
    /// either side push them inward). The parameter name uses leading
    /// multiline alignment so on the rare 14-char name like "Reaction Speed"
    /// the second line tucks under the first instead of zig-zagging. The
    /// display value sits centered under the pot it belongs to.
    private var potBody: some View {
        VStack(spacing: 5 * uiScale) {
            HStack(alignment: .top, spacing: 10 * uiScale) {
                Spacer(minLength: 0)

                Text("\(index + 1)")
                    .font(.system(size: 13 * uiScale, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 24 * uiScale, height: 24 * uiScale)
                    .overlay(
                        Circle()
                            .stroke(Color.secondary.opacity(0.4), lineWidth: 1.2)
                    )
                    // Optical-alignment nudge: the circle's geometric center
                    // sits a hair below where the eye expects it to align with
                    // the title's cap height. Shift up 1pt; balance with the
                    // title's +2pt nudge below to land on the same baseline.
                    .offset(y: -1 * uiScale)

                Text(name)
                    .font(.system(size: 15 * uiScale, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .offset(y: 2 * uiScale)

                Spacer(minLength: 0)
            }
            // VoiceOver: the pot below is the one element for this
            // parameter (it speaks the name and the value), so the number,
            // name and readout are not read a second time.
            .accessibilityHidden(true)

            // Empty label — the name already sits in the header above.
            // `.scrollDragControl()` keeps a touch that lands on the pot from
            // scrolling the workspace, so the drag adjusts the value instead.
            // Size carries the global UI scale; RotaryPot derives its text
            // sizes from `size`, so caption + readout scale with it.
            lockable(
                RotaryPot(
                    value: $value,
                    label: "",
                    size: 56 * uiScale,
                    defaultValue: defaultValue,
                    stepCount: stepCount
                )
                .scrollDragControl(),
                identifier: "parameterPot"
            )

            HStack(spacing: 4 * uiScale) {
                lockGlyph
                Text(formattedValue)
                    .font(.system(size: 13 * uiScale).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .multilineTextAlignment(.center)
            }
            .accessibilityHidden(true)
        }
    }

    private var sliderBody: some View {
        VStack(alignment: .leading, spacing: 6 * uiScale) {
            HStack(spacing: 10 * uiScale) {
                Text("\(index + 1)")
                    .font(.system(size: 15 * uiScale, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 32 * uiScale, height: 32 * uiScale)
                    .overlay(
                        Circle()
                            .stroke(Color.secondary.opacity(0.4), lineWidth: 1.5)
                    )

                Text(name)
                    .font(.system(size: 17 * uiScale, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .opacity(isLocked ? 0.45 : 1)

                Spacer(minLength: 8 * uiScale)

                lockGlyph
                Text(formattedValue)
                    .font(.system(size: 15 * uiScale).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            // VoiceOver: the fader below is the one element for this
            // parameter (it speaks the name and the value), so the number,
            // name and readout are not read a second time.
            .accessibilityHidden(true)

            // Custom fader: relative-drag, no touch-teleport. See LinearFader.swift.
            // Double-tap resets to the effect's default for this parameter.
            // `.scrollDragControl()` keeps a touch that lands on the fader from
            // scrolling the workspace, so the drag adjusts the value instead.
            lockable(
                LinearFader(value: $value, defaultValue: defaultValue, stepCount: stepCount)
                    .scrollDragControl(),
                identifier: "parameterFader"
            )
        }
    }

    /// Concatenates the display value with the parameter's unit label, when
    /// the label is non-empty. For example: `18.0 dB`. Many Airwindows
    /// effects leave the label empty; in that case we show just the value.
    private var formattedValue: String {
        let label = self.label.trimmingCharacters(in: .whitespaces)
        guard !label.isEmpty else { return displayValue }
        return "\(displayValue) \(label)"
    }

}

/// Adds "Lock" / "Unlock" to a parameter's VoiceOver actions, but only when
/// the long-press-to-lock setting is on (otherwise there is nothing to offer).
private struct LockAccessibilityAction: ViewModifier {
    let isLocked: Bool
    let onToggleLock: (() -> Void)?

    func body(content: Content) -> some View {
        if let onToggleLock {
            content.accessibilityAction(named: Text(isLocked ? "Unlock" : "Lock"), onToggleLock)
        } else {
            content
        }
    }
}

/// Parameter grid with adaptive column count.
///
/// Column rules (matching Figma spec):
/// - 0 params: shows nothing (caller decides what to render)
/// - 1–2 params: 1 column
/// - 3–6 params: 2 columns
/// - 7+ params: 3 columns
public struct ParameterGrid: View {
    public let parameterCount: Int
    public let parameterNames: [String]
    public let parameterDisplays: [String]
    public let parameterLabels: [String]
    /// Per-parameter step count. Empty array or zeros → all continuous.
    /// Non-zero entries flag stepped/popup parameters; the corresponding row
    /// renders step dots and snaps on release.
    public let parameterStepCounts: [Int]
    /// Per-parameter default values (what a fresh effect instance assigns).
    /// Drives double-tap-to-reset on each fader/pot. Empty array or missing
    /// entries fall back to 0.5.
    public let parameterDefaults: [Double]
    public let useRotaryPots: Bool
    /// Optional cap on the slider layout's column count. The compact layout
    /// passes 1 so faders stack in a single full-width column regardless of
    /// parameter count. nil = the count-based rule below. Pots ignore this:
    /// their adaptive grid already reflows with the available width.
    public let maxSliderColumns: Int?
    /// Locked parameter indices (dimmed, padlocked) and the long-press
    /// toggle. nil `onToggleLock` = the long-press-to-lock setting is off.
    public let lockedIndices: Set<Int>
    public let onToggleLock: ((Int) -> Void)?
    @Binding public var parameterValues: [Double]

    /// Global UI scale — multiplies column widths, column spacing, and row
    /// spacing. Scaling the adaptive pot column widths is what makes pots
    /// reflow: at a smaller scale the columns are narrower, so more pots fit
    /// per row — genuine "see more," not just a zoom.
    @Environment(\.uiScale) private var uiScale

    public init(
        parameterCount: Int,
        parameterNames: [String],
        parameterDisplays: [String],
        parameterLabels: [String],
        parameterValues: Binding<[Double]>,
        parameterStepCounts: [Int] = [],
        parameterDefaults: [Double] = [],
        useRotaryPots: Bool = false,
        maxSliderColumns: Int? = nil,
        lockedIndices: Set<Int> = [],
        onToggleLock: ((Int) -> Void)? = nil
    ) {
        self.parameterCount = parameterCount
        self.parameterNames = parameterNames
        self.parameterDisplays = parameterDisplays
        self.parameterLabels = parameterLabels
        self.parameterStepCounts = parameterStepCounts
        self.parameterDefaults = parameterDefaults
        self.useRotaryPots = useRotaryPots
        self.maxSliderColumns = maxSliderColumns
        self.lockedIndices = lockedIndices
        self.onToggleLock = onToggleLock
        self._parameterValues = parameterValues
    }

    public var body: some View {
        if parameterCount == 0 {
            EmptyView()
        } else if useRotaryPots {
            // Pots tile in an adaptive grid that reflows with the available
            // width: as the plugin window grows, more pots fit per row. Each
            // column is constrained between `potColumnMinWidth` and
            // `potColumnMaxWidth` so the cells stay tight around the 56pt pot
            // instead of stretching like the slider rows do.
            LazyVGrid(columns: potColumns, alignment: .center, spacing: rowSpacing) {
                rows
            }
        } else {
            LazyVGrid(columns: sliderColumns, alignment: .leading, spacing: rowSpacing) {
                rows
            }
        }
    }

    @ViewBuilder
    private var rows: some View {
        ForEach(0..<parameterCount, id: \.self) { i in
            ParameterRow(
                index: i,
                name: safeName(at: i),
                displayValue: safeDisplay(at: i),
                label: safeLabel(at: i),
                value: Binding(
                    get: { parameterValues.indices.contains(i) ? parameterValues[i] : 0 },
                    set: { newValue in
                        guard parameterValues.indices.contains(i) else { return }
                        parameterValues[i] = newValue
                    }
                ),
                useRotaryPots: useRotaryPots,
                stepCount: safeStepCount(at: i),
                defaultValue: safeDefault(at: i),
                isLocked: lockedIndices.contains(i),
                onToggleLock: onToggleLock.map { toggle in { toggle(i) } }
            )
        }
    }

    private func safeStepCount(at i: Int) -> Int {
        parameterStepCounts.indices.contains(i) ? parameterStepCounts[i] : 0
    }

    private func safeDefault(at i: Int) -> Double {
        parameterDefaults.indices.contains(i) ? parameterDefaults[i] : 0.5
    }

    /// Bounds for an adaptive pot column. Wider cells with tighter spacing
    /// between them — the previous 80/38 ratio left too little text space
    /// for parameter names like "Reaction Speed" relative to the empty
    /// gutters between cells. Now ~85% of horizontal real estate is the
    /// cell itself, ~15% the inter-cell gap.
    private let potColumnMinWidth: CGFloat = 115
    private let potColumnMaxWidth: CGFloat = 140
    private let potColumnSpacing: CGFloat = 18

    /// Vertical gap between rows. Deliberately roomy: the gaps double as the
    /// single-finger scroll handles for `ParameterScrollView` (a touch on a
    /// control adjusts it instead of scrolling), so there has to be empty space
    /// to grab between the controls. Scaled so dense (small-scale) layouts
    /// tighten the gaps too.
    private var rowSpacing: CGFloat { 32 * uiScale }

    private var potColumns: [GridItem] {
        [
            GridItem(
                .adaptive(minimum: potColumnMinWidth * uiScale, maximum: potColumnMaxWidth * uiScale),
                spacing: potColumnSpacing * uiScale,
                alignment: .top
            )
        ]
    }

    private var sliderColumns: [GridItem] {
        let columnCount: Int = {
            switch parameterCount {
            case 0...2: return 1
            case 3...6: return 2
            case 7...12: return 3
            default: return 4
            }
        }()
        let capped = maxSliderColumns.map { Swift.max(1, Swift.min($0, columnCount)) } ?? columnCount
        return Array(
            repeating: GridItem(.flexible(), spacing: 28 * uiScale, alignment: .top),
            count: capped
        )
    }

    private func safeName(at i: Int) -> String {
        parameterNames.indices.contains(i) ? parameterNames[i] : ""
    }

    private func safeDisplay(at i: Int) -> String {
        parameterDisplays.indices.contains(i) ? parameterDisplays[i] : ""
    }

    private func safeLabel(at i: Int) -> String {
        parameterLabels.indices.contains(i) ? parameterLabels[i] : ""
    }
}

// MARK: - Preview

#Preview("1 column (2 params)") {
    GridPreviewWrapper(count: 2)
        .padding(40)
        .background(Color.white)
}

#Preview("2 columns (4 params)") {
    GridPreviewWrapper(count: 4)
        .padding(40)
        .background(Color.white)
}

#Preview("3 columns (8 params)") {
    GridPreviewWrapper(count: 8)
        .padding(40)
        .background(Color.white)
}

private struct GridPreviewWrapper: View {
    let count: Int
    @State private var values: [Double] = Array(repeating: 0.5, count: 10)

    var body: some View {
        ParameterGrid(
            parameterCount: count,
            parameterNames: (0..<count).map { "Param \($0 + 1)" },
            parameterDisplays: (0..<count).map { _ in "0.50" },
            parameterLabels: (0..<count).map { $0 == 0 ? "dB" : "" },
            parameterValues: $values
        )
        .frame(width: 700)
    }
}
