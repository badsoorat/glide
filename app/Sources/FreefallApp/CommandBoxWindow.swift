import AppKit
import FreefallClient
import SwiftUI

/// The floating command box window (used when the menu-bar popover cannot
/// show). On macOS 26 the window is clear and its content sits on Liquid
/// Glass, like the popover's system glass; before that, or with Reduce
/// Transparency or Increase Contrast, it keeps the plain surface.
enum CommandBoxWindow {
    static let radius: CGFloat = 22

    static func make(_ view: PopoverView) -> NSPanel {
        let host = NSHostingController(rootView: view.tint(P.accent).modifier(Backdrop()))
        host.sizingOptions = [.preferredContentSize]
        host.view.setFrameSize(host.preferredContentSize)  // placed from its real size, as the popover
        let p = NSPanel(contentViewController: host)
        p.styleMask = [.titled, .closable, .fullSizeContentView]
        p.title = "Glide"
        p.titleVisibility = .hidden
        p.titlebarAppearsTransparent = true
        p.level = .floating
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        p.setAccessibilityLabel("Glide command box")
        if Theme.Glass.live {
            p.isOpaque = false
            p.backgroundColor = .clear
            p.isMovableByWindowBackground = true  // no title bar to drag by
        }
        return p
    }

    struct Backdrop: ViewModifier {
        func body(content: Content) -> some View {
            if #available(macOS 26.0, *), Theme.Glass.live {
                // Behind the content and up under the clear title bar, so the
                // window buttons sit on the glass as they sat on the surface.
                content.background {
                    Color.clear
                        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: CommandBoxWindow.radius, style: .continuous))
                        .ignoresSafeArea()
                }
            } else {
                content.background(P.surface)
            }
        }
    }
}
