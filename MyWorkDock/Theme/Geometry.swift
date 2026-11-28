import SwiftUI

// Sizes and timings from DESIGN_SPEC §1/§3/§4, cross-checked against Prototype.dc.html inline styles.
// px in the designs = points here. Shoulders are drawn OUTSIDE the stated widths.

enum NotchMode: Equatable {
    case idle, peek, live, open

    /// Size order for picking the shell curve; live shares idle's rank because booting only ever toggles between them.
    var rank: Int {
        switch self {
        case .idle, .live: 0
        case .peek: 1
        case .open: 2
        }
    }
}

/// Settings › Appearance › Panel size: how big the open panel is. The raw values are stored in UserDefaults.
enum PanelSize: String, CaseIterable, Identifiable {
    case medium, large

    var id: String { rawValue }
    var label: String { rawValue.capitalized }

    /// Medium is the designed `Geo.open`; large is 75 % of the display (never smaller than medium, and medium when the display is unknown).
    func size(on display: CGSize?) -> CGSize {
        let medium = CGSize(width: Geo.open.width, height: Geo.open.height)
        guard self == .large, let display else { return medium }
        return CGSize(width: max(medium.width, (display.width * 0.75).rounded()), height: max(medium.height, (display.height * 0.75).rounded()))
    }
}

enum Geo {
    // MARK: Shell silhouettes (width, height, bottom radius)

    static let shoulder: CGFloat = 16
    /// Hardware-notch keep-out: centred, nothing interactive inside.
    static let keepOutWidth: CGFloat = 200
    static let keepOutHeight: CGFloat = 32

    /// Idle size when no connected screen has a hardware notch; otherwise idle is a notch's own size (`ShellScreen.idleNotch`).
    static let idle = (width: CGFloat(190), height: CGFloat(32), radius: CGFloat(14))
    /// The physical notch in panel pixels, whatever the scaled display mode. Measured from a macro photo of a 14" M4 with a light
    /// shell over a dark menu bar (the shell's overhang shows as a light rim around the black cutout):
    /// - `reportedWidth`: what `auxiliaryTop*Area` reports at the default mode (185 pt at 2 px/pt). The API pads the cutout by ~3 px
    ///   a side, so it is only used for pt per px (`notch.width / reportedWidth`), never as the drawn width.
    /// - `width`: the real cutout, ~363 px.
    /// - `shoulder`: the cutout's top flare, ~6.5 px. `radius`: its bottom corners, ~23 px (range 21-26, not a perfect circle).
    /// Height needs no correction: the shell's `safeAreaInsets.top` matched the cutout bottom within ~1 px.
    static let hardwareNotchPx = (reportedWidth: CGFloat(370), width: CGFloat(363), shoulder: CGFloat(6.5), radius: CGFloat(23))

    /// Idle shell drawn exactly over a hardware notch whose API size is `notch` points: points per panel pixel is
    /// `notch.width / reportedWidth`, so width and corners keep the same physical size in every display mode.
    /// DEBUG: `defaults write <bundle id> notchWidthPx|notchShoulderPx|notchRadiusPx <px>` overrides the pixel values while calibrating.
    static func hardwareNotchShell(_ notch: CGSize) -> ShellGeometry {
        var px = (width: hardwareNotchPx.width, shoulder: hardwareNotchPx.shoulder, radius: hardwareNotchPx.radius)
        #if DEBUG
        let d = UserDefaults.standard
        if d.object(forKey: "notchWidthPx") != nil { px.width = d.double(forKey: "notchWidthPx") }
        if d.object(forKey: "notchShoulderPx") != nil { px.shoulder = d.double(forKey: "notchShoulderPx") }
        if d.object(forKey: "notchRadiusPx") != nil { px.radius = d.double(forKey: "notchRadiusPx") }
        #endif
        let k = notch.width / hardwareNotchPx.reportedWidth
        return ShellGeometry(width: px.width * k, height: notch.height, radius: px.radius * k, shoulder: px.shoulder * k)
    }
    /// Peek width is not fixed: `keepOutWidth + leftEar + rightEar`, ears hug their content.
    static let peek = (height: CGFloat(48), radius: CGFloat(22))
    static let calendarPeek = (width: CGFloat(610), height: CGFloat(48), radius: CGFloat(22))
    static let calendarPeekShrunk = (width: CGFloat(300), height: CGFloat(32), radius: CGFloat(14))
    static let live = (width: CGFloat(520), height: CGFloat(70), radius: CGFloat(26))
    static let open = (width: CGFloat(760), height: CGFloat(480), radius: CGFloat(36))

    // MARK: Motion

    /// Shell size / radius / offset: cubic-bezier(0.32, 0.72, 0, 1) over 0.5 s.
    static let shellDuration = 0.5
    static let shellCurve = (x1: 0.32, y1: 0.72, x2: 0.0, y2: 1.0)
    /// Shrinking (open → peek → idle) is quicker and eases in, so the panel doesn't linger: cubic-bezier(0.45, 0, 0.2, 1) over 0.34 s.
    static let shellCloseDuration = 0.34
    static let shellCloseCurve = (x1: 0.45, y1: 0.0, x2: 0.2, y2: 1.0)
    /// Outgoing content fades out over this long while the shell shrinks.
    static let fadeOut = 0.15
    /// Leave timer: re-entering cancels it; pinned panels never auto-close.
    static let leaveDelay = 0.35
    /// Content fade-in after the shell moves: opacity 0→1, y -6→0, scale .985→1.
    static let fadeOpen = (duration: 0.2, delay: shellDuration)
    static let fadePeekLive = (duration: 0.3, delay: 0.08)
    static let fadeOffsetY: CGFloat = -6
    static let fadeScale: CGFloat = 0.985
    static let popoverFade = 0.22
    /// Main-tab switch: the active pill slides and its label expands over `tabSwitch` (shell curve), screens crossfade over `tabContentFade`.
    static let tabSwitch = 0.3
    static let tabContentFade = 0.18
    /// Live-activity fill: eases toward full over a typical simulator boot (the prototype fakes a 2.4 s one).
    static let liveFillDuration = 25.0

    // MARK: Shell shadow (CSS `0 24px 70px`); `blur` is the CSS blur radius, verify the SwiftUI mapping in the snapshot diff

    static let shadow = (blur: CGFloat(70), y: CGFloat(24), opacity: 0.55, lightOpenOpacity: 0.35)

    // MARK: Open panel chrome

    enum Chrome {
        static let insetX: CGFloat = 20
        static let insetBottom: CGFloat = 16
        static let topRowHeight: CGFloat = 40

        // Main tabs capsule
        static let tabsPadding: CGFloat = 3
        static let tabsGap: CGFloat = 2
        static let tabHeight: CGFloat = 28
        static let tabInactiveMinWidth: CGFloat = 34
        static let tabActivePadding = (leading: CGFloat(10), trailing: CGFloat(12))
        static let tabContentGap: CGFloat = 6
        static let tabIcon: CGFloat = 14

        // Local IP chip + pin / settings buttons
        static let rightClusterGap: CGFloat = 6
        static let iconButton: CGFloat = 30
        static let iconButtonIcon: CGFloat = 14

        // Sub-nav / content / footer vertical rhythm
        static let subNavTop: CGFloat = 14
        static let contentTop: CGFloat = 14
        static let contentTopClaudex: CGFloat = 10
        static let footerTop: CGFloat = 14
        static let footerPaddingTop: CGFloat = 12
        static let footerButtonHeight: CGFloat = 26
        static let footerButtonPaddingX: CGFloat = 10
        static let footerButtonRadius: CGFloat = 8
        static let footerGap: CGFloat = 12

        // Settings sections and popover sheets
        static let popoverGap: CGFloat = 12
        static let popoverShadow = (blur: CGFloat(60), y: CGFloat(24))
    }

    // MARK: Peek ears

    enum Peek {
        static let leftPadding = (leading: CGFloat(16), trailing: CGFloat(12))
        static let leftGap: CGFloat = 8
        static let avatar: CGFloat = 26
        static let nameSize: CGFloat = 13
        static let modeSize: CGFloat = 9.5
        static let modeTracking: CGFloat = 1
        static let modeDot: CGFloat = 5
        static let modeDotGap: CGFloat = 4
        static let textGap: CGFloat = 1

        static let rightPadding = (leading: CGFloat(12), trailing: CGFloat(16))
        static let unitGap: CGFloat = 14
        static let ringToTextGap: CGFloat = 7
        static let ring: CGFloat = 30
        /// Ring drawn in a 36 viewBox: r 15, stroke 4. Scale = ring / 36.
        static let ringViewBox: CGFloat = 36
        static let ringRadius: CGFloat = 15
        static let ringStroke: CGFloat = 4
        static let percentSize: CGFloat = 9
        static let percentTracking: CGFloat = -0.3
        static let labelSize: CGFloat = 9.5
        static let resetSize: CGFloat = 11.5
        /// SF Symbol stand-in for the ↻ glyph; sized to match the reference's small fallback-font glyph.
        static let resetIcon: CGFloat = 10
        /// Glyph before a count (TODO, clips, pinned).
        static let countIcon: CGFloat = 12
        static let countSize: CGFloat = 13
        static let countGap: CGFloat = 4
        static let countPairGap: CGFloat = 9
    }

    // MARK: Live activity

    enum Live {
        static let paddingX: CGFloat = 18
        static let paddingBottom: CGFloat = 12
        static let topRowHeight: CGFloat = 34
        static let iconGap: CGFloat = 7
        static let icon: CGFloat = 14
        static let textSize: CGFloat = 12.5
        static let barHeight: CGFloat = 6
    }

    // MARK: Notch buddy (v3 change 8: design/Buddy-States.dc.html, px = pt)

    enum Buddy {
        /// Idle shell grows by this on the right of the notch; the buddy is centred in it. The left edge stays on the hardware's.
        static let ear: CGFloat = 36
        /// The Lottie compositions are this tall (scripts/bake-buddies.py: COMP); the shell centres them.
        static let height: CGFloat = 28
        static let eyeRadius: CGFloat = 2
        /// CSS `margin-top: -1px` on a flex-centred item raises it by half that.
        static let eyeRaise: CGFloat = 0.5
        static let dot: CGFloat = 8
        static let emoji: CGFloat = 15
        /// The first-launch bob: up this far and back every `bobPeriod` seconds.
        static let bob: CGFloat = 1
        static let bobPeriod = 3.0
        /// Back from a hover or the open panel, the buddy waits until the shell has shrunk back to idle, then fades in gently.
        static let fadeIn = (duration: 0.5, delay: Geo.shellCloseDuration)
        /// The hint stays until the first hover, however long: its bob runs this many seconds (three bobs), then rests, and its wave
        /// waves `Hint.waveLoops` times (7.2 s).
        static let bobFor = 9.0

        /// First-launch hint under the buddy: bubble `8 12`, radius 12, arrow 14 × 7 whose centre is 115 pt from the bubble's left edge.
        enum Hint {
            static let gap: CGFloat = 10
            static let padX: CGFloat = 12
            static let padY: CGFloat = 8
            static let radius: CGFloat = 12
            static let font: CGFloat = 12.5
            static let contentGap: CGFloat = 8
            static let arrow = CGSize(width: 14, height: 7)
            static let arrowCentre: CGFloat = 115
            static let enter = (duration: 0.5, curve: (x1: 0.2, y1: 0.9, x2: 0.3, y2: 1.3))
            static let waveLoops: Float = 3
            /// Points around the 👋 in its Lottie file (scripts/bake-buddies.py: HELLO_MARGIN).
            static let waveMargin: CGFloat = 3
            static let text = "I live in your notch. Hover me."
        }

        /// A custom buddy's three states (BuddyState): when they come, how they swap, and where they may sit.
        enum States {
            /// Seconds between glances, picked at random each time; Calm doubles it.
            static let glanceEvery: ClosedRange<Double> = 40...50
            /// The buddy naps after this long without a hover or an open panel.
            static let napAfter = 600.0
            /// One state fades out while the next fades in.
            static let fade = 0.4
            /// A custom file draws at its own size, 1 unit = 1 pt, scaled down to fit this.
            static let maxSize = CGSize(width: 120, height: 120)
            /// Settings › a custom buddy's state row: file line over offset line.
            static let rowGap: CGFloat = 8
            /// Settings › the offset preview: a strip of screen under a hardware-sized notch (a 14" MacBook's), drawn 1:1.
            static let previewNotch = CGSize(width: 156, height: 28)
            static let previewHeight: CGFloat = 100
            static let previewRadius: CGFloat = 9
        }

        // Settings › Appearance › Notch buddy
        static let styleCardPad = (top: CGFloat(6), side: CGFloat(6), bottom: CGFloat(8))
        static let styleCardRadius: CGFloat = 13
        static let stylePreviewHeight: CGFloat = 40
        static let stylePreviewRadius: CGFloat = 8
        static let styleFace: CGFloat = 16
        static let emojiTile: CGFloat = 36
        static let emojiTileRadius: CGFloat = 10
        static let emojiTileFont: CGFloat = 17
        static let dimmed = 0.4

        /// The Usage style: two rings round the account's initial, in the 36 pt ear. Outer = 5 hours, inner = week.
        enum Rings {
            static let outer: CGFloat = 28
            static let inner: CGFloat = 19
            static let stroke: CGFloat = 3
            static let initialSize: CGFloat = 9
            /// In a bottom corner the idle element is 28 pt square: the whole drawing shrinks to leave 2 pt round it.
            static let cornerScale = (Geo.Corner.idle.size - 4) / outer
        }
    }

    // MARK: Corner mode (bottom-left or bottom-right anchor)

    enum Corner {
        /// Margin from the screen edges (matches the macOS Dock margin).
        static let margin: CGFloat = 10
        /// Idle: a small rounded square.
        static let idle = (size: CGFloat(28), radius: CGFloat(10))
        /// Hover: a quarter-circle arc fan expanding from the corner.
        /// `hoverArcRadius` is the inner (hollow) radius; the filled band is `hoverThickness` deep.
        static let hoverArcRadius: CGFloat = 62
        static let hoverThickness: CGFloat = 56
        /// The minimum inner radius when morphing from idle (idle size → hoverArcRadius).
        static let idleInnerRadius: CGFloat = 0
        /// Open: corners use the same panel radius as the top mode.
        static let openRadius: CGFloat = 36
    }
}
