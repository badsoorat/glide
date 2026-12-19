import AppKit
import FreefallCore
import SwiftUI

/// The Drop: a circle (r 9, centre 16,16 in a 28 pt box) with a tangent point
/// at (3, 3), which is the hotspot.
public struct DropShape: Shape {
    public init() {}
    public func path(in rect: CGRect) -> Path {
        let k = rect.width / 28
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * k, y: rect.minY + y * k) }
        var path = Path()
        path.move(to: p(3, 3))
        path.addLine(to: p(18.43, 7.34))
        let c = p(16, 16)
        let a0 = atan2(7.34 - 16, 18.43 - 16)
        let a1 = atan2(18.43 - 16, 7.34 - 16)
        path.addArc(center: c, radius: 9 * k, startAngle: .radians(a0), endAngle: .radians(a1), clockwise: false)
        path.closeSubpath()
        return path
    }
}

/// The drop's colour is the state: violet busy, amber needs you, red wrong,
/// green done, grey stopped.
enum DropTone: CaseIterable {
    case accent, amber, red, green, grey

    init(_ state: BuddyState, stopped: Bool) {
        switch state {
        case .waiting: self = .amber
        case .paused: self = stopped ? .grey : .amber
        case .error: self = .red
        case .done: self = .green
        default: self = .accent
        }
    }

    var colors: [Color] {
        let P = Theme.Palette.self
        switch self {
        case .accent: return Theme.Gradient.colors(for: .idle)
        case .amber: return Theme.Gradient.colors(for: .waiting)
        case .red: return Theme.Gradient.colors(for: .error)
        case .green: return [P.success.opacity(0.85), P.success, P.success]
        case .grey: return [P.stopped.opacity(0.85), P.stopped, P.stoppedDeep]
        }
    }

    var glow: (Color, CGFloat, CGFloat) {
        let P = Theme.Palette.self
        switch self {
        case .amber: return (P.waiting.opacity(0.45), 7, 4)
        case .red: return (P.danger.opacity(0.4), 6, 4)
        case .green: return (P.success.opacity(0.4), 6, 4)
        case .grey: return (Color.black.opacity(0.18), 5, 3)
        case .accent: return (P.accent.opacity(0.40), 6, 4)
        }
    }
}

/// Inner glyph: pause bars, stop square, check or "!".
struct BuddyGlyph: View {
    let state: BuddyState
    var stopped = false
    var body: some View {
        Group {
            switch state {
            case .paused where stopped:
                RoundedRectangle(cornerRadius: 1.2).frame(width: 6, height: 6)
            case .paused, .waiting:
                HStack(spacing: 2.2) {
                    RoundedRectangle(cornerRadius: 0.8).frame(width: 2.2, height: 7)
                    RoundedRectangle(cornerRadius: 0.8).frame(width: 2.2, height: 7)
                }
            case .error:
                Text("!").font(.system(size: 10, weight: .heavy))
            case .done:
                Image(systemName: "checkmark").font(.system(size: 7.5, weight: .heavy))
            default:
                EmptyView()
            }
        }
        .foregroundStyle(.white)
        .position(x: 16, y: 16)
        .transition(.scale.combined(with: .opacity))
    }
}

/// The companion: a small dot with its state effects, centred in a 28 x 28
/// box (the rings need the room). The centre is the point it acts on.
public struct BuddyView: View {
    public let state: BuddyState
    public var micLevel: Double = 0
    public var time: Double = 0
    public var breath: Double = 0
    public var burst: Double? = nil  // seconds since a done burst started
    /// Hands-free listening is on: a slow-pulsing ring while idle.
    public var handsFree = false
    /// Stopped by the user: grey with a stop square.
    public var stopped = false

    public init(state: BuddyState, micLevel: Double = 0, time: Double = 0, breath: Double = 0, burst: Double? = nil,
                handsFree: Bool = false, stopped: Bool = false)
    {
        self.state = state
        self.micLevel = micLevel
        self.time = time
        self.breath = breath
        self.burst = burst
        self.handsFree = handsFree
        self.stopped = stopped
    }

    var tone: DropTone { DropTone(state, stopped: stopped) }

    var glow: (Color, CGFloat, CGFloat) {
        state == .working ? (Theme.Palette.accent.opacity(0.55), 10, 6) : tone.glow
    }

    public var body: some View {
        let reduce = Theme.Motion.reduce
        let d = Theme.Buddy.dotSize
        let accent = Theme.Palette.accent
        ZStack {
            if handsFree && state == .idle {
                // A thin ring, breathing slowly; still under Reduce Motion.
                let k = reduce ? 0.5 : (1 - cos(2 * .pi * time / Theme.Buddy.handsFreePulse)) / 2
                Circle().stroke(accent, lineWidth: 1.2)
                    .frame(width: d + 6, height: d + 6)
                    .scaleEffect(1 + 0.15 * k)
                    .opacity(0.45 + 0.35 * k)
            }
            if state == .listening {
                // One ring that grows with the voice.
                let lv = micLevel
                Circle().stroke(accent, lineWidth: 1.2)
                    .frame(width: d + 4, height: d + 4)
                    .scaleEffect(reduce ? 1.4 : 1 + lv * 1.4)
                    .opacity(reduce ? 0.3 + lv * 0.5 : 0.55)
            }
            if state == .thinking && !reduce {
                // A soft halo that comes and goes.
                let k = (1 - cos(2 * .pi * time / 1.1)) / 2
                Circle().fill(accent.opacity(0.25 * k)).frame(width: d + 8, height: d + 8)
            }
            if let b = burst, b < 0.6, !reduce {
                // The green ripple on Done (none under Reduce Motion).
                Circle().stroke(Theme.Palette.success, lineWidth: 1.5)
                    .frame(width: d + 2, height: d + 2)
                    .scaleEffect(1 + 2.2 * (b / 0.6))
                    .opacity(0.6 * (1 - b / 0.6))
            }
            // Stacked fills so the state colour cross-fades.
            ForEach(DropTone.allCases, id: \.self) { t in
                Circle().fill(LinearGradient(colors: t.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: d, height: d)
                    .opacity(t == tone ? 1 : 0)
            }
            Circle().stroke(.white.opacity(0.95), lineWidth: 1.25).frame(width: d, height: d)
            if Theme.Accessibility.increaseContrast {
                Circle().stroke(Theme.Palette.text.opacity(0.7), lineWidth: 1).frame(width: d + 2.5, height: d + 2.5)
            }
        }
        .frame(width: Theme.Buddy.size, height: Theme.Buddy.size)
        .compositingGroup()
        .shadow(color: .black.opacity(0.3), radius: 1, y: 0.5)
        .shadow(color: glow.0.opacity(0.6), radius: 3)
        .scaleEffect(1 + 0.08 * breath)
        .animation(.easeInOut(duration: Theme.Duration.fast), value: state)
        .animation(.easeInOut(duration: Theme.Duration.fast), value: stopped)
        .accessibilityHidden(true)
    }
}

extension BuddyState {
    var usesAccent: Bool { !(self == .waiting || self == .paused || self == .error || self == .done) }
}

/// A light band sweeping across at 115 degrees every 1.1 s.
struct ShimmerBand: View {
    let time: Double
    var body: some View {
        let phase: Double = time.truncatingRemainder(dividingBy: 1.1) / 1.1
        let colors: [Color] = [Color.clear, Color.white.opacity(0.8), Theme.Palette.glow.opacity(0.5), Color.clear]
        let x: CGFloat = -24 + 48 * CGFloat(phase)
        return LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
            .frame(width: 14, height: 48)
            .rotationEffect(.degrees(25))
            .offset(x: x)
            .frame(width: 28, height: 28)
    }
}

// MARK: - The capsule

/// One glass capsule beside the drop that carries everything: what it hears,
/// what it heard, the step, the question, the answer, a stop, an error, done.
/// It morphs between states with one spring; the text cross-fades.
public struct BuddyCapsule: View {
    public let content: BuddyModel.Capsule
    public var time: Double = 0
    public var micLevel: Double = 0
    /// ✕: stops the task while Glide works, else closes the capsule.
    public var onClose: () -> Void = {}
    /// "Details" on an error; nil hides it.
    public var onDetails: (() -> Void)?
    public var onApprove: (BuddyModel.ConfirmSource) -> Void = { _ in }
    public var onCancel: () -> Void = {}
    public var onHoverConfirm: (Bool) -> Void = { _ in }
    @Environment(\.colorScheme) private var scheme

    public init(content: BuddyModel.Capsule, time: Double = 0, micLevel: Double = 0, onClose: @escaping () -> Void = {},
                onDetails: (() -> Void)? = nil, onApprove: @escaping (BuddyModel.ConfirmSource) -> Void = { _ in },
                onCancel: @escaping () -> Void = {}, onHoverConfirm: @escaping (Bool) -> Void = { _ in })
    {
        self.content = content
        self.time = time
        self.micLevel = micLevel
        self.onClose = onClose
        self.onDetails = onDetails
        self.onApprove = onApprove
        self.onCancel = onCancel
        self.onHoverConfirm = onHoverConfirm
    }

    var isCard: Bool {
        switch content {
        case .answer, .guide: return true
        default: return false
        }
    }
    var isConfirm: Bool { if case .confirm = content { return true } else { return false } }

    public var body: some View {
        // One shape for every look: a 32 pt row with a 16 pt corner is a
        // capsule; the answer card keeps the corner and grows.
        let shape = RoundedRectangle(cornerRadius: Theme.Buddy.capsuleCardRadius, style: .continuous)
        inner
            .id(content.kind)
            .transition(.opacity)
            .padding(.leading, isCard ? 14 : (isConfirm ? 6 : 12))
            .padding(.trailing, isCard ? 10 : 4)
            .padding(.vertical, isCard ? 12 : 0)
            .frame(minHeight: Theme.Buddy.capsuleHeight)
            // Dark: a backing under the glass. Glass alone over a light app
            // went mid-grey, and the quiet text ("2 of 4", done Guide steps)
            // all but vanished (2026-12-19 check); a thicker tint did not help.
            .background { if scheme == .dark { shape.fill(Theme.Palette.surface.opacity(0.8)) } }
            .floatingSurface(shape, material: .regularMaterial, tint: Theme.Palette.surface.opacity(0.55))  // readable over any backdrop, light or dark
            .overlay {
                if isConfirm { shape.strokeBorder(Theme.Palette.waiting, lineWidth: 1.5) }
            }
            .fixedSize()
            .opacity(fade)
            .animation(Theme.Motion.buddy, value: content.kind)
    }

    /// An answer fades out at the end of its time.
    var fade: Double { if case .answer(let b) = content { return b.opacity(at: time) } else { return 1 } }

    @ViewBuilder var inner: some View {
        switch content {
        case .listening(let words):
            row(label: "Glide is listening: \(words ?? "")", close: "Stop listening") {
                LevelMeter(level: micLevel, time: time)
                HStack(spacing: 2) {
                    Text(words ?? "Listening")
                        .font(Theme.Typography.bubble)
                        .foregroundStyle(words == nil ? Theme.Palette.text2 : Theme.Palette.text)
                        .lineLimit(1).truncationMode(.head)
                        .frame(maxWidth: 260, alignment: .leading)
                    Rectangle().fill(Theme.Palette.accent).frame(width: 1.5, height: 15)
                        .opacity(Theme.Motion.reduce || time.truncatingRemainder(dividingBy: 1) < 0.5 ? 1 : 0)
                }
            }
        case .thinking(let heard):
            row(label: heard.map { "Glide heard \"\($0)\". Thinking" } ?? "Glide is thinking", close: "Stop task") {
                if let heard {
                    Text("\u{201C}\(heard)\u{201D}")
                        .font(Theme.Typography.bubble).foregroundStyle(Theme.Palette.text)
                        .lineLimit(1).truncationMode(.middle)
                        .frame(maxWidth: 240, alignment: .leading)
                    Divider().frame(height: 14)
                }
                ShimmerText(text: BuddyState.thinking.word, time: time)
            }
        case .working(let step, let progress):
            row(label: "Glide: \(step)" + (progress.map { ", step \($0.index) of \($0.total)" } ?? ""), close: "Stop task") {
                Text(step).font(Theme.Typography.bubble).foregroundStyle(Theme.Palette.text)
                    .lineLimit(1).frame(maxWidth: 260, alignment: .leading)
                    .contentTransition(.interpolate)
                if let p = progress {
                    Text("\(p.index) of \(p.total)").font(Theme.Typography.callout.monospacedDigit())
                        .foregroundStyle(Theme.Palette.text3)
                }
            }
        case .guide(let steps, let current):
            GuideSteps(steps: steps, current: current, onClose: onClose)
        case .confirm(let c):
            ConfirmPill(summary: c.summary, remaining: c.remaining(at: time), total: c.total, hovering: c.hoverStart != nil,
                        onApprove: onApprove, onCancel: onCancel)
                .onHover(perform: onHoverConfirm)
        case .answer(let b):
            AnswerBody(bubble: b, time: time, onClose: onClose)
        case .stopped(let text):
            row(label: "Glide stopped", close: "Close") {
                Circle().fill(Theme.Palette.stopped).frame(width: 6, height: 6)
                Text(text).font(Theme.Typography.bubble).foregroundStyle(Theme.Palette.text)
            }
        case .paused(let text):
            row(label: "Glide, \(text)", close: "Stop task") {
                Circle().fill(Theme.Palette.waiting).frame(width: 6, height: 6)
                Text(text).font(Theme.Typography.bubble).foregroundStyle(Theme.Palette.text)
            }
        case .error(let text):
            row(label: "Glide: \(text)", close: "Close") {
                Text(text).font(Theme.Typography.bubble).foregroundStyle(Theme.Palette.text).lineLimit(1)
                if let onDetails {
                    Button(action: onDetails) {
                        Text("Details").font(Theme.Typography.callout).underline()
                            .foregroundStyle(Theme.Palette.text2)
                            .frame(minHeight: Theme.Buddy.hitArea)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Details")
                    .accessibilityHint("Opens the task in the panel")
                }
            }
        case .done(let text, let took):
            row(label: "Glide, \(text)" + (took.map { ", took \(Self.seconds($0)) seconds" } ?? ""), close: nil) {
                Circle().fill(Theme.Palette.success).frame(width: 6, height: 6)
                Text(text).font(Theme.Typography.bubble).foregroundStyle(Theme.Palette.text)
                if let took {
                    Text("took \(Self.seconds(took)) s").font(Theme.Typography.callout.monospacedDigit())
                        .foregroundStyle(Theme.Palette.text3)
                }
            }
            .padding(.trailing, 8)
        }
    }

    static func seconds(_ s: Double) -> Int { max(1, Int(s.rounded())) }

    /// A one-line capsule: content, then ✕ (unless `close` is nil).
    func row<C: View>(label: String, close: String?, @ViewBuilder _ c: () -> C) -> some View {
        HStack(spacing: 8) {
            c()
            if let close { CloseButton(help: close, action: onClose) }
        }
        .frame(height: Theme.Buddy.capsuleHeight)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

/// ✕ in the capsule: an 18 pt disc inside a 24 pt hit area.
struct CloseButton: View {
    let help: String
    let action: () -> Void
    @ViewState private var hover = false
    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(Theme.Palette.text.opacity(hover ? 0.14 : 0.07)).frame(width: 18, height: 18)
                Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.Palette.text2)
            }
            .frame(width: Theme.Buddy.hitArea, height: Theme.Buddy.hitArea)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

/// Five bars that follow the microphone.
struct LevelMeter: View {
    let level: Double
    let time: Double
    var body: some View {
        let reduce = Theme.Motion.reduce
        HStack(spacing: 2) {
            ForEach(0..<5, id: \.self) { i in
                let wobble = reduce ? 0.6 : 0.55 + 0.45 * abs(sin(time * 9 + Double(i) * 1.3))
                let shape = [0.5, 0.8, 1, 0.75, 0.45][i]
                Capsule().fill(Theme.Palette.accent)
                    .frame(width: 2.2, height: max(3, 14 * min(1, 0.25 + level * 1.4) * shape * wobble))
            }
        }
        .frame(width: 20, height: 16)
        .accessibilityHidden(true)
    }
}

/// "Thinking" with a light sweeping across it (plain under Reduce Motion).
struct ShimmerText: View {
    let text: String
    let time: Double
    var body: some View {
        let t = Text(text).font(Theme.Typography.bubble).foregroundStyle(Theme.Palette.text2)
        if Theme.Motion.reduce {
            t
        } else {
            let phase = time.truncatingRemainder(dividingBy: 1.4) / 1.4
            t.overlay(
                LinearGradient(stops: [.init(color: .clear, location: max(0, phase - 0.25)),
                                       .init(color: Theme.Palette.accent, location: phase),
                                       .init(color: .clear, location: min(1, phase + 0.25))],
                               startPoint: .leading, endPoint: .trailing)
                    .mask(t)
            )
        }
    }
}

/// The answer inside the capsule's card: the reply, typed on, then Copy and ✕
/// (the same actions as the drawn answer card).
struct AnswerBody: View {
    let bubble: BuddyModel.Bubble
    let time: Double
    let onClose: () -> Void
    @ViewState private var copied = false

    var body: some View {
        let shown = String(bubble.text.prefix(bubble.visible(at: time)))
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topLeading) {
                // The full text sizes the card from the start, so it does not grow line by line.
                Text(bubble.text).hidden()
                Text(shown)
            }
            .font(Theme.Typography.bubble)
            .foregroundStyle(Theme.Palette.text)
            .lineLimit(8)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: Theme.Buddy.capsuleCardWidth - 24, alignment: .leading)
            .accessibilityLabel("Glide says: \(bubble.text)")
            HStack(spacing: 6) {
                CardButton(title: copied ? "Copied" : "Copy", symbol: copied ? "checkmark" : "doc.on.doc", help: "Copy the answer") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(AnswerBlock.plain(bubble.text), forType: .string)
                    copied = true
                }
                CardButton(title: nil, symbol: "xmark", help: "Close the answer", action: onClose)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Glide's answer")
    }
}

/// Guide's steps in the capsule's card: a number on each, the current one
/// (the newest) bold, earlier ones quieter with a check; ✕ ends Guide.
struct GuideSteps: View {
    let steps: [String]
    let current: Int

    let onClose: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(steps.enumerated()), id: \.offset) { i, text in
                    let now = i == current
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        ZStack {
                            Circle().fill(now ? Theme.Palette.accent : Theme.Palette.text.opacity(0.12))
                            if now {
                                Text("\(i + 1)").font(.system(size: 9.5, weight: .bold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(.white)
                            } else {
                                Image(systemName: "checkmark").font(.system(size: 7, weight: .heavy))
                                    .foregroundStyle(Theme.Palette.text2)
                            }
                        }
                        .frame(width: 16, height: 16)
                        .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
                        Text(text)
                            .font(Theme.Typography.bubble.weight(now ? .semibold : .regular))
                            .foregroundStyle(now ? Theme.Palette.text : Theme.Palette.text3)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(now ? "Now, step \(i + 1): \(text)" : "Step \(i + 1), shown: \(text)")
                }
                Text("Guide: you do the clicking").font(Theme.Typography.callout).foregroundStyle(Theme.Palette.text3)
                    .padding(.top, 2)
            }
            .frame(maxWidth: Theme.Buddy.capsuleCardWidth - 48, alignment: .leading)
            CloseButton(help: "End Guide", action: onClose)
                .padding(.top, -6)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Guide steps")
    }
}

/// Countdown ring + summary + "skips in N s" + Cancel / Now, inside the capsule.
public struct ConfirmPill: View {
    public let summary: String
    public let remaining: Double
    public let total: Double
    public var hovering = false
    public var onApprove: (BuddyModel.ConfirmSource) -> Void
    public var onCancel: () -> Void

    public init(summary: String, remaining: Double, total: Double, hovering: Bool = false,
                onApprove: @escaping (BuddyModel.ConfirmSource) -> Void, onCancel: @escaping () -> Void)
    {
        self.summary = summary
        self.remaining = remaining
        self.total = total
        self.hovering = hovering
        self.onApprove = onApprove
        self.onCancel = onCancel
    }

    /// "Press Search" reads as a question: "Press Search?".
    static func question(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespaces)
        guard let last = t.last, !"?.!".contains(last) else { return t }
        return t + "?"
    }

    public var body: some View {
        let secs = Int(remaining.rounded(.up))
        HStack(spacing: 8) {
            ZStack {
                Circle().stroke(hovering ? Theme.Palette.waiting.opacity(0.2) : Theme.Palette.text.opacity(0.12), lineWidth: 2)
                Circle().trim(from: 0, to: total > 0 ? remaining / total : 0)
                    .stroke(Theme.Palette.waiting, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(secs)").font(.system(size: 9.5, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(Theme.Palette.text)
            }
            .frame(width: 20, height: 20)
            Text(Self.question(summary)).font(Theme.Typography.bubble).foregroundStyle(Theme.Palette.text).lineLimit(1)
            Text("skips in \(secs) s").font(Theme.Typography.callout.monospacedDigit()).foregroundStyle(Theme.Palette.text3)
            Rectangle().fill(Theme.Palette.lineStrong).frame(width: 0.5, height: 16)
            Button("Cancel", action: onCancel)
                .buttonStyle(PillTextButton(color: Theme.Palette.text, filled: false))
                .keyboardShortcut(.cancelAction)
            // No Return shortcut: a Return still on its way from the agent's
            // own typed line must never approve. Esc still cancels.
            Button("Now") { onApprove(Self.buttonSource()) }
                .buttonStyle(PillTextButton(color: Theme.Palette.onAction, filled: true, fill: Theme.Palette.action))
        }
        .frame(height: Theme.Buddy.capsuleHeight)
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Glide wants to \(summary.lowercased()) in \(secs) seconds")
        .accessibilityAction(named: "Cancel", onCancel)
        .accessibilityAction(named: "Do it now") { onApprove(.accessibility) }
    }

    /// A click, or a key on the focused button (full keyboard access).
    static func buttonSource() -> BuddyModel.ConfirmSource {
        switch (NSApp as NSApplication?)?.currentEvent?.type {
        case .keyDown?, .keyUp?: return .key
        default: return .click
        }
    }
}

struct PillTextButton: ButtonStyle {
    let color: Color
    let filled: Bool
    var fill: Color? = nil
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.Typography.label)
            .foregroundStyle(color)
            .padding(.horizontal, 10)
            .frame(height: Theme.Buddy.hitArea)
            .background(Capsule().fill(background(pressed: configuration.isPressed)))
            .contentShape(Capsule())
    }

    func background(pressed: Bool) -> Color {
        if let fill { return filled ? fill.opacity(pressed ? 0.8 : 1) : .clear }
        return filled || pressed ? Theme.Palette.text.opacity(pressed ? 0.14 : 0.07) : .clear
    }
}
