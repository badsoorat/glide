import AppKit
import FreefallClient
import FreefallCore

// Where every command lives (design/glide-ux-redesign-2026-12-18.md, Apple HIG "The menu bar"):
//   - the menu bar, shown while Glide is in front with its Dock icon on: Glide, File, Edit,
//     Task, Window, Help, in Apple's order with Apple's names and shortcuts;
//   - the Glide menu (the ⋯ button in the command box, and a right-click on the menu-bar
//     icon), which repeats the everyday commands so nothing is reachable by right-click only;
//   - the Dock menu (right-click on the Dock icon).
// Without the Dock icon there is no visible menu bar, but its key equivalents still work.

extension AppDelegate: NSMenuItemValidation {
    static let helpURL = URL(string: "https://github.com/badsoorat/glide#readme")!
    static let releasesURL = URL(string: "https://github.com/badsoorat/glide/releases")!

    func installMenu() {
        let main = NSMenu()

        let app = NSMenu(title: "Glide")
        app.addItem(item("About Glide", #selector(showAbout)))
        updateItem.target = updates
        updateItem.action = #selector(UpdateController.menuAction)
        app.addItem(updateItem)
        app.addItem(.separator())
        app.addItem(item("Settings…", #selector(openSettingsWindow), ","))
        app.addItem(.separator())
        let services = NSMenuItem(title: "Services", action: nil, keyEquivalent: "")
        services.submenu = NSMenu(title: "Services")
        NSApp.servicesMenu = services.submenu
        app.addItem(services)
        app.addItem(.separator())
        app.addItem(withTitle: "Hide Glide", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let others = app.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        others.keyEquivalentModifierMask = [.command, .option]
        app.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Quit Glide", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        add(app, to: main)

        let file = NSMenu(title: "File")
        file.addItem(item("New Task…", #selector(newTask), "n"))
        file.addItem(.separator())
        file.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        add(file, to: main)

        // The editing shortcuts also make Cmd+V and Cmd+C work in Glide's text fields.
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        add(edit, to: main)

        let task = NSMenu(title: "Task")
        addTaskItems(to: task, shortcuts: true)
        add(task, to: main)

        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        window.addItem(.separator())
        window.addItem(item("History", #selector(showHistory), "y"))
        window.addItem(.separator())
        window.addItem(withTitle: "Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        NSApp.windowsMenu = window
        add(window, to: main)

        let help = NSMenu(title: "Help")
        help.addItem(item("Glide Help", #selector(openHelp), "?"))
        help.addItem(.separator())
        help.addItem(item("Run Setup Again…", #selector(runSetupAgain)))
        help.addItem(item("Copy a Report", #selector(copyReport)))
        help.addItem(item("Release Notes", #selector(openReleaseNotes)))
        NSApp.helpMenu = help
        add(help, to: main)

        NSApp.mainMenu = main
    }

    /// Talk, Hands-Free Listening, Wake Word…, Mode ▸ and Stop Everything: the Task menu, and the
    /// top of the Glide menu. Key equivalents only in the menu bar, where they are unique.
    func addTaskItems(to m: NSMenu, shortcuts: Bool) {
        m.addItem(item("Start Talking", #selector(toggleTalking)))
        m.addItem(item("Hands-Free Listening", #selector(toggleHandsFree), shortcuts ? "l" : ""))
        m.addItem(item("Wake Word…", #selector(openWakeWord)))
        m.addItem(.separator())
        let mode = NSMenuItem(title: "Mode", action: nil, keyEquivalent: "")
        let modes = NSMenu(title: "Mode")
        for (i, md) in InputMode.allCases.enumerated() {
            let it = item(md.title, #selector(pickMode(_:)))
            it.tag = i
            modes.addItem(it)
        }
        mode.submenu = modes
        m.addItem(mode)
        m.addItem(.separator())
        m.addItem(item("Stop Everything", #selector(stopEverything), shortcuts ? "." : ""))
    }

    /// The ⋯ button in the command box and a right-click on the menu-bar icon.
    func glideMenu() -> NSMenu {
        let m = NSMenu(title: "Glide")
        m.addItem(item("New Task…", #selector(newTask)))
        addTaskItems(to: m, shortcuts: false)
        m.addItem(.separator())
        m.addItem(item("History", #selector(showHistory)))
        m.addItem(item("Settings…", #selector(openSettingsWindow), ","))
        m.addItem(.separator())
        m.addItem(item("About Glide", #selector(showAbout)))
        if let u = updates {
            let check = NSMenuItem(title: u.menuTitle, action: #selector(UpdateController.menuAction), keyEquivalent: "")
            check.target = u
            check.isEnabled = u.menuEnabled
            m.addItem(check)
            if let old = u.installer.rollbackVersion {
                let back = NSMenuItem(title: "Go Back to Glide \(old)…", action: #selector(UpdateController.rollbackAction),
                                      keyEquivalent: "")
                back.target = u
                m.addItem(back)
            }
        }
        m.addItem(item("Glide Help", #selector(openHelp)))
        m.addItem(.separator())
        m.addItem(withTitle: "Quit Glide", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return m
    }

    /// Right-click on the Dock icon: the commands useful while Glide is not in front.
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let m = NSMenu()
        m.addItem(item("New Task…", #selector(newTask)))
        m.addItem(item("Hands-Free Listening", #selector(toggleHandsFree)))
        m.addItem(item("Stop Everything", #selector(stopEverything)))
        m.addItem(.separator())
        m.addItem(item("History", #selector(showHistory)))
        m.addItem(item("Settings…", #selector(openSettingsWindow)))
        return m
    }

    /// Shows the Glide menu where the pointer is (the ⋯ button sits under it).
    func popUpGlideMenu() {
        glideMenu().popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    // MARK: Actions

    @objc func newTask() { openCommandBox() }
    @objc func showHistory() { show("history") }
    @objc func openSettingsWindow() { showSettings(nil) }
    @objc func openWakeWord() { showSettings(.voice) }
    @objc func runSetupAgain() { rerunOnboarding() }
    @objc func stopEverything() { state.stop() }
    @objc func openHelp() { NSWorkspace.shared.open(Self.helpURL) }
    @objc func openReleaseNotes() { NSWorkspace.shared.open(Self.releasesURL) }
    @objc func copyReport() { _ = state.pasteboard.write(state.diagnosticReport()) }

    @objc func toggleTalking() {
        if state.listening { state.stopListening() } else { state.startListening() }
    }

    @objc func toggleHandsFree() { state.setLive(!state.live) }

    @objc func pickMode(_ sender: NSMenuItem) {
        let all = InputMode.allCases
        guard all.indices.contains(sender.tag) else { return }
        state.mode = all[sender.tag]
    }

    /// The standard About window: name, version, icon, and the license credits.
    @objc func showAbout() {
        popover.performClose(nil)
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "Glide",
            .applicationVersion: Glide.version,
            .version: "",
            .credits: NSAttributedString(string: AppDelegate.credits, attributes: [
                .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
                .foregroundColor: NSColor.secondaryLabelColor,
            ]),
        ])
    }

    /// Required by the MIT License of the project Glide is built on.
    static let credits = "Glide is built on Freefall, open-source software under the MIT License. "
        + "Copyright (c) 2026 Freefall contributors. Glide's changes: Copyright (c) 2026 badsoorat, "
        + "under the same MIT License. The full license ships inside the app (Contents/Resources/LICENSE.txt)."

    // MARK: State in the menus (checkmarks, titles, what is available)

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(toggleTalking):
            menuItem.title = state.listening ? "Stop Talking" : "Start Talking"
        case #selector(toggleHandsFree):
            let handsFree = LiveProviders.isHandsFree(LiveProviders.forApp(state.liveProvider))
            menuItem.title = handsFree ? "Hands-Free Listening" : "Live Mode"
            menuItem.state = state.live ? .on : .off
        case #selector(openWakeWord):
            menuItem.title = "Wake Word: \u{201C}\(state.wakeName)\u{201D}…"
        case #selector(pickMode(_:)):
            let all = InputMode.allCases
            guard all.indices.contains(menuItem.tag) else { return false }
            let md = all[menuItem.tag]
            menuItem.state = state.mode == md ? .on : .off
            return md != .drive || state.driveConsent
        default: break
        }
        return true
    }

    // MARK: Building blocks

    private func item(_ title: String, _ action: Selector, _ key: String = "") -> NSMenuItem {
        let it = NSMenuItem(title: title, action: action, keyEquivalent: key)
        it.target = self
        return it
    }

    private func add(_ menu: NSMenu, to main: NSMenu) {
        let it = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
        it.submenu = menu
        main.addItem(it)
    }
}
