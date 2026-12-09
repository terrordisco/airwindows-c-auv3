//
//  AirwindowsAUView.swift
//  AirwindowsAUExtension target — root SwiftUI view for the AUv3 plugin
//
//  Same plugin UI used by both targets. The host-shell app reaches this
//  same view via ContentView; the AUv3 extension reaches it via
//  AUv3ViewController → UIHostingController → AirwindowsAUView.
//
//  Owns the two top-level UI states:
//
//    - showBrowser:   the effect browser drawer (CompactBrowserView), slid
//                     in from the left over the dimmed workspace. Forced
//                     open at launch so the user must pick something —
//                     opening "into" an effect would hide the breadth of
//                     the plugin.
//    - currentBrowseModel (via viewModel): which effect (if any) is
//                     selected. Until something is picked, audio passes
//                     through unchanged and NoSelectionView is shown.
//
//  Everything else — parameter bindings, prev/next nav, theme, level
//  controls — fans out from the viewModel through to CompactWorkspaceView,
//  which lives in the shared AirwindowsUI Swift package. (The original
//  full-size three-column layout was retired on 2026-09-30; the compact
//  layout is the only layout at every size.)
//

import SwiftUI
import AirwindowsUI
import os

/// Host view-size research: every container size the host hands us is logged
/// so the responsive-design work is grounded in real numbers. Filter
/// Console.app on this subsystem.
private let containerLog = Logger(
    subsystem: "com.terrordisco.airwindows.consolidated",
    category: "ContainerSize"
)

struct AirwindowsAUView: View {
    @Bindable var viewModel: AirwindowsAudioUnitViewModel

    /// App-only input-monitoring state + toggle. The standalone app passes
    /// these (its mic→effect→speaker passthrough); the AUv3 plugin omits them,
    /// so no monitoring chip shows in the host (the host owns routing).
    var isMonitoring: Bool = false
    var onToggleMonitoring: (() -> Void)?

    /// Shared favorites store (App Group backed). One instance per process,
    /// passed into both the browser and the detail view so the star and the
    /// pinned "Favorites" category stay in sync.
    @State private var favorites = FavoritesStore()

    /// Per-effect saved parameter snapshots (App Group backed, like favorites).
    /// Drives the Save/Recall settings chip in the workspace bottom bar.
    @State private var savedSettings = SavedSettingsStore()

    /// Per-effect parameter locks (App Group backed). Locked parameters keep
    /// their value through Randomize / Reset; toggled by long press when the
    /// "Long Press to Lock" setting is on.
    @State private var parameterLocks = ParameterLockStore()
    @AppStorage("airwindows.longPressLock", store: .airwindowsShared) private var longPressLock: Bool = false

    @State private var showBrowser: Bool = false
    /// True when the browser was force-opened at launch because nothing was
    /// selected yet. If a host then restores an effect late (Cubasis restores
    /// AFTER launch), we use this to dismiss the browser and land on the
    /// restored effect's page instead of leaving it covering the workspace.
    @State private var browserOpenedAtLaunch: Bool = false
    /// The user's place in the browser (category, filter, search, sort).
    /// Owned here — not by the browser drawer — so it survives the drawer
    /// being torn down: reopening the browser lands exactly where the user
    /// left off, instead of resetting to the active effect's category.
    @State private var browserContext = BrowserContext()

    /// The colour scheme the HOST is showing (AUM dark, GarageBand light…),
    /// read here — above the point where we override it for our own
    /// subtree — so the Auto appearance can follow it.
    @Environment(\.colorScheme) private var hostScheme
    /// The system's text size. Multiplies the UI scale (see
    /// `UIScaleConfig.effectiveScale`), so asking iOS for larger text makes
    /// the whole plugin larger.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private var effectiveUIScale: CGFloat {
        UIScaleConfig.effectiveScale(base: CGFloat(uiScale), textSize: dynamicTypeSize)
    }
    /// The system's Reduce Motion setting (Settings › Accessibility › Motion).
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Day / Night / Auto appearance, stored as `AirwindowsAppearance`'s raw
    /// value. Empty until `.task` runs `migratingLegacy()`, which maps the
    /// old `airwindows.darkMode` Bool (existing installs keep their look; a
    /// fresh install starts on Auto). See Appearance.swift.
    @AppStorage(AirwindowsAppearance.storageKey) private var appearanceRaw: String = ""
    private var appearance: AirwindowsAppearance {
        AirwindowsAppearance(rawValue: appearanceRaw) ?? .auto
    }
    /// The scheme we actually render with — the one every child sees.
    private var resolvedScheme: ColorScheme { appearance.resolvedScheme(host: hostScheme) }
    private var isDarkMode: Bool { resolvedScheme == .dark }

    /// Tri-state control-style preference, persisted globally:
    /// - `"auto"` (default): pots for effects with `autoPotsThreshold` or more
    ///   parameters, sliders otherwise. Sliders are the friendlier default for
    ///   typical 2–8 parameter effects, and pots pack better when there are
    ///   many parameters.
    /// - `"sliders"` / `"pots"`: explicit user choice that overrides the auto
    ///   rule for every effect until toggled again.
    /// The chip in the header strip flips this between explicit sliders/pots;
    /// "auto" only persists until the first toggle.
    @AppStorage("airwindows.controlStyle") private var controlStylePreference: String = "auto"

    /// Global UI scale, injected into the AirwindowsUI views as `\.uiScale`.
    /// 1.0 == reference (13") sizing. Owned here, edited via the menu drawer
    /// (which writes the same key), read by every sized view. Backed by the App
    /// Group store so the scale is shared across the app and all plugin
    /// instances; within one process instances update live.
    @AppStorage("airwindows.uiScale", store: UserDefaults.airwindowsShared) private var uiScale: Double = 1.0
    /// First-launch guard for the auto-match default — once we've sized the
    /// scale to the container, the stored (possibly user-adjusted) value wins.
    /// Shared too, so only the first instance anywhere auto-sets.
    @AppStorage("airwindows.uiScaleAutoSet", store: .airwindowsShared) private var uiScaleAutoSet: Bool = false

    /// The user's pinned default effect ("" = none). When set, a fresh launch
    /// loads this effect directly instead of opening the browser. Pinned via
    /// the pin button in the browser preview; cleared there or in Preferences.
    @AppStorage("airwindows.defaultEffect", store: .airwindowsShared) private var defaultEffectName: String = ""

    /// About sheet. In the full layout About lives in the browser sidebar;
    /// the compact menu drawer also reaches it from the workspace.
    @State private var showAbout: Bool = false

    /// Number of parameters at or above which "auto" mode renders pots
    /// instead of sliders. Effects this dense (e.g. ConsoleX, Recurve, EQ
    /// matrices) get hard to scan as a stack of sliders, but read fine as a
    /// grid of small pots.
    private let autoPotsThreshold = 24

    private var effectiveUseRotaryPots: Bool {
        switch controlStylePreference {
        case "pots": return true
        case "sliders": return false
        default:
            // iPhone defaults to pots: a phone-width single column of sliders
            // is long and thin, while pots tile the width. iPad keeps the
            // count rule until the user flips the switch.
            return Self.isPhone || viewModel.parameterCount >= autoPotsThreshold
        }
    }

    private static var isPhone: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    /// Wrapper-level safety limiter (brickwall at 0 dBFS after the effect),
    /// for the wild values Randomize can produce. OFF by default — nothing
    /// touches the sound unless asked. Per-process like the appearance.
    @AppStorage("airwindows.limiter") private var limiterEnabled: Bool = false

    /// "Sync Tempo to Host" for the SoftClock effects (see the view model).
    @AppStorage("airwindows.tempoSync") private var tempoSyncEnabled: Bool = false

    /// Scrollpad edge in the compact layout (left / right / off). App-Group
    /// shared like the other layout choices; cycled from the menu drawer.
    @AppStorage(ScrollpadPlacement.storageKey, store: .airwindowsShared)
    private var scrollpadRaw: String = ScrollpadPlacement.left.rawValue
    private var scrollpad: ScrollpadPlacement { ScrollpadPlacement(rawValue: scrollpadRaw) ?? .left }
    private func cycleScrollpad() { scrollpadRaw = scrollpad.next.rawValue }

    /// Keep the Random Effect button on screen (a fixed bar at the bottom
    /// left of the workspace) instead of at the end of the scrolling page.
    /// App-Group shared like the other layout choices. On by default
    /// (2026-11-16): the bar also carries the info button. An install that
    /// never touched the switch has nothing stored, so it follows the default.
    @AppStorage("airwindows.persistentRandomButton", store: .airwindowsShared)
    private var persistentRandomButton: Bool = true

    /// Whether the workspace shows the effect's text (tagline + long
    /// description). Flipped by the info button in the bottom bar or the menu
    /// drawer's "Show Effect Info" row; App-Group
    /// shared so the app and every plugin instance remember the choice.
    @AppStorage("airwindows.showDescription", store: .airwindowsShared)
    private var showDescription: Bool = true

    private func toggleControlStyle() {
        // Flip to the opposite of whatever's currently rendered. This works
        // whether the previous state was explicit or coming from the auto
        // rule — once the user touches the chip, "auto" is replaced by an
        // explicit choice.
        controlStylePreference = effectiveUseRotaryPots ? "sliders" : "pots"
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                detailContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityHidden(showBrowser)

                // The browser is a drawer from the LEFT over the dimmed
                // workspace (the menu drawer mirrors it from the right).
                // zIndex on both layers: a view leaving a ZStack otherwise
                // drops behind its siblings during its exit transition.
                if showBrowser {
                    Color.black.opacity(resolvedScheme == .dark ? 0.35 : 0.18)
                        .ignoresSafeArea()
                        .onTapGesture { closeBrowser() }
                        .transition(.opacity)
                        .zIndex(1)
                        .accessibilityLabel("Close browser")
                        .accessibilityAddTraits(.isButton)

                    compactBrowser
                        .compositingGroup()
                        .shadow(color: .black.opacity(0.18), radius: 16, x: 4)
                        .transition(.slide(from: .leading, reduceMotion: reduceMotion))
                        .zIndex(2)
                }
            }
                // Explicitly override colorScheme so the plugin's theme follows
                // the user's AppStorage preference, not the host's theme (AUM is
                // dark, GarageBand is light, etc.).
                .environment(\.colorScheme, resolvedScheme)
                // Global UI scale: every sized view in AirwindowsUI reads this.
                .environment(\.uiScale, effectiveUIScale)
                // Live container size — research instrument for the responsive
                // UI work (os_log below). See ContainerSize.swift.
                .environment(\.containerSize, geo.size)
                // First launch: size the scale to the container so a smaller
                // iPad starts at the same density a 13" shows at 100%. Runs on
                // size changes but no-ops after the one-time auto-set. Also
                // logs each size the host hands us (host view-size research).
                .task(id: geo.size) {
                    autoMatchScaleIfNeeded(geo.size)
                    logContainerSizeIfReal(geo.size)
                }
                .sheet(isPresented: $showAbout) {
                    AboutView(onClose: { showAbout = false })
                        .environment(\.colorScheme, resolvedScheme)
                        .environment(\.uiScale, effectiveUIScale)
                        }
            .task {
                // Map the legacy dark-mode Bool onto the Day/Night/Auto
                // setting (no-op once migrated).
                appearanceRaw = AirwindowsAppearance.migratingLegacy().rawValue
                // Launch priority, highest first:
                //   1. Host-restored session (AUM) — land on that effect.
                //   2. User's pinned default effect — load it directly.
                //   3. Nothing — open the browser so the user must pick
                //      something and sees the breadth of the plugin.
                // Some hosts (Cubasis) restore LATER, after this runs — the
                // onChange below dismisses an auto-opened browser, and a late
                // restore simply overrides a just-loaded default the same way
                // it overrides any user selection. Uses .task (not onAppear)
                // so the view is fully in the hierarchy before the
                // fullScreenCover transition fires.
                // Pick up snapshots saved by the other process (app ↔ plugin)
                // before the workspace renders its Save/Recall chip.
                savedSettings.refresh()
                if viewModel.hasSelection {
                    showBrowser = false
                } else if let pinned = pinnedDefaultEffect() {
                    viewModel.selectEffect(at: pinned.registryIndex)
                    showBrowser = false
                } else {
                    showBrowser = true
                    browserOpenedAtLaunch = true
                }
            }
            .onChange(of: limiterEnabled, initial: true) { _, on in
                viewModel.setLimiterEnabled(on)
            }
            .onChange(of: tempoSyncEnabled, initial: true) { _, on in
                viewModel.tempoSyncEnabled = on
            }
            .onChange(of: viewModel.effectIndex) { _, newIndex in
                // A late host restore (Cubasis) brought in an effect after we
                // auto-opened the browser at launch. Dismiss it so we land on
                // the restored effect's parameter page, "exactly as left".
                if browserOpenedAtLaunch, newIndex >= 0 {
                    browserOpenedAtLaunch = false
                    showBrowser = false
                }
            }
        }
    }

    /// The browser drawer, sharing browserContext with the workspace.
    /// It sizes its own width: one, two or three 300pt columns as the user
    /// drills in, within what the container can fit (see CompactBrowserView).
    private var compactBrowser: some View {
        CompactBrowserView(
            allEffects: viewModel.browsableModels,
            categories: viewModel.allCategories,
            countsByCategory: viewModel.countsByCategory,
            context: $browserContext,
            initialHighlight: viewModel.currentBrowseModel,
            descriptionProvider: { effect in viewModel.description(for: effect) },
            favorites: favorites,
            onSelect: { effect, pool in
                viewModel.setBrowsePool(pool)
                viewModel.selectEffect(at: effect.registryIndex)
            },
            onClose: { closeBrowser() }
        )
    }

    private static let drawerAnimation: Animation = .spring(duration: 0.32, bounce: 0)

    private func closeBrowser() {
        withAnimation(Self.drawerAnimation) { showBrowser = false }
    }

    /// Opens the browser. If the user has never browsed in this session but an
    /// effect is active (a host-restored session), seed the context with that
    /// effect's category so the browser opens "where you were". Once the user
    /// has picked any category themselves, their last context always wins —
    /// the active effect's category never overrides it.
    private func openBrowser() {
        if browserContext.selectedCategory == nil,
           let current = viewModel.currentBrowseModel {
            browserContext.selectedCategory = current.category
        }
        withAnimation(Self.drawerAnimation) { showBrowser = true }
    }

    /// Resolves the pinned default effect name to a browse model, or nil when
    /// no pin is set or the name no longer exists in the registry (an upstream
    /// rename/removal) — in which case launch falls back to the browser.
    private func pinnedDefaultEffect() -> EffectBrowseModel? {
        guard !defaultEffectName.isEmpty else { return nil }
        return viewModel.browseModels.first { $0.name == defaultEffectName }
    }

    /// Host view-size research: log every real container size the host hands
    /// us. Skips the zero/garbage sizes SwiftUI proposes before first layout.
    /// `.task(id: geo.size)` already de-duplicates — it only re-fires when the
    /// size actually changes.
    private func logContainerSizeIfReal(_ size: CGSize) {
        guard size.width > 1, size.height > 1 else { return }
        containerLog.log("container size: \(Int(size.width.rounded())) x \(Int(size.height.rounded())) pt")
    }

    /// How long faders and pots take to glide to new values.
    private static let controlGlide: Animation = .snappy(duration: 0.28)

    /// Runs a change that moves many controls at once (Random, Reset, Undo,
    /// Redo) so the faders and pots glide to their new values instead of
    /// jumping — the eye can follow what changed. One short animation per
    /// button press; nothing runs while the plugin is just sitting there.
    /// Skipped when the system's Reduce Motion is on, or when `skip` is true.
    private func glidingControls(unless skip: Bool = false, _ change: () -> Void) {
        if reduceMotion || skip {
            change()
        } else {
            withAnimation(Self.controlGlide, change)
        }
    }

    /// First-launch auto-match: derive the starting scale from the container's
    /// short side so a smaller iPad opens at the same density a 13" shows at
    /// 100%. One-shot — guarded by `uiScaleAutoSet` — and ignores the early
    /// zero/garbage sizes SwiftUI proposes before first real layout.
    private func autoMatchScaleIfNeeded(_ size: CGSize) {
        guard !uiScaleAutoSet else { return }
        let shortSide = min(size.width, size.height)
        guard shortSide > 100 else { return }
        // iPhone: a fixed 90% (the compact layout's design size) rather than
        // the container ratio, which would clamp to the 65% floor.
        uiScale = Self.isPhone
            ? Double(UIScaleConfig.phoneDefault)
            : Double(UIScaleConfig.autoScale(forShortSide: shortSide))
        uiScaleAutoSet = true
    }

    private var tempoSyncActive: Bool { tempoSyncEnabled && viewModel.supportsTempoSync }

    /// Random effect from everything browsable, for the workspace's footer
    /// button. Prev/next then walk the whole catalogue.
    private func pickRandomEffect() {
        guard let picked = viewModel.browsableModels.randomElement() else { return }
        viewModel.setBrowsePool(viewModel.browsableModels)
        viewModel.selectEffect(at: picked.registryIndex)
    }

    /// Auto → Night → Day → Auto, from the menu drawer's Night Mode row.
    private func cycleAppearance() {
        appearanceRaw = appearance.next.rawValue
    }

    @ViewBuilder
    private var detailContent: some View {
        if let effect = viewModel.currentBrowseModel {
            workspace(for: effect)
        } else {
            NoSelectionView(onBrowse: { openBrowser() })
                .environment(\.colorScheme, resolvedScheme)
        }
    }

    /// The workspace for the selected effect. Personalisation-gated
    /// affordances are passed as nil to hide them (CompactWorkspaceView and
    /// its menu drawer render each only when its closure is non-nil); auto
    /// pots-for-dense-effects still applies with the manual swap hidden.
    private func workspace(for effect: EffectBrowseModel) -> some View {
        CompactWorkspaceView(
            effect: effect,
            parameterCount: viewModel.parameterCount,
            parameterNames: viewModel.parameterNames,
            parameterDisplays: viewModel.parameterDisplays,
            parameterLabels: viewModel.parameterLabels,
            parameterStepCounts: viewModel.parameterStepCounts,
            parameterDefaults: viewModel.parameterDefaults,
            description: viewModel.effectDescription,
            previousName: viewModel.previousEffect?.name,
            nextName: viewModel.nextEffect?.name,
            inputDisplay: viewModel.inputLevelDisplay,
            outputDisplay: viewModel.outputLevelDisplay,
            parameterValues: Binding(
                get: { viewModel.parameterValues },
                set: { newValues in
                    for (i, v) in newValues.enumerated() where i < viewModel.parameterCount {
                        if v != viewModel.parameterValues[i] {
                            viewModel.setParameterValue(v, at: i)
                        }
                    }
                }
            ),
            inputLevel: Binding(
                get: { viewModel.inputLevel },
                set: { viewModel.setInputLevel($0) }
            ),
            outputLevel: Binding(
                get: { viewModel.outputLevel },
                set: { viewModel.setOutputLevel($0) }
            ),
            onPrevious: { viewModel.selectPreviousEffect() },
            onNext: { viewModel.selectNextEffect() },
            onOpenBrowser: { openBrowser() },
            onReset: { glidingControls { viewModel.resetParameters(excluding: parameterLocks.locked(for: effect.name)) } },
            onRandomize: { glidingControls { viewModel.randomizeParameters(excluding: parameterLocks.locked(for: effect.name)) } },
            isLimiterOn: limiterEnabled,
            onToggleLimiter: { limiterEnabled.toggle() },
            onUndo: { glidingControls(unless: viewModel.undoSwitchesEffect) { viewModel.undo() } },
            onRedo: { glidingControls(unless: viewModel.redoSwitchesEffect) { viewModel.redo() } },
            canUndo: viewModel.canUndo,
            canRedo: viewModel.canRedo,
            appearance: appearance,
            onCycleAppearance: { cycleAppearance() },
            useRotaryPots: effectiveUseRotaryPots,
            onToggleControlStyle: { toggleControlStyle() },
            // A synced Tempo (parameter 0 of the SoftClocks) shows and behaves
            // as locked; long-pressing it does nothing while synced.
            lockedParameters: tempoSyncActive
                ? parameterLocks.locked(for: effect.name).union([0])
                : parameterLocks.locked(for: effect.name),
            onToggleParameterLock: { index in
                if tempoSyncActive && index == 0 { return }
                parameterLocks.toggle(effect.name, index: index)
            },
            isLongPressLockOn: longPressLock,
            onToggleLongPressLock: { longPressLock.toggle() },
            hasSavedSettings: savedSettings.hasSaved(effect.name),
            onSaveSettings: {
                savedSettings.save(viewModel.currentParameterSnapshot, for: effect.name)
            },
            onRecallSettings: {
                if let values = savedSettings.savedValues(for: effect.name) {
                    glidingControls { viewModel.applySavedSettings(values) }
                }
            },
            onClearSavedSettings: { savedSettings.clear(effect.name) },
            favorites: favorites,
            isDefaultEffect: defaultEffectName == effect.name,
            onToggleDefaultEffect: {
                defaultEffectName = defaultEffectName == effect.name ? "" : effect.name
            },
            isTempoSyncOn: tempoSyncEnabled,
            onToggleTempoSync: viewModel.supportsTempoSync ? { tempoSyncEnabled.toggle() } : nil,
            onOpenAbout: { showAbout = true },
            onRandomEffect: { pickRandomEffect() },
            isRandomButtonPersistent: persistentRandomButton,
            onToggleRandomButtonPersistent: { persistentRandomButton.toggle() },
            isDescriptionVisible: showDescription,
            onToggleDescription: { showDescription.toggle() },
            isMonitoring: isMonitoring,
            onToggleMonitoring: onToggleMonitoring,
            scrollpad: scrollpad,
            onCycleScrollpad: { cycleScrollpad() },
            uiScaleBinding: $uiScale
        )
    }
}

/// Placeholder shown before the user picks an effect. Audio passes through
/// unchanged until a selection is made.
private struct NoSelectionView: View {
    let onBrowse: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 18) {
            Spacer()

            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 42, weight: .regular))
                .foregroundStyle(.secondary)

            Text("Pick an effect to begin")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.primary)

            Text("Audio is passing through unchanged.")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)

            Button(action: onBrowse) {
                Text("Browse effects")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .background(
                        Capsule().fill(AirwindowsPalette.actionButton)
                    )
            }
            .buttonStyle(.plain)
            .padding(.top, 8)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AirwindowsPalette.surface(scheme))
    }
}
