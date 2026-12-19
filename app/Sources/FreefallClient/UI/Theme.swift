import AppKit
import SwiftUI

/// Glide design tokens. Every colour, font,
/// radius, spring and timing used by the overlay and the app comes from here.
public enum Theme {
    /// Light/dark colour from two hex values (alpha optional).
    static func dynamic(_ light: UInt32, _ dark: UInt32, la: CGFloat = 1, da: CGFloat = 1) -> Color {
        Color(nsColor: NSColor(name: nil) { app in
            let isDark = app.bestMatch(from: [.darkAqua, .vibrantDark, .accessibilityHighContrastDarkAqua]) != nil
            return isDark ? NSColor(hex: dark, alpha: da) : NSColor(hex: light, alpha: la)
        })
    }

    /// Every colour as a light/dark hex pair: the one source for the app, the
    /// buddy, setup and the contrast tests. Palette: Dusk (violet to pink).
    public enum Hex {
        public struct Pair: Equatable, Sendable {
            public let light: UInt32, dark: UInt32
            public init(_ light: UInt32, _ dark: UInt32) { self.light = light; self.dark = dark }
        }
        // Accent: Dusk violet, and its pink partner for gradients.
        public static let accent = Pair(0x6A45EE, 0x9C86FF)
        public static let accentHi = Pair(0x8E6BFF, 0xB4A2FF)
        public static let accentDeep = Pair(0x5531D6, 0x7C5CF5)
        public static let glow = Pair(0xE2589F, 0xF07DB8)
        /// Filled buttons: white text passes WCAG AA on it in both modes.
        public static let action = Pair(0x6A45EE, 0x6A45EE)
        public static let onAction = Pair(0xFFFFFF, 0xFFFFFF)
        /// Accent as text (links, "Selected").
        public static let accentText = Pair(0x5A35E0, 0xB9A8FF)
        // Status: the same in every palette, so each colour keeps one meaning.
        public static let waiting = Pair(0xF2A600, 0xFFBB2E)
        public static let waitingDeep = Pair(0xD48A00, 0xE8A010)
        public static let danger = Pair(0xE5484D, 0xFF6369)
        public static let success = Pair(0x30A46C, 0x3DD68C)
        /// "Granted" text: AA on surfaces.
        public static let successText = Pair(0x137A50, 0x4FD39A)
        // Text, lines and surfaces (a faint violet cast ties them to the accent).
        public static let text = Pair(0x16151C, 0xF4F3F8)
        public static let text2 = Pair(0x57556A, 0xB6B3C6)
        public static let text3 = Pair(0x8B889B, 0x726F84)
        public static let line = Pair(0xD6D4E0, 0x3B3948)
        public static let surface = Pair(0xFFFFFF, 0x1C1B24)
        public static let surfaceSunken = Pair(0xF3F2F7, 0x15141B)
        public static let card = Pair(0xF6F5FA, 0x24222E)
        public static let cardSelected = Pair(0xF1EDFF, 0x2C2545)
        public static let heroText = Pair(0x16151C, 0xFFFFFF)
        /// Setup's sky band: dawn in light mode, dusk in dark mode.
        public static let skyLight: [UInt32] = [0xC9BDF8, 0xE3DAF7, 0xF8D6E6, 0xF4B9D3]
        public static let skyDark: [UInt32] = [0x16122E, 0x221A45, 0x3A2150, 0x55264D]
        public static let night: UInt32 = 0x120E22
    }

    static func dynamic(_ p: Hex.Pair, la: CGFloat = 1, da: CGFloat = 1) -> Color { dynamic(p.light, p.dark, la: la, da: da) }

    public enum Palette {
        public static let accent = dynamic(Hex.accent)
        public static let accentHi = dynamic(Hex.accentHi)
        public static let accentDeep = dynamic(Hex.accentDeep)
        public static let accentSoft = dynamic(Hex.accent, la: 0.12, da: 0.18)
        public static let glow = dynamic(Hex.glow)
        public static let waiting = dynamic(Hex.waiting)
        public static let waitingDeep = dynamic(Hex.waitingDeep)
        public static let danger = dynamic(Hex.danger)
        public static let success = dynamic(Hex.success)
        public static let text = dynamic(Hex.text)
        public static let text2 = dynamic(Hex.text2)
        public static let text3 = dynamic(Hex.text3)
        public static let line = dynamic(0x16151C, 0xFFFFFF, la: 0.10, da: 0.09)
        public static let lineStrong = dynamic(0x16151C, 0xFFFFFF, la: 0.16, da: 0.16)
        public static let surface = dynamic(Hex.surface)
        public static let surfaceSunken = dynamic(Hex.surfaceSunken)
        public static let materialTint = dynamic(0xFFFFFF, 0x1E1C28, la: 0.72, da: 0.78)
        public static let night = Color(nsColor: NSColor(hex: Hex.night))
    }

    public enum Gradient {
        public static func colors(for s: BuddyState) -> [Color] {
            switch s {
            case .waiting, .paused: return [Palette.waiting.opacity(0.85), Palette.waiting, Palette.waitingDeep]
            case .error: return [Palette.danger.opacity(0.85), Palette.danger, Palette.danger]
            default: return [Palette.accentHi, Palette.accent, Palette.accentDeep]
            }
        }
        public static func body(for s: BuddyState) -> LinearGradient {
            LinearGradient(colors: colors(for: s), startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        /// The brand gradient: Dusk violet to pink (icon, hero art).
        public static let brand = LinearGradient(colors: [Palette.accentHi, Palette.glow], startPoint: .topLeading, endPoint: .bottomTrailing)
        /// Dawn sky for onboarding art.
        public static let altitude = LinearGradient(
            colors: Hex.skyLight.map { Color(nsColor: NSColor(hex: $0)) },
            startPoint: .top, endPoint: .bottom)
    }

    public enum Typography {
        public static let display = Font.system(size: 26, weight: .semibold)
        public static let title = Font.system(size: 15, weight: .semibold)
        public static let headline = Font.system(size: 13, weight: .semibold)
        public static let body = Font.system(size: 13)
        public static let bubble = Font.system(size: 13.5, weight: .medium)
        public static let label = Font.system(size: 12, weight: .semibold)
        public static let callout = Font.system(size: 12)
        public static let caption = Font.system(size: 11, weight: .medium)
        public static let mono = Font.system(size: 11, design: .monospaced)
        public static let monoStrong = Font.system(size: 11, weight: .semibold, design: .monospaced)
    }

    public enum Radius {
        public static let bubble: CGFloat = 14, popover: CGFloat = 14, window: CGFloat = 12, card: CGFloat = 10
        public static let field: CGFloat = 8, button: CGFloat = 7, segment: CGFloat = 7, keycap: CGFloat = 8
    }

    public enum Space {
        public static let s4: CGFloat = 4, s6: CGFloat = 6, s8: CGFloat = 8, s12: CGFloat = 12
        public static let s16: CGFloat = 16, s20: CGFloat = 20, s24: CGFloat = 24, s32: CGFloat = 32
        public static let popoverPadding: CGFloat = 14
    }

    public enum Motion {
        public static var reduce: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
        static func spring(_ r: Double, _ d: Double) -> Animation {
            reduce ? .easeOut(duration: 0.2) : .spring(response: r, dampingFraction: d)
        }
        public static var snappy: Animation { spring(0.28, 0.82) }
        public static var buddy: Animation { spring(0.42, 0.72) }
        public static var soft: Animation { spring(0.55, 0.90) }
        public static var pop: Animation { spring(0.32, 0.60) }
    }

    public enum Duration {
        public static let micro = 0.12, fast = 0.18, base = 0.24, slow = 0.40
    }

    public enum Buddy {
        /// The box the companion draws in (its rings need room); the dot is
        /// at its centre, and the centre is the point it acts on.
        public static let size: CGFloat = 28
        /// The companion: a dot smaller than the Mac pointer (design decision, 2026-12-19:
        /// "make it much smaller… Smaller than the original cursor", then
        /// "even smaller dot"). Was a 28 pt drop.
        public static let dotSize: CGFloat = 6
        public static let tip = CGPoint(x: 14, y: 14)
        public static let tipToCenter = CGSize.zero
        /// Where the dot rides: at the tail of the pointer's arrow, locked to
        /// it every frame (no spring: "follow it strictly, pixel to pixel").
        public static let restOffset = CGSize(width: 14, height: 20)
        /// Further than this from the pointer (coming back from a button it
        /// acted on), the dot glides home instead of jumping.
        public static let snapDistance: CGFloat = 40
        public static let breathPeriod: Double = 3.6
        public static func flightDuration(_ d: CGFloat) -> Double { min(max(Double(d) / 900, 0.55), 1.2) / speed.factor }

        /// How fast the companion glides to a target (Settings > Drawings).
        public enum Speed: String, CaseIterable, Sendable {
            case slow, normal, fast
            public var factor: Double { self == .slow ? 0.65 : self == .fast ? 1.6 : 1 }
        }
        nonisolated(unsafe) public static var speed: Speed = .normal
        public static func arcLift(_ d: CGFloat) -> CGFloat { min(d * 0.22, 110) }
        public static let trailSamples = 12
        public static let trailStep: Double = 0.022
        public static let maxTilt: Double = 40
        public static let pillGap: CGFloat = 22
    }

    public enum Glass {
        /// Off for the test renderer (FREEFALL_NO_GLASS=1), which draws offscreen.
        public static var enabled: Bool { ProcessInfo.processInfo.environment["FREEFALL_NO_GLASS"] != "1" }
        /// Solid look: Reduce Transparency, Increase Contrast, or FREEFALL_SOLID=1.
        public static var solid: Bool {
            Accessibility.reduceTransparency || Accessibility.increaseContrast
                || ProcessInfo.processInfo.environment["FREEFALL_SOLID"] == "1"
        }
        /// True when this Mac draws Liquid Glass and the person hasn't asked for solid.
        public static var live: Bool {
            if #available(macOS 26.0, *) { return enabled && !solid }
            return false
        }
    }

    public enum Accessibility {
        public static var increaseContrast: Bool { NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast }
        public static var reduceTransparency: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency }
    }
}

/// What the Drop shows. One mapping from protocol labels, in one place.
public enum BuddyState: String, CaseIterable, Sendable {
    case idle, listening, thinking, working, waiting, paused, error, done

    public init(label: String) {
        switch label {
        case "Listening": self = .listening
        case "Thinking": self = .thinking
        case "Working": self = .working
        case "Paused": self = .paused
        case "Waiting for you": self = .waiting
        default: self = .idle
        }
    }

    public var word: String {
        switch self {
        case .idle: return ""
        case .listening: return "Listening"
        case .thinking: return "Thinking"
        case .working: return "Working"
        case .waiting: return "Waiting for you"
        case .paused: return "Paused"
        case .error: return "Error"
        case .done: return "Done"
        }
    }

    public var dot: Color {
        switch self {
        case .waiting, .paused: return Theme.Palette.waiting
        case .error: return Theme.Palette.danger
        case .done: return Theme.Palette.success
        default: return Theme.Palette.accent
        }
    }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
}

/// The floating layer: Liquid Glass on macOS 26 and later, frosted material
/// before that, solid when Reduce Transparency or Increase Contrast is on.
/// Apple: glass is for controls and navigation that float above content.
public struct FloatingSurface<S: Shape>: ViewModifier {
    let shape: S
    let material: Material
    var tint: Color? = nil

    static var solid: Bool { Theme.Glass.solid }

    public func body(content: Content) -> some View {
        if #available(macOS 26.0, *), Theme.Glass.live {
            content
                .glassEffect(tint.map { Glass.regular.tint($0) } ?? .regular, in: shape)
                .shadow(color: .black.opacity(0.10), radius: 8, y: 4)
        } else {
            frosted(content)
        }
    }

    func frosted(_ content: Content) -> some View {
        content
            .background {
                if Self.solid {
                    shape.fill(Theme.Palette.surface)
                } else {
                    shape.fill(material).overlay(shape.fill(Theme.Palette.materialTint))
                }
            }
            .overlay(shape.stroke(Theme.Accessibility.increaseContrast ? Theme.Palette.text.opacity(0.35) : Theme.Palette.line,
                                  lineWidth: Theme.Accessibility.increaseContrast ? 1 : 0.5))
            .shadow(color: .black.opacity(0.16), radius: 9, y: 6)
            .shadow(color: .black.opacity(0.10), radius: 1, y: 1)
    }
}

/// Glass for a control (a button or a small round control): interactive
/// Liquid Glass on macOS 26, a plain fill before that.
public struct GlassControl<S: Shape>: ViewModifier {
    let shape: S
    var tint: Color? = nil
    var fallback: Color

    public func body(content: Content) -> some View {
        if #available(macOS 26.0, *), Theme.Glass.live {
            content.glassEffect((tint.map { Glass.regular.tint($0) } ?? .regular).interactive(), in: shape)
        } else {
            content.background(shape.fill(tint ?? fallback))
        }
    }
}

extension View {
    public func floatingSurface<S: Shape>(_ shape: S, material: Material = .ultraThinMaterial, tint: Color? = nil) -> some View {
        modifier(FloatingSurface(shape: shape, material: material, tint: tint))
    }
    public func glassControl<S: Shape>(_ shape: S, tint: Color? = nil, fallback: Color = Theme.Palette.surface) -> some View {
        modifier(GlassControl(shape: shape, tint: tint, fallback: fallback))
    }
}

// MARK: - Buddy capsule tokens (2026-12-19 rebuild: one drop, one capsule)

extension Theme.Palette {
    /// Filled buttons (the capsule's "Now"): white text passes AA on it.
    public static let action = Theme.dynamic(Theme.Hex.action)
    public static let onAction = Theme.dynamic(Theme.Hex.onAction)
    /// Stopped (Esc twice): grey and still. Amber is kept for "needs you".
    public static let stopped = Theme.dynamic(Theme.Hex.text3)
    public static let stoppedDeep = Theme.dynamic(Theme.Hex.text2)
}

extension Theme.Buddy {
    /// The capsule beside the drop: its gap from the drop's circle, its row
    /// height, the answer card's width and corner, and the smallest hit area.
    public static let capsuleGap: CGFloat = 10
    public static let capsuleHeight: CGFloat = 32
    public static let capsuleCardWidth: CGFloat = 280
    public static let capsuleCardRadius: CGFloat = 16
    public static let hitArea: CGFloat = 24
    /// The hands-free ring's slow pulse (seconds per breath).
    public static let handsFreePulse: Double = 2.4
}
