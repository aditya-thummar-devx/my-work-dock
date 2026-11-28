import SwiftUI
import ServiceManagement

extension EnvironmentValues {
    /// False in snapshots: content appears fully faded in (ImageRenderer never runs `.onAppear` animations).
    @Entry var entrance = true
    /// True in snapshots: AppKit-backed controls (TextField) can't be drawn by ImageRenderer, so draw static text.
    @Entry var staticRender = false
    /// Snapshots pin the live-activity bar at a fixed fill.
    @Entry var liveProgress: Double?
}

/// One display's shell: which display it sits on and that display's hardware notch (nil: none).
@MainActor @Observable
final class ShellScreen {
    var id: DisplayID?
    var notch: CGSize?
    /// Another display's notch size, drawn at idle on a display with none so every display's idle shell looks alike.
    var borrowedNotch: CGSize?
    var idleNotch: CGSize? { notch ?? borrowedNotch }
    /// The display's size in points; nil in snapshots.
    var size: CGSize?
}

/// Draws the shell for the current mode: silhouette + shadow, mode content clipped to the body.
/// Fills its parent and pins the shell to the top centre (top mode) or a bottom corner (corner modes).
struct NotchContainer: View {
    var model: NotchModel
    var screen = ShellScreen()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let shellCurve = Animation.timingCurve(
        Geo.shellCurve.x1, Geo.shellCurve.y1, Geo.shellCurve.x2, Geo.shellCurve.y2, duration: Geo.shellDuration)
    private static let shellCloseCurve = Animation.timingCurve(
        Geo.shellCloseCurve.x1, Geo.shellCloseCurve.y1, Geo.shellCloseCurve.x2, Geo.shellCloseCurve.y2, duration: Geo.shellCloseDuration)

    var body: some View {
        let mode = model.mode(on: screen.id)
        let g = model.geometry(notch: screen.idleNotch, on: screen.id, screen: screen.size)
        let t = model.tokens

        Group {
            if let anchor = g.cornerAnchor {
                cornerShell(mode: mode, g: g, anchor: anchor, t: t)
            } else {
                topShell(mode: mode, g: g, t: t)
            }
        }
        .environment(\.tokens, t)
    }

    // MARK: — Top (notch) shell

    @ViewBuilder private func topShell(mode: NotchMode, g: ShellGeometry, t: Tokens) -> some View {
        let shadowOpacity = mode == .idle ? 0 : (model.isLight ? Geo.shadow.lightOpenOpacity : Geo.shadow.opacity)

        ZStack(alignment: .top) {
            NotchShape(bottomRadius: g.radius, shoulder: g.shoulder)
                .fill(t.panel)
                .shadow(color: .black.opacity(shadowOpacity), radius: Geo.shadow.blur / 2, x: 0, y: Geo.shadow.y)
                .overlay { calibrationOutline(g, mode) }
                .frame(width: g.width, height: g.height)
                .overlay(alignment: .topLeading) { buddy(g) }
                .overlay(alignment: .topLeading) { buddyHint(g) }

            topContent(mode, g)
                .animation(reduceMotion || model.shrinking ? nil : .easeOut(duration: Geo.fadeOut), value: mode)
                .frame(width: g.width, height: g.height, alignment: .top)
                .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: g.radius, bottomTrailingRadius: g.radius))
        }
        .contentShape(Rectangle())
        .contextMenu { shellContextMenu() }
        .offset(x: g.centerOffset, y: model.missionControlActive ? -(g.height + 18) : 0)
        .opacity(model.missionControlActive ? 0 : 1)
        .animation(
            reduceMotion ? .easeInOut(duration: 0.15) :
                model.missionControlActive ? .easeIn(duration: 0.22) : .easeOut(duration: 0.25),
            value: model.missionControlActive
        )
        .animation(reduceMotion ? .easeInOut(duration: 0.12) : model.shrinking ? Self.shellCloseCurve : Self.shellCurve, value: g)
        .animation(.easeOut(duration: 0.4), value: shadowOpacity)
        .animation(.easeInOut(duration: 0.3), value: model.isLight)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: — Corner shell

    @ViewBuilder private func cornerShell(mode: NotchMode, g: ShellGeometry, anchor: CornerAnchor, t: Tokens) -> some View {
        let shadowOpacity = mode == .idle ? 0 : (model.isLight ? Geo.shadow.lightOpenOpacity : Geo.shadow.opacity)
        let frameAlignment: Alignment = anchor == .bottomLeft ? .bottomLeading : .bottomTrailing

        ZStack(alignment: frameAlignment) {
            RoundedRectangle(cornerRadius: g.radius)
                .fill(t.panel)
                .shadow(color: .black.opacity(shadowOpacity), radius: Geo.shadow.blur / 2, x: 0, y: 0)
                .frame(width: g.width, height: g.height)
                .overlay { buddy(g) }

            topContent(mode, g)
                .animation(reduceMotion || model.shrinking ? nil : .easeOut(duration: Geo.fadeOut), value: mode)
                .frame(width: g.width, height: g.height, alignment: frameAlignment)
                .clipShape(RoundedRectangle(cornerRadius: g.radius))
        }
        .contentShape(RoundedRectangle(cornerRadius: g.radius))
        .contextMenu { shellContextMenu() }
        .offset(y: model.missionControlActive ? (g.height + 18) : 0)
        .opacity(model.missionControlActive ? 0 : 1)
        .animation(
            reduceMotion ? .easeInOut(duration: 0.15) :
                model.missionControlActive ? .easeIn(duration: 0.22) : .easeOut(duration: 0.25),
            value: model.missionControlActive
        )
        .animation(reduceMotion ? .easeInOut(duration: 0.12) : model.shrinking ? Self.shellCloseCurve : Self.shellCurve, value: g)
        .animation(.easeOut(duration: 0.4), value: shadowOpacity)
        .animation(.easeInOut(duration: 0.3), value: model.isLight)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: frameAlignment)
    }

    // MARK: — Shared helpers

    /// DEBUG calibration aid: `defaults write <bundle id> notchCalibrate -bool YES` strokes the idle silhouette in red so it can be
    /// compared with the real cutout. Empty in release builds.
    @ViewBuilder private func calibrationOutline(_ g: ShellGeometry, _ mode: NotchMode) -> some View {
        #if DEBUG
        if mode == .idle, UserDefaults.standard.bool(forKey: "notchCalibrate") {
            NotchShape(bottomRadius: g.radius, shoulder: g.shoulder).stroke(.red, lineWidth: 0.5)
        }
        #endif
    }

    /// The buddy, centred in the ear (top notch) or inside the corner element (corner mode). Outside the shell's clip,
    /// so a custom buddy can hang out of the notch; below the shell clicks fall through to what is under it.
    @ViewBuilder private func buddy(_ g: ShellGeometry) -> some View {
        if model.buddyShown(on: screen.id) {
            Group {
                if model.usageRingsShown {
                    UsageRings(data: model.peek, scale: g.cornerAnchor != nil ? Geo.Buddy.Rings.cornerScale : 1)
                } else {
                    BuddyView(prefs: model.buddy, set: model.buddySet, bobbing: model.hintShown(on: screen.id), paused: !model.screenAwake,
                              lastActive: model.lastActive)
                }
            }
                .position(x: g.cornerAnchor != nil ? g.width / 2 : g.width - Geo.Buddy.ear / 2,
                          y: g.height / 2)
                .transition(.identity)
        }
    }

    /// First launch: "I live in your notch. Hover me." under the buddy, outside the shell's clip (the panel window is much bigger
    /// than the shell, and clicks outside the shell fall through it). Its arrow points at the buddy, centred in the ear.
    @ViewBuilder private func buddyHint(_ g: ShellGeometry) -> some View {
        if model.hintShown(on: screen.id) {
            BuddyHint()
                .offset(x: g.width - Geo.Buddy.ear / 2 - Geo.Buddy.Hint.arrowCentre, y: g.height + Geo.Buddy.Hint.gap)
                .transition(Self.contentSwap)
        }
    }

    @ViewBuilder private func shellContextMenu() -> some View {
        Button(SMAppService.mainApp.status == .enabled ? "✓ Open at login" : "Open at login") {
            if SMAppService.mainApp.status == .enabled { try? SMAppService.mainApp.unregister() } else { try? SMAppService.mainApp.register() }
        }
        if let check = model.checkForUpdates { Button("Check for Updates…", action: check) }
        Button("Quit MyWorkDock") { NSApp.terminate(nil) }
        #if DEBUG
        Button("Debug: show buddy hint again", action: model.resetBuddyHint)
        Button(model.bootingOverride == nil ? "Debug: simulate boot" : "Debug: stop boot") {
            model.bootingOverride = model.bootingOverride == nil ? SampleData.bootingSim : nil
        }
        #endif
    }

    /// Incoming content brings its own delayed fade (`Entrance`); outgoing content fades out while the shell moves.
    private static let contentSwap = AnyTransition.asymmetric(insertion: .identity, removal: .opacity)

    @ViewBuilder private func topContent(_ mode: NotchMode, _ g: ShellGeometry) -> some View {
        switch mode {
        case .idle:
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { model.openPanel() }
                .accessibilityElement()
                .accessibilityLabel("Open MyWorkDock")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { model.openPanel() }
                .transition(.identity)
        case .peek:
            if let calState = model.calendarPeekState {
                CalendarPeekView(state: calState,
                                 onJoin: model.joinMeeting,
                                 onDismiss: model.dismissCalendarPeek,
                                 onExpand: model.expandCalendarPeek)
                    .modifier(Entrance(timing: Geo.fadePeekLive))
                    .transition(Self.contentSwap)
            } else {
                VStack(spacing: 0) {
                    Group {
                        switch model.peekContent {
                        case .claudex:
                            PeekView(data: model.peek, extents: model.peekExtents)
                                .accessibilityElement()
                                .accessibilityLabel("\(model.peek.name), \(model.peek.isPool ? "pool" : "single sign-on"). " + model.peek.bars.map { "\($0.label) \($0.percent.map { "\($0) percent" } ?? "no reading")" }.joined(separator: ", "))
                        case .info(let info):
                            PeekInfoView(info: info)
                                .accessibilityElement()
                                .accessibilityLabel(info.spoken)
                        case .hint:
                            PeekHintView()
                                .accessibilityElement()
                                .accessibilityLabel("Tap to see magic")
                        }
                    }
                    .onTapGesture { model.openPanel() }
                    .accessibilityHint("Opens MyWorkDock")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { model.openPanel() }
                    // Under the ears, whatever they show: today's events. A click on an event opens it in My Calendar (scrolled to
                    // it, sheet open); a click anywhere else on the row opens My Calendar on today.
                    if let events = model.peekEvents {
                        PeekEventsView(events: events, onEvent: model.showEvent)
                            .onTapGesture { model.showToday() }
                            .accessibilityElement(children: .contain)
                            .accessibilityLabel("Today's events")
                            .accessibilityAction(named: "Open My Calendar on today") { model.showToday() }
                    }
                }
                .modifier(Entrance(timing: Geo.fadePeekLive))
                .transition(Self.contentSwap)
            }
        case .live:
            LiveActivityView(name: model.bootingName ?? "")
                .accessibilityElement()
                .accessibilityLabel("Booting \(model.bootingName ?? "simulator")")
                .modifier(Entrance(timing: Geo.fadePeekLive))
                .transition(Self.contentSwap)
        case .open:
            OpenPanelView(model: model, size: model.panelSize.size(on: screen.size))
                .accessibilityElement(children: .contain)
                .accessibilityLabel("MyWorkDock panel")
                .opacity(model.open ? 1 : 0)
                .animation(nil, value: model.open)
                .modifier(Entrance(timing: Geo.fadeOpen))
                .id(model.open)
                .transition(.identity)
        }
    }
}

/// Content fades in after the shell moves: opacity 0→1, y −6→0, scale .985→1 (CSS `ease`).
private struct Entrance: ViewModifier {
    var timing: (duration: Double, delay: Double)
    @Environment(\.entrance) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        let on = shown || !enabled
        let delay = reduceMotion ? 0 : timing.delay
        let duration = reduceMotion ? 0.12 : timing.duration
        content
            .opacity(on ? 1 : 0)
            .offset(y: on || reduceMotion ? 0 : Geo.fadeOffsetY)
            .scaleEffect(on || reduceMotion ? 1 : Geo.fadeScale)
            .animation(
                enabled ? .timingCurve(0.25, 0.1, 0.25, 1, duration: duration).delay(delay) : nil,
                value: on
            )
            .onAppear { shown = true }
            .onDisappear { shown = false }
    }
}
