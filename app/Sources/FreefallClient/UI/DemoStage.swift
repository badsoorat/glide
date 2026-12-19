import AppKit
import SwiftUI

/// A self-contained backdrop for overlay demos and screenshots: an Altitude
/// sky with a small search card, so captures never include the user's own
/// windows. Used by `freefall-client overlay-demo` and the app's onboarding preview.
public struct DemoStageView: View {
    @ObservedObject var card: DemoCard
    public init(card: DemoCard) { self.card = card }

    public var body: some View {
        ZStack {
            Theme.Gradient.altitude
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    Circle().fill(Color(nsColor: NSColor(hex: 0xFF5F57))).frame(width: 11, height: 11)
                    Circle().fill(Color(nsColor: NSColor(hex: 0xFEBC2E))).frame(width: 11, height: 11)
                    Circle().fill(Color(nsColor: NSColor(hex: 0x28C840))).frame(width: 11, height: 11)
                    Spacer()
                }
                Text("Directory").font(Theme.Typography.title).foregroundStyle(Color(nsColor: NSColor(hex: 0x15171C)))
                HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(.gray)
                        Text(card.query.isEmpty ? "Search" : card.query)
                            .font(Theme.Typography.body)
                            .foregroundStyle(card.query.isEmpty ? Color.gray : Color(nsColor: NSColor(hex: 0x15171C)))
                        Spacer()
                    }
                    .padding(.horizontal, 8)
                    .frame(width: 220, height: 26)
                    .background(RoundedRectangle(cornerRadius: 7).fill(.white))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(card.query.isEmpty ? Color.black.opacity(0.12) : Color.black.opacity(0.35), lineWidth: card.query.isEmpty ? 0.5 : 1.5))
                    Text("Search").font(Theme.Typography.headline).foregroundStyle(Color(nsColor: NSColor(hex: 0x15171C)))
                        .padding(.horizontal, 10).frame(height: 26)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Color(nsColor: NSColor(hex: 0xF2F3F5))))
                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.black.opacity(0.12), lineWidth: 0.5))
                }
                Text(card.result).font(Theme.Typography.mono).foregroundStyle(Color(nsColor: NSColor(hex: 0x5A606C)))
                Spacer()
            }
            .padding(16)
            .frame(width: 360, height: 190)
            .background(
                RoundedRectangle(cornerRadius: 12).fill(.white)
                    .shadow(color: Color(white: 0, opacity: 0.18), radius: 20, y: 12)
            )
            .environment(\.colorScheme, .light)
            .offset(x: -60, y: -20)
        }
    }
}

public final class DemoCard: ObservableObject {
    @Published public var query = ""
    @Published public var result = "No search yet"
    public init() {}
}

/// Every buddy state side by side, with its capsule, like the design strip.
public struct BuddySheetView: View {
    public init() {}
    struct Tile {
        var state: BuddyState
        var title: String
        var note: String
        var capsule: BuddyModel.Capsule?
        var handsFree = false
        var stopped = false
    }
    let tiles: [Tile] = [
        Tile(state: .idle, title: "Idle", note: "Hidden on screen; shown here for size", capsule: nil),
        Tile(state: .idle, title: "Hands-free on", note: "Hidden until it hears the name", capsule: nil, handsFree: true),
        Tile(state: .listening, title: "Listening", note: "What it hears, live", capsule: .listening(words: "search for Je")),
        Tile(state: .thinking, title: "Thinking", note: "What it heard stays in view", capsule: .thinking(heard: "search for Jev")),
        Tile(state: .working, title: "Working", note: "The step it is on", capsule: .working(step: "Typing \u{201C}Jev\u{201D}", progress: nil)),
        Tile(state: .idle, title: "Answer", note: "Copy it, or close it", capsule: .answer(BuddyModel.Bubble(text: "Found one result: Jev Lindqvist.", style: .say, start: 0))),
        Tile(state: .paused, title: "Stopped", note: "Grey and still", capsule: .stopped("Stopped"), stopped: true),
        Tile(state: .error, title: "Error", note: "Plain words, Details", capsule: .error("Can't find the Search button")),
        Tile(state: .done, title: "Done", note: "Green, then it fades", capsule: .done("Done", took: 8)),
    ]

    public var body: some View {
        TimelineView(.animation) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            VStack(alignment: .leading, spacing: 12) {
                ForEach(0..<3, id: \.self) { r in
                    HStack(spacing: 12) {
                        ForEach(0..<3, id: \.self) { c in tile(tiles[r * 3 + c], t: t) }
                    }
                }
            }
            .padding(16)
            .background(Theme.Palette.surfaceSunken)
        }
    }

    /// An answer always fully typed and shown, whatever the clock says.
    static func live(_ c: BuddyModel.Capsule, at t: Double) -> BuddyModel.Capsule {
        guard case .answer(var b) = c else { return c }
        b.start = t - 2
        return .answer(b)
    }

    func tile(_ s: Tile, t: Double) -> some View {
        VStack(spacing: 0) {
            ZStack {
                Theme.Palette.surfaceSunken
                HStack(alignment: .center, spacing: 6) {
                    BuddyView(state: s.state, micLevel: 0.45 + 0.35 * sin(t * 5), time: t, breath: 0,
                              handsFree: s.handsFree, stopped: s.stopped)
                        .frame(width: 28, height: 28)
                    if let c = s.capsule {
                        BuddyCapsule(content: Self.live(c, at: t), time: t, micLevel: 0.45 + 0.35 * sin(t * 5),
                                     onDetails: {})
                    }
                }
            }
            .frame(height: 130)
            VStack(alignment: .leading, spacing: 3) {
                Text(s.title).font(Theme.Typography.headline).foregroundStyle(Theme.Palette.text)
                Text(s.note).font(Theme.Typography.callout).foregroundStyle(Theme.Palette.text2)
            }
            .frame(maxWidth: .infinity, minHeight: 40, maxHeight: 40, alignment: .topLeading)
            .padding(10)
        }
        .frame(width: 400)
        .background(Theme.Palette.surface)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).stroke(Theme.Palette.line, lineWidth: 0.5))
    }
}

/// The demo stage with the real overlay drawn on it, in one view, for
/// hidden renders (`freefall-client overlay-demo`). The overlay's global
/// points are the stage's own: (0, 0) is its top-left corner.
public struct DemoComposite: View {
    @ObservedObject var card: DemoCard
    let model: BuddyModel
    let size: CGSize

    public init(card: DemoCard, model: BuddyModel, size: CGSize) {
        self.card = card
        self.model = model
        self.size = size
    }

    public var body: some View {
        ZStack(alignment: .topLeading) {
            DemoStageView(card: card)
            OverlayRootView(model: model, origin: .zero, size: size)
        }
        .frame(width: size.width, height: size.height)
    }
}
