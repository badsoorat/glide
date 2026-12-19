import AppKit
import Combine
import FreefallCore
import QuartzCore
import SwiftUI

/// State of the companion and everything around it (the capsule beside the
/// drop, which carries the words, the step, the question and the answer; ink). Positions are Quartz global points. Advanced at
/// 60 Hz by `OverlayController`; views read `pose` and the published fields.
public final class BuddyModel: ObservableObject {
    public struct Pose: Equatable {
        public var tip: CGPoint = .zero
        public var tilt: Double = 0
        public var scale: Double = 1
        public var breath: Double = 0  // 0...1
        public var trail: [TrailDot] = []
        public var shake: CGFloat = 0
        public var time: Double = 0
    }

    public struct TrailDot: Equatable, Identifiable {
        public var id: Int
        public var point: CGPoint
        public var size: CGFloat
        public var alpha: Double
    }

    public struct Bubble: Equatable {
        public enum Style: Equatable { case transcript, say }
        public var text: String
        public var style: Style
        public var start: Double
        /// Seconds the pointer rested on the answer: the card waits that long
        /// before it fades, so Copy is never pulled away from under the pointer.
        public var hold: Double = 0
        /// Characters visible at `time` (type-on 22 ms per char, capped 0.9 s).
        public func visible(at time: Double) -> Int {
            guard style == .say else { return text.count }
            let per = min(0.022, 0.9 / Double(max(1, text.count)))
            return min(text.count, max(0, Int((time - start) / per)))
        }
        public func expired(at time: Double) -> Bool {
            guard style == .say else { return false }
            let typed = min(0.9, 0.022 * Double(text.count))
            let words = Double(text.split(separator: " ").count)
            return time > start + hold + typed + 3 + 0.04 * words + Theme.Duration.slow
        }
        public func opacity(at time: Double) -> Double {
            guard style == .say else { return 1 }
            let typed = min(0.9, 0.022 * Double(text.count))
            let words = Double(text.split(separator: " ").count)
            let fadeStart = start + hold + typed + 3 + 0.04 * words
            return time < fadeStart ? 1 : max(0, 1 - (time - fadeStart) / Theme.Duration.slow)
        }
    }

    public struct Confirm: Equatable {
        public var id: String
        public var summary: String
        public var total: Double
        public var start: Double
        public var pausedFor: Double = 0
        public var hoverStart: Double?
        /// Where the drop is parked on the control it will act on (global
        /// points), when known: the capsule then goes below the drop so it
        /// never covers that control.
        public var target: CGPoint?
        /// The control itself (global points), when one was found under the
        /// target: outlined in amber while Glide asks.
        public var targetRect: CGRect?
        public func remaining(at time: Double) -> Double {
            let paused = pausedFor + (hoverStart.map { time - $0 } ?? 0)
            return max(0, total - (time - start - paused))
        }
    }

    /// A drawing on the overlay. Shapes: circle, rect (inspect), highlight,
    /// arrow (from `rect.origin` to `end`), label (a bubble next to `rect`),
    /// text. Fades out over its last `fade` seconds.
    public struct Ink: Identifiable, Equatable {
        public var id = UUID()
        public var shape: String
        public var rect: CGRect  // global points
        public var color: Color
        public var until: Double
        public var text: String?
        /// Arrow head, global points.
        public var end: CGPoint?
        /// Draw only inside these rects (the target app's windows, global
        /// points); nil draws anywhere.
        public var clip: [CGRect]?
        public var fade: Double = 0.8

        public func opacity(at t: Double) -> Double {
            guard fade > 0 else { return t < until ? 1 : 0 }
            return max(0, min(1, (until - t) / fade))
        }
    }

    /// How long Guide ink and points stay up (seconds), fading at the end.
    public static let guideInkSeconds = 6.0

    @Published public var state: BuddyState = .idle
    @Published public var labelText: String = ""
    @Published public private(set) var pose = Pose()
    @Published public var bubble: Bubble?
    @Published public var confirm: Confirm?
    @Published public var micLevel: Double = 0
    @Published public var ink: [Ink] = []
    @Published public var visible = true
    /// Hands-free listening is on (the app sets it): while idle, the drop
    /// wears a slow-pulsing accent ring. Static under Reduce Motion.
    @Published public var handsFree = false
    /// Where the current task is in its plan ("2 of 4"). Only a saved
    /// routine's replay reports it (`computer.label.updated` step/steps); a
    /// planner run has no plan to count, so its capsule shows the step alone.
    /// Kept while Glide asks about a step, cleared when the task ends.
    @Published public var stepProgress: StepProgress?
    /// Guide: the steps pointed at so far in this task, oldest first. The
    /// last one is the current step (bold in the card).
    @Published public private(set) var guideSteps: [String] = []
    /// When the steps card goes, once the task is over (refreshed by each point).
    var guideUntil: Double?
    /// How long the steps card stays after the last point (seconds).
    public static let guideCardSeconds = 15.0
    /// At most this many steps in the card (the oldest go first).
    public static let guideCardMax = 6
    /// What Glide last heard (the user's own words), shown in quotes while
    /// it thinks so a mishearing is caught before it acts.
    @Published public private(set) var heard: String?
    /// How long the last task took (seconds), shown on "Done".
    @Published public private(set) var took: Double?
    @Published public private(set) var burstStart: Double?
    @Published public private(set) var ripple: (point: CGPoint, time: Double)? {
        didSet {}
    }

    public var followPointer = true
    /// Global frame of the visible pill (for click routing), set by the view.
    public var pillRect: CGRect?
    public var onStop: (() -> Void)?
    /// "Details" on an error: the app opens the task in the panel. Nil hides Details.
    public var onDetails: (() -> Void)?
    public var onConfirm: ((String, Bool) -> Void)?

    var flight: Flight?
    /// The dot rode the pointer last frame. Not after it was away (acting,
    /// a Guide point, beside a capsule): then a far way home is a glide.
    var locked = true
    var landing: [(Double, () -> Void)] = []
    var velocity = CGPoint.zero
    var lastAdvance: Double = 0
    var lastStateChange: Double = 0
    var errorStart: Double?
    var stateReset: Double?
    var rawLevel: Double = 0
    /// When the current task started (first Thinking, Working or Waiting).
    var taskStart: Double?

    public init() {
        let p = Displays.pointer
        pose.tip = CGPoint(x: p.x + Theme.Buddy.restOffset.width, y: p.y + Theme.Buddy.restOffset.height)
    }

    public static var now: Double { CACurrentMediaTime() }

    // MARK: - Commands from the session

    public func setLabel(_ label: String, detail: String? = nil) {
        let s = BuddyState(label: label)
        // "Working" again with no detail: keep the step Glide is on.
        let working = detail.map { String($0.prefix(32)) } ?? doingText ?? label
        set(state: s, text: s == .working ? working : (s == .idle ? "" : label))
    }

    /// What Glide is doing now ("Typing “Jev”"), from the command it runs
    /// (`StepWords`). Shown on the working capsule; kept through a question
    /// about the step; gone when the task ends.
    public private(set) var doingText: String?

    /// A command is running: its words go on the working capsule. A
    /// question for the user (waiting) keeps its own words.
    public func doing(_ text: String) {
        doingText = text
        guard state == .working || state == .thinking else { return }
        set(state: .working, text: text)
    }

    public func set(state s: BuddyState, text: String? = nil) {
        let changed = s != state
        let was = state
        let t = Self.now
        switch s {
        case .thinking, .working, .waiting:
            if taskStart == nil {
                taskStart = t
                endGuide()  // a new task: last task's steps are not this one's
            }
        case .done:
            took = taskStart.map { t - $0 }
            taskStart = nil
            doingText = nil
        default:
            taskStart = nil
            doingText = nil
        }
        if s != .done { took = nil }
        if s != .working && s != .waiting { stepProgress = nil }
        if s == .error || s == .paused { endGuide() }
        switch s {
        case .done, .error, .paused: heard = nil
        case .idle where was != .listening: heard = nil  // listening, then thinking: keep what it heard
        case .listening where was != .listening:
            // A new utterance: last time's words are not what it hears now.
            if let b = bubble, b.style == .transcript, t - b.start > 0.3 { bubble = nil }
        default: break
        }
        state = s
        labelText = text ?? s.word
        if changed {
            lastStateChange = Self.now
            Announcer.shared.announce("Glide is \(labelText.isEmpty ? "idle" : labelText)")
        }
        errorStart = s == .error ? Self.now : nil
        if s == .done { burstStart = Self.now }
        stateReset = (s == .error || s == .done) ? Self.now + 4 : nil
        if s != .waiting, let c = confirm {
            // Never drop a pending confirmation silently: the brain is blocked
            // on the reply. Leaving the waiting state answers no.
            confirm = nil
            cancelPreview()  // the previewed line will not run
            onConfirm?(c.id, false)
        }
    }

    /// A few plain words on the pill: 40 characters at most, never cut mid-word.
    public func showError(_ text: String) { set(state: .error, text: CompanionNotice.fit(text)) }

    public func say(_ text: String) { bubble = Bubble(text: text, style: .say, start: Self.now) }
    public func transcript(_ text: String) {
        bubble = Bubble(text: text, style: .transcript, start: Self.now)
        heard = text
    }

    /// "N of M" for the working capsule.
    public struct StepProgress: Equatable, Sendable {
        public var index: Int, total: Int
        public init(index: Int, total: Int) { self.index = index; self.total = total }
    }

    /// What the one capsule beside the drop carries. Nil: the drop alone.
    public enum Capsule: Equatable {
        case listening(words: String?)
        case thinking(heard: String?)
        case working(step: String, progress: StepProgress?)
        /// Guide: the steps so far; `current` (the newest) is bold.
        case guide(steps: [String], current: Int)
        case confirm(Confirm)
        case answer(Bubble)
        case stopped(String)
        case paused(String)
        case error(String)
        case done(String, took: Double?)

        /// One key per look, for the morph between states.
        public var kind: String {
            switch self {
            case .listening: return "listening"
            case .thinking: return "thinking"
            case .working: return "working"
            case .guide: return "guide"
            case .confirm: return "confirm"
            case .answer: return "answer"
            case .stopped: return "stopped"
            case .paused: return "paused"
            case .error: return "error"
            case .done: return "done"
            }
        }
    }

    /// Stopped by the user (Esc twice): grey, not amber.
    public var isStopped: Bool { state == .paused && labelText == "Stopped" }

    /// The capsule now. A question for the user comes first, then an error,
    /// then an answer, then the state's own words.
    public var capsule: Capsule? {
        if let c = confirm { return .confirm(c) }
        if state == .error { return .error(labelText) }
        if let b = bubble, b.style == .say { return .answer(b) }
        if !guideSteps.isEmpty, state != .listening, state != .paused, state != .waiting {
            return .guide(steps: guideSteps, current: guideSteps.count - 1)
        }
        switch state {
        case .idle: return nil
        case .listening: return .listening(words: bubble?.style == .transcript ? bubble?.text : nil)
        case .thinking: return .thinking(heard: heard)
        case .working: return .working(step: labelText.isEmpty ? BuddyState.working.word : labelText, progress: stepProgress)
        case .waiting: return .paused(labelText)
        case .paused: return isStopped ? .stopped(labelText) : .paused(labelText)
        case .error: return .error(labelText)
        case .done: return .done(labelText.isEmpty ? BuddyState.done.word : labelText, took: took)
        }
    }

    /// ✕ on the capsule. While Glide works it stops the task (as Esc twice
    /// does); on an answer, a stop or an error it only closes the capsule.
    public func closeCapsule() {
        switch capsule {
        case .answer?: bubble = nil
        case .stopped?, .error?, .done?: set(state: .idle, text: "")
        case .guide?:
            // ✕ ends Guide: the steps and marks go, and a task still running stops.
            endGuide()
            clearInk()
            switch state {
            case .thinking, .working: onStop?()
            case .done: set(state: .idle, text: "")
            default: break
            }
        case .confirm?: answerConfirm(false, source: .click)
        default: onStop?()
        }
    }

    /// Who answered the confirmation pill; logged with every approval.
    public enum ConfirmSource: String, Sendable {
        case click, key
        case accessibility = "accessibility action"
        case program  // Glide itself: a time-out, a state change, a demo
    }

    /// No approval counts in the first `approveSettle` seconds of a pill: an
    /// input already on its way (a Return from the agent's typed line, a
    /// click near where the pill appears) cannot press it.
    public static let approveSettle = 0.5
    var clock: () -> Double = { BuddyModel.now }
    /// Why the input being handled now cannot be the user's (it was posted
    /// by Glide, or the executor is acting), or nil.
    var injectedReason: () -> String? = { BuddyModel.liveInjectedReason() }
    /// Local log lines (approvals and ignored approvals, with their source).
    public var onLog: ((String) -> Void)?

    static func liveInjectedReason() -> String? {
        if let e = (NSApp as NSApplication?)?.currentEvent, InjectedInput.isOurs(e.cgEvent) {
            return "the event was posted by Glide"
        }
        return InjectedInput.shared.posting ? "Glide was posting input" : nil
    }

    /// Why this approval does not count, or nil.
    static func approvalRefusal(sinceShown: Double, injected: String?) -> String? {
        if sinceShown < approveSettle { return "it came less than \(approveSettle) s after the pill appeared" }
        return injected
    }

    public func requestConfirm(id: String, summary: String, countdown: Double) {
        confirm = Confirm(id: id, summary: summary, total: max(1, countdown), start: clock(),
                          target: previewing || flight != nil ? (flight?.end ?? pose.tip) : nil,
                          targetRect: previewing ? previewRect : nil)
        set(state: .waiting, text: "Waiting for you")
        Announcer.shared.announce("Glide wants to \(summary.lowercased()) in \(Int(countdown)) seconds", high: true)
    }

    /// A "no" always counts. A "yes" counts only from the user: never in the
    /// first `approveSettle` seconds, never from input Glide posted.
    public func answerConfirm(_ approved: Bool, source: ConfirmSource = .program) {
        guard let c = confirm else { return }
        if approved {
            if let why = Self.approvalRefusal(sinceShown: clock() - c.start, injected: injectedReason()) {
                onLog?("confirmation \(c.id): approval by \(source.rawValue) ignored: \(why)")
                return
            }
            onLog?("confirmation \(c.id) approved (\(source.rawValue))")
        }
        confirm = nil
        if !approved { cancelPreview() }  // declined or timed out: the previewed line will not run
        onConfirm?(c.id, approved)
        if approved { set(state: .working, text: doingText) } else { set(state: .idle) }
    }

    public func hoverConfirm(_ inside: Bool) {
        guard var c = confirm else { return }
        let t = Self.now
        if inside, c.hoverStart == nil { c.hoverStart = t }
        if !inside, let h = c.hoverStart { c.pausedFor += t - h; c.hoverStart = nil }
        confirm = c
    }

    public func setMicLevel(_ level: Double) { rawLevel = min(1, max(0, level)) }

    public func draw(_ i: Ink) {
        ink.append(i)
        if ink.count > 24 { ink.removeFirst(ink.count - 24) }
    }

    /// `clear`, and Esc: every drawing goes at once.
    public func clearInk() {
        if !ink.isEmpty { ink.removeAll() }
        holdUntil = nil
        tracePath = nil
    }

    /// While set and in the future, the companion stays where it landed
    /// instead of following the pointer (a Guide point).
    public private(set) var holdUntil: Double?

    /// Guide: fly to a target and stay there for `hold` seconds. The user's
    /// real pointer never moves: only the overlay does.
    public func point(to target: CGPoint, hold: Double = BuddyModel.guideInkSeconds) {
        fly(to: target)
        holdUntil = Self.now + hold + (flight?.duration ?? 0)
    }

    /// The current flight (or where it parked) is a gate preview: nothing was
    /// clicked, so it lands with no ripple and `cancelPreview` takes it back.
    public private(set) var previewing = false
    /// The previewed point, and the control found under it (global points).
    var previewPoint: CGPoint?
    public private(set) var previewRect: CGRect?

    /// The control under the previewed point was found: outline it while
    /// Glide asks. Ignored once the preview moved on or ended.
    public func outlineTarget(_ rect: CGRect, at point: CGPoint) {
        guard previewing, previewPoint == point else { return }
        previewRect = rect
        if var c = confirm, c.targetRect == nil {
            c.targetRect = rect
            confirm = c
        }
    }

    /// Guide pointed at a step: it becomes the current one in the card.
    public func guideStep(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        if guideSteps.last != t {
            guideSteps.append(t)
            if guideSteps.count > Self.guideCardMax { guideSteps.removeFirst(guideSteps.count - Self.guideCardMax) }
        }
        guideUntil = Self.now + Self.guideCardSeconds
    }

    /// The steps card goes (✕, a new task, a stop, an error, its time).
    public func endGuide() {
        if !guideSteps.isEmpty { guideSteps = [] }
        guideUntil = nil
    }
    /// Whether the current flight ends with a click ripple.
    var flightRipples = true

    /// The gate is deciding a line that acts at `target`: fly there now, as
    /// feedback only. No ripple on landing; the line itself, if it comes,
    /// flies again with the normal `fly(to:)`.
    public func preview(to target: CGPoint) {
        fly(to: target)
        flightRipples = false
        previewing = true
        previewPoint = target
    }

    /// The previewed line will not run (blocked, declined, timed out, stopped,
    /// or dropped by the brain): end the flight and go back to the pointer,
    /// instead of staying parked on a target nothing acts on. No ripple.
    public func cancelPreview(pointer: CGPoint = Displays.pointer) {
        guard previewing else { return }
        previewing = false
        previewPoint = nil
        previewRect = nil
        holdUntil = nil
        let home = CGPoint(x: pointer.x + Theme.Buddy.restOffset.width, y: pointer.y + Theme.Buddy.restOffset.height)
        var p = pose
        p.trail = []
        p.tilt = 0
        p.scale = 1
        if Theme.Motion.reduce {
            p.tip = home
            flight = nil
        } else {
            flight = Flight.plan(from: p.tip, to: home, at: Self.now)
        }
        pose = p
        flightRipples = false
    }

    /// Fly the tip to a global point; `then` runs 50 ms after landing (the click).
    public func fly(to target: CGPoint, then: (() -> Void)? = nil) {
        let t = Self.now
        holdUntil = nil
        locked = false  // it leaves the pointer: the way back is a glide
        previewing = false
        previewPoint = nil
        previewRect = nil
        flightRipples = true
        if Theme.Motion.reduce {
            pose.tip = target
            flight = nil
            if let then { landing.append((t + 0.15, then)) }
            return
        }
        flight = Flight.plan(from: pose.tip, to: target, at: t)
        if let then, let f = flight { landing.append((f.startTime + f.duration + 0.05, then)) }
    }

    /// Ink: fly to the start of `points`, then move along them for `duration`
    /// seconds, like a hand holding the pen. Returns when the ink starts
    /// (seconds from now). Reduce Motion: no flight, no trace, 0.
    @discardableResult
    public func trace(_ points: [CGPoint], duration: Double) -> Double {
        guard let first = points.first, !Theme.Motion.reduce else { return 0 }
        fly(to: first)
        let t = Self.now
        let begin = (flight.map { $0.startTime + $0.duration } ?? t) + 0.05
        tracePath = (points, begin, duration)
        holdUntil = begin + duration + 1.5
        return begin - t
    }

    var tracePath: (points: [CGPoint], start: Double, duration: Double)?

    /// Async variant for the executor: returns once the Drop has landed.
    public func flyAndLand(to target: CGPoint) async {
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async { self.fly(to: target) { c.resume() } }
        }
    }

    public func clickRipple(at p: CGPoint) { ripple = (p, Self.now) }

    /// Where the dot rides for a pointer at `p` (global points).
    public static func rest(for p: CGPoint) -> CGPoint {
        CGPoint(x: p.x + Theme.Buddy.restOffset.width, y: p.y + Theme.Buddy.restOffset.height)
    }

    /// The dot shows only while Glide does something: listening, thinking,
    /// working, asking, an answer or result on screen, a flight or a Guide
    /// point. Idle, it is hidden (the chosen design: not there when not needed).
    public func showsDot(at t: Double) -> Bool {
        state != .idle || capsule != nil || flight != nil || tracePath != nil || (holdUntil.map { t < $0 } ?? false)
    }

    /// The drop rides beside the pointer, so a capsule with buttons would run
    /// away from it. While the pointer is near a capsule the user can act on,
    /// the drop (and its capsule) stays put.
    func reachingForCapsule(_ pointer: CGPoint) -> Bool {
        guard let r = pillRect, let c = capsule else { return false }
        if case .done = c { return false }
        return r.insetBy(dx: -Self.reachMargin, dy: -Self.reachMargin).contains(pointer)
    }

    /// How near the capsule (points) the pointer counts as reaching for it.
    static let reachMargin: CGFloat = 64

    // MARK: - Frame step

    public func advance(pointer: CGPoint, now t: Double = BuddyModel.now) {
        let dt = lastAdvance == 0 ? 1.0 / 60 : min(0.05, t - lastAdvance)
        lastAdvance = t
        var p = pose
        p.time = t
        // mic level: 40 ms attack, 180 ms release
        let tau = rawLevel > micLevel ? 0.04 : 0.18
        let lv = micLevel + (rawLevel - micLevel) * (1 - exp(-dt / tau))
        if abs(lv - micLevel) > 0.002 { micLevel = lv }

        if let tr = tracePath, t >= tr.start, flight.map({ $0.finished(at: t) }) ?? true {
            flight = nil  // landed on the pen's start
            let done = t >= tr.start + tr.duration
            p.tip = (done ? tr.points.last : Polyline.point(tr.points, at: (t - tr.start) / max(tr.duration, 0.01))) ?? p.tip
            p.trail = []
            p.tilt = 0
            p.scale = 1
            if done { tracePath = nil }
        } else if let f = flight {
            let pz = f.pose(at: t)
            p.tip = pz.point
            p.tilt = pz.tilt
            p.scale = pz.scale
            p.trail = f.trail(at: t).enumerated().map { TrailDot(id: $0.offset, point: $0.element.0, size: $0.element.1, alpha: $0.element.2) }
            if f.finished(at: t) {
                flight = nil
                p.trail = []
                p.tilt = 0
                p.scale = 1
                if flightRipples { clickRipple(at: f.end) }
            }
        } else if reachingForCapsule(pointer) {
            velocity = .zero  // the pointer is on its way to ✕, Copy or Details: hold still
        } else if followPointer && state != .working && state != .waiting && !(holdUntil.map { t < $0 } ?? false) {
            // Locked to the pointer's tail, every frame: no spring, no lag
            // ("follow it strictly, pixel to pixel"). Coming back from
            // far away (a button it acted on), it glides home first.
            let target = Self.rest(for: pointer)
            if !locked, hypot(target.x - p.tip.x, target.y - p.tip.y) > Theme.Buddy.snapDistance, !Theme.Motion.reduce {
                flight = Flight.plan(from: p.tip, to: target, at: t)
                flightRipples = false
            } else {
                p.tip = target
                locked = true
            }
            velocity = .zero
            p.trail = []
        }
        if flight != nil || tracePath != nil || !followPointer || state == .working || state == .waiting
            || (holdUntil.map { t < $0 } ?? false) || reachingForCapsule(pointer)
        {
            locked = false  // away from the pointer: the way back is a glide
        }
        // landing callbacks
        if !landing.isEmpty {
            let due = landing.filter { $0.0 <= t }
            landing.removeAll { $0.0 <= t }
            due.forEach { $0.1() }
        }
        // idle breathing 2 s after the last state change
        if !Theme.Motion.reduce, flight == nil, t - lastStateChange > 2 {
            p.breath = (1 - cos(2 * .pi * (t - lastStateChange - 2) / Theme.Buddy.breathPeriod)) / 2
        } else {
            p.breath = 0
        }
        // error shake: 3 cycles, 6 pt, 0.4 s
        if let e = errorStart, t - e < 0.4, !Theme.Motion.reduce {
            p.shake = 6 * sin((t - e) / 0.4 * 3 * 2 * .pi) * (1 - (t - e) / 0.4)
        } else {
            p.shake = 0
        }
        if let r = stateReset, t > r { stateReset = nil; set(state: .idle, text: "") }
        if var b = bubble, b.style == .say, pillRect?.contains(pointer) == true {
            b.hold += dt  // the pointer rests on the answer: it waits
            bubble = b
        }
        if let b = bubble, b.expired(at: t) { bubble = nil }
        if let c = confirm, c.remaining(at: t) <= 0 { answerConfirm(false) }  // time-out means no
        if let g = guideUntil, t > g, state != .working, state != .thinking { endGuide() }
        if ink.contains(where: { $0.until < t }) { ink.removeAll { $0.until < t } }
        if let h = holdUntil, t >= h { holdUntil = nil; velocity = .zero }
        if let r = ripple, t - r.time > 0.6 { ripple = nil }
        if let b = burstStart, t - b > 0.7 { burstStart = nil }
        pose = p
    }
}

/// VoiceOver announcements, throttled to one per 1.5 s (high priority skips the throttle).
public final class Announcer {
    public static let shared = Announcer()
    var last: Double = 0
    public func announce(_ text: String, high: Bool = false) {
        let t = CACurrentMediaTime()
        guard high || t - last > 1.5 else { return }
        last = t
        let priority: NSAccessibilityPriorityLevel = high ? .high : .medium
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: priority.rawValue])
    }
}

/// Which element under a target gets the amber outline while Glide asks: a
/// control-sized element that holds the point, never a window, a pane or
/// the whole app (an outline round half the screen says nothing).
public enum TargetOutline {
    static let containers: Set<String> = [
        "", "AXApplication", "AXWindow", "AXSheet", "AXDrawer", "AXGroup", "AXScrollArea", "AXSplitGroup",
        "AXLayoutArea", "AXWebArea", "AXBrowser", "AXList", "AXOutline", "AXTable", "AXUnknown",
    ]
    /// Bigger than this is a pane, not a control (points).
    static let largest = CGSize(width: 480, height: 160)

    public static func fits(_ frame: CGRect, role: String, point: CGPoint) -> Bool {
        guard !containers.contains(role), frame.contains(point) else { return false }
        return frame.width >= 6 && frame.height >= 6 && frame.width <= largest.width && frame.height <= largest.height
    }
}
