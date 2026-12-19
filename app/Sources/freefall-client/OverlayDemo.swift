import AppKit
import FreefallClient
import FreefallCore
import SwiftUI

/// `freefall-client overlay-demo [--state idle|handsfree|listening|thinking|working|waiting|guide|answer|paused|stopped|error|done|all]
///                   [--seconds N] [--sheet] [--theme light|dark] [--frame-file PATH]`
///
/// Draws the real overlay on its own stage, in one window parked off every
/// screen behind every app, so a render never covers what the user is doing
/// (design decision, 2026-12-19). Writes the window id to --frame-file for
/// `screencapture -l`. Injects no input.
enum OverlayDemo {
    static var keep: [AnyObject] = []

    static func run(_ args: Args) {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        if let theme = args.options["theme"] {
            app.appearance = NSAppearance(named: theme == "dark" ? .darkAqua : .aqua)
        }
        let seconds = Double(args.options["seconds"] ?? "8") ?? 8

        if args.flags.contains("sheet") || args.options["state"] == "sheet" {
            let host = NSHostingView(rootView: BuddySheetView())
            let size = host.fittingSize
            let w = window(NSRect(origin: .zero, size: size))
            w.contentView = host
            park(w)
            // The sheet is one window: hand out its id for `screencapture -l`.
            if let path = args.options["frame-file"] { try? String(w.windowNumber).write(toFile: path, atomically: true, encoding: .utf8) }
            finish(after: seconds)
            app.run()
            return
        }

        // Stage: 600 x 360, with the overlay drawn in the same window. The
        // model's global points are the stage's own (top-left 0, 0).
        let size = CGSize(width: 600, height: 360)
        let card = DemoCard()
        let m = BuddyModel()
        m.followPointer = false
        let stage = window(NSRect(origin: .zero, size: size))
        stage.contentView = NSHostingView(rootView: DemoComposite(card: card, model: m, size: size))
        park(stage)
        if let path = args.options["frame-file"] { try? String(stage.windowNumber).write(toFile: path, atomically: true, encoding: .utf8) }
        print("window \(stage.windowNumber)")
        // The overlay controller's 60 Hz step, without its screen-wide windows.
        // The pointer is far away: nothing here follows or reaches for it.
        let away = CGPoint(x: -10_000, y: -10_000)
        let ticker = Timer(timeInterval: 1.0 / 60, repeats: true) { _ in m.advance(pointer: away) }
        RunLoop.main.add(ticker, forMode: .common)
        keep.append(ticker)

        func q(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        let field = q(130, 152), button = q(336, 152), rest = q(300, 280)
        let buttonRect = CGRect(x: 304, y: 139, width: 64, height: 26)  // DemoStageView's Search button
        m.fly(to: rest)

        let state = args.options["state"] ?? "all"
        func at(_ t: Double, _ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: f) }
        var level = Timer()
        level = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { _ in
            m.setMicLevel(0.35 + 0.3 * sin(CACurrentMediaTime() * 7) * sin(CACurrentMediaTime() * 2.3))
        }
        keep.append(level)

        switch state {
        case "idle":
            break
        case "handsfree":
            m.handsFree = true
        case "listening":
            at(0.6) { m.setLabel("Listening"); m.transcript("search for Je") }
        case "thinking":
            at(0.3) { m.setLabel("Listening"); m.transcript("search for Jev") }
            at(0.6) { m.setLabel("Thinking") }
        case "working":
            at(0.4) {
                m.setLabel("Working")
                m.doing(StepWords.doing(.type(text: "Jev")) ?? "")  // as the client words the running line
                m.stepProgress = .init(index: 2, total: 4)  // as a saved routine's replay reports it
                m.fly(to: field)
            }
            at(1.6) { card.query = "Jev"; m.fly(to: button) }
            at(2.3) { m.fly(to: field) }
            at(3.0) { m.fly(to: button) }
        case "waiting":
            at(0.2) { m.setLabel("Working", detail: "Press Search"); m.preview(to: button); card.query = "Jev" }
            at(0.4) { m.outlineTarget(buttonRect, at: button) }  // as the app's control lookup reports it
            at(1.4) { m.requestConfirm(id: "demo", summary: "Press Search", countdown: 30) }
        case "guide":
            at(0.2) { m.setLabel("Working"); m.point(to: field); m.guideStep("Type the name") }
            at(1.2) { card.query = "Jev"; m.point(to: button); m.guideStep("Press Search") }
        case "answer":
            at(0.1) { m.fly(to: q(250, 200)); card.query = "Jev"; card.result = "Jev Lindqvist" }
            at(0.5) { m.say("Found one result: Jev Lindqvist.") }
        case "paused":
            at(0.6) { m.setLabel("Paused") }
        case "stopped":
            at(0.3) { m.setLabel("Working", detail: "Typing in Search") }
            at(0.6) { m.set(state: .paused, text: "Stopped") }
        case "error":
            m.onDetails = {}
            m.fly(to: q(150, 300))
            at(0.6) { m.showError("Can't find the Search button") }
        case "done":
            at(0.0) { m.setLabel("Working", detail: "Pressing Search") }
            at(0.2) { m.fly(to: button); card.query = "Jev" }
            at(1.3) { card.result = "Results for Jev"; m.set(state: .done) }
        default:  // the whole sequence
            at(0.3) { m.setLabel("Listening"); m.transcript("search for Jev") }
            at(2.0) { m.setLabel("Thinking") }
            at(3.0) { m.setLabel("Working", detail: "Typing in Search"); m.fly(to: field) }
            at(4.4) { card.query = "Jev"; m.fly(to: button) }
            at(5.6) { m.requestConfirm(id: "demo", summary: "Press Search", countdown: 3) }
            m.onConfirm = { _, ok in
                if ok {
                    card.result = "Results for Jev"
                    m.set(state: .done)
                    m.say("Found Jev. One result.")
                }
            }
            at(9.5) { m.answerConfirm(true) }
        }
        finish(after: seconds)
        app.run()
    }

    static func window(_ rect: NSRect) -> NSPanel {
        let w = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        w.isOpaque = true
        w.hasShadow = false
        w.collectionBehavior = [.canJoinAllSpaces]
        return w
    }

    /// Off every screen but a 40 pt sliver at the right edge (a window fully
    /// off screen cannot be captured), behind every app.
    static func park(_ w: NSWindow) {
        w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
        let maxX = NSScreen.screens.map(\.frame.maxX).max() ?? 4000
        w.setFrameOrigin(NSPoint(x: maxX - 40, y: 200))
        w.orderFrontRegardless()
        keep.append(w)
    }

    static func finish(after s: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + s) { exit(0) }
    }
}
