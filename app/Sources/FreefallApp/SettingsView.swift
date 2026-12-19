import FreefallClient
import FreefallCore
import SwiftUI

/// Settings' panes, in toolbar order (design/glide-ux-redesign-2026-12-18.md).
enum SettingsPane: String, CaseIterable {
    case general, voice, models, onScreen = "on-screen", safety, privacy, shortcuts

    var title: String {
        switch self {
        case .general: return "General"
        case .voice: return "Voice"
        case .models: return "Models"
        case .onScreen: return "On Screen"
        case .safety: return "Safety"
        case .privacy: return "Privacy"
        case .shortcuts: return "Shortcuts"
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .voice: return "waveform"
        case .models: return "cpu"
        case .onScreen: return "cursorarrow.rays"
        case .safety: return "checkmark.shield"
        case .privacy: return "hand.raised"
        case .shortcuts: return "command"
        }
    }
}

/// The Settings window as the Mac expects it (Apple HIG, Settings): a toolbar of panes
/// with the open one marked, titled for its pane, minimize and zoom dimmed, Cmd+W closes
/// it, and it reopens on the pane used last.
final class SettingsWindowController: NSWindowController {
    static let lastPaneKey = "settingsPane"
    let tabs = SettingsTabs()

    init(state: AppState) {
        tabs.tabStyle = .toolbar
        for pane in SettingsPane.allCases {
            let host = NSHostingController(rootView: SettingsView(state: state, pane: pane).tint(P.accent))
            host.sizingOptions = [.preferredContentSize]
            host.title = pane.title
            let item = NSTabViewItem(viewController: host)
            item.label = pane.title
            item.image = NSImage(systemSymbolName: pane.symbol, accessibilityDescription: nil)
            item.identifier = pane.rawValue
            tabs.addTabViewItem(item)
        }
        let saved = SettingsPane(rawValue: AppState.store.string(forKey: Self.lastPaneKey) ?? "") ?? .general
        tabs.selectedTabViewItemIndex = SettingsPane.allCases.firstIndex(of: saved) ?? 0
        let w = NSWindow(contentViewController: tabs)
        w.styleMask = [.titled, .closable]
        w.toolbarStyle = .preference
        w.isReleasedWhenClosed = false
        w.setFrameAutosaveName("Settings")
        if !w.setFrameUsingName("Settings") { w.center() }
        super.init(window: w)
        tabs.selected = { i in
            AppState.store.set(SettingsPane.allCases[i].rawValue, forKey: Self.lastPaneKey)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    func select(_ pane: SettingsPane) {
        tabs.selectedTabViewItemIndex = SettingsPane.allCases.firstIndex(of: pane) ?? 0
    }
}

final class SettingsTabs: NSTabViewController {
    var selected: (Int) -> Void = { _ in }
    override func tabView(_ tabView: NSTabView, didSelect item: NSTabViewItem?) {
        super.tabView(tabView, didSelect: item)
        selected(selectedTabViewItemIndex)
    }
}

/// One Settings pane: a grouped form. Each setting appears in one pane only.
struct SettingsView: View {
    @ObservedObject var state: AppState
    var pane: SettingsPane = .general
    @StateObject var mic = MicrophonePermission()
    @StateObject var appNotes = AppNotesModel()
    @ViewState var noteApp = ""
    @ViewState var noteText = ""
    /// The app whose notes Remove is about to delete (asks first).
    @ViewState var removeNotesApp: String?

    var body: some View {
        Group {
            switch pane {
            case .general: general
            case .voice: voice
            case .models: models
            case .onScreen: onScreen
            case .safety: safety
            case .privacy: privacy
            case .shortcuts: shortcuts
            }
        }
        .formStyle(.grouped)
        .toggleStyle(AccentSwitch())
        .tint(P.accent)
        .frame(width: 640, height: 540)
    }

    /// macOS 26 lists every app's menu-bar icon in System Settings > Menu Bar.
    static let menuBarSettings = URL(string: "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension")!

    /// General, as the approved mock: labels left, controls right, one
    /// footnote per group (design/glide-ui-rebuild-2026-12-19).
    var general: some View {
        Form {
            Section {
                Toggle("In the Dock", isOn: $state.showInDock)
                    .disabled(!state.showInMenuBar)
                    .help("Gives Glide a menu bar with Settings, Help and every command while it is in front.")
                Toggle("In the menu bar", isOn: $state.showInMenuBar)
                    .disabled(!state.showInDock)
                if state.menuBarIconHidden {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(P.waiting)
                        Text("macOS is hiding Glide's menu-bar icon.").foregroundStyle(P.text2)
                        Spacer(minLength: 0)
                        Button("Open Menu Bar Settings…") { NSWorkspace.shared.open(Self.menuBarSettings) }
                    }
                }
            } header: { FormHeader("Show Glide") } footer: {
                FormFooter("One of the two always stays on. Opening Glide from Spotlight or Finder also shows it.")
            }
            Section {
                startupToggle
                Toggle("Check for updates daily", isOn: $state.updateDaily)
                LabeledContent("Glide \(Glide.version)") {
                    Button("Check Now") { state.openUpdate() }
                }
            } header: { FormHeader("Startup and updates") } footer: {
                FormFooter((launchNote.map { "\($0) " } ?? "") + "Glide only tells you about an update. Nothing downloads without your OK.")
            }
            .onAppear {
                launchAtLogin = state.loginItem.isOn
                launchNote = state.loginItem.note
            }
            Section {
                LabeledContent("Default mode") {
                    Picker("Default mode", selection: $state.mode) {
                        ForEach(InputMode.allCases, id: \.self) { m in
                            Text(m.title).tag(m).disabled(m == .drive && !state.driveConsent)
                        }
                    }
                    .labelsHidden().fixedSize()
                }
                LabeledContent("Speed") {
                    HStack {
                        Text("Careful").font(.caption).foregroundStyle(.secondary)
                        Slider(value: $state.speed, in: 0...1, step: 0.5).frame(width: 150)
                            .accessibilityLabel("Speed")
                        Text("Fast").font(.caption).foregroundStyle(.secondary)
                    }
                }
            } header: { FormHeader("Tasks") } footer: {
                FormFooter("\(state.mode.note) Careful waits for the screen to settle after every step.")
            }
            Section {
                LabeledContent("First-run setup") {
                    Button("Run Setup Again…") { state.runOnboarding() }
                        .accessibilityHint("Opens the first-run setup from the start. Your settings and consent stay.")
                }
            } header: { FormHeader("Setup") }
        }
    }

    var onScreen: some View {
        Form {
            Section(header: FormHeader("Buddy")) {
                Toggle("Show the buddy", isOn: $state.showBuddy)
                Toggle("Follow my cursor when idle", isOn: $state.followCursor)
                Picker("Pointer speed", selection: $state.cursorSpeed) {
                    Text("Slow").tag(Theme.Buddy.Speed.slow)
                    Text("Normal").tag(Theme.Buddy.Speed.normal)
                    Text("Fast").tag(Theme.Buddy.Speed.fast)
                }
                .pickerStyle(.segmented)
            }
            Section(header: FormHeader("Drawing on screen")) {
                Toggle(isOn: $state.drawingOn) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Let Glide draw on my screen")
                        Text("Boxes, arrows, numbered steps, notes and written answers. Esc clears them; click one to dismiss it.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Toggle(isOn: $state.drawingsVisible) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Let the model see its drawings")
                        Text("On: the drawings are in the screenshots, so the model can check where it drew. Private mode never includes them.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    var safetySection: some View {
        Section(header: FormHeader("Safety")) {
            Toggle(isOn: $state.confirmRisky) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ask before sending, deleting, paying or entering a password")
                    Text("Off: Glide asks only before quitting an app or closing a window or tab.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Stepper(value: $state.countdown, in: 1...10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack { Text("Countdown"); Spacer(); Text("\(state.countdown) s").font(T.mono.monospacedDigit()).foregroundStyle(P.text2) }
                    Text("How long a confirmation waits. If you don't choose Now, Glide does not do it.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Toggle(isOn: $state.driveConsent) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Allow Drive mode")
                    Text("Drive uses your real mouse and keyboard. Press Esc twice to stop.").font(.caption).foregroundStyle(.secondary)
                }
            }
            LabeledContent("Stop") { Text("Esc twice, always on").foregroundStyle(P.text2) }
            VStack(alignment: .leading, spacing: 4) {
                Picker("Pointer tolerance", selection: $state.pointerTolerance) {
                    ForEach(PointerTolerance.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Text(state.pointerTolerance.note + " Used in Drive and Dry-run.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    var brainSection: some View {
        Section(header: FormHeader("Brain")) {
            LabeledContent("Brain") {
                HStack(spacing: 8) {
                    statusDot
                    TextField("", text: $state.brainURL).font(T.mono).textFieldStyle(.roundedBorder).frame(width: 230)
                    if case .unreachable = state.status { Button("Retry") { state.connect() } }
                }
            }
            if let note = state.brainNote {
                Text(note).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
            Toggle(isOn: $state.autoStartBrain) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Start the brain automatically")
                    Text("When nothing answers at a local brain URL, Glide starts one with your model and keys.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            LabeledContent("Provider and model") {
                HStack {
                    Picker("", selection: Binding(get: { state.provider }, set: { name in
                        state.provider = name
                        state.model = ModelChoice.preselectedModel(provider: name)
                        state.brainSettingsChanged()
                    })) {
                        ForEach(BrainLaunch.providers, id: \.name) { Text($0.name).tag($0.name) }
                    }.labelsHidden().frame(width: 110)
                    TextField("", text: $state.model).font(T.mono).textFieldStyle(.roundedBorder).frame(width: 130)
                        .onSubmit { state.brainSettingsChanged() }
                }
            }
            ModelPicksNote(provider: state.provider, model: state.model)
            ChatGPTPlanRow(state: state)
        }
    }

    var statusDot: some View {
        let (text, color): (String, Color) = {
            switch state.status {
            case .connected: return ("Connected", P.success)
            case .connecting: return ("Connecting", P.waiting)
            case .unreachable: return ("Not reachable", P.danger)
            case .off: return ("Not connected", P.text3)
            }
        }()
        return HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text).font(T.caption).foregroundStyle(P.text2)
        }
    }

    @ViewState var keyDraft = KeychainDraft()
    @ViewState var keyAccount = "OPENAI_API_KEY"

    var models: some View {
        Form {
            brainSection
            Section(header: FormHeader("API keys")) {
                Picker("Key", selection: $keyAccount) {
                    ForEach(BrainLaunch.keyAccounts, id: \.self) { Text($0).font(T.mono) }
                }
                .onChange(of: keyAccount) { _, _ in
                    keyDraft = KeychainDraft()
                }
                if KeychainStore.has(account: keyAccount) && !keyDraft.replacing {
                    LabeledContent("Saved in Keychain") {
                        Button("Replace") { keyDraft.beginReplacement() }
                    }
                } else {
                    HStack {
                        SecureField("Paste the key", text: $keyDraft.value)
                        Button("Save") {
                            if keyDraft.save(using: { KeychainStore.save($0, account: keyAccount) }) {
                                state.keySaved(account: keyAccount)
                            }
                        }.disabled(!keyDraft.canSave)
                    }
                }
                if keyDraft.saveFailed { Text("Could not save to Keychain. Try again.").foregroundStyle(.red) }
                Text("Keys stay in your login Keychain. Glide hands the selected model's key (and the OpenAI key, for voice) only to the brain it starts on this Mac, as that process's environment: never over the network, never to files or logs. Saving a key or changing the model restarts that brain. A brain you start yourself, or a remote one, uses its own environment.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    var safety: some View { Form { safetySection } }

    var privacy: some View {
        Form {
            Section(header: FormHeader("What leaves your Mac")) {
                Picker("Share", selection: $state.captureMode) {
                    Text("Whole screen").tag(CaptureMode.screen)
                    Text("Private mode: one app").tag(CaptureMode.app)
                }
                if state.captureMode == .app {
                    Picker("App to share", selection: $state.privateApp) {
                        Text("Pick an app").tag("")
                        ForEach(Self.appChoices(state.privateApp), id: \.self) { Text($0).tag($0) }
                    }
                }
                Text(state.sendingText + ".").font(.caption).foregroundStyle(.secondary)
                Text(state.captureMode == .screen
                     ? "Every window on the display you are using streams to the model while Glide runs, plus your voice and the text of the app you are using."
                     : "Only that app's windows are sent; everything else is blacked out, and Glide reads and acts in that app only.")
                    .font(.caption).foregroundStyle(.secondary)
                if state.companion.memoryEnabled {
                    Text(state.shownRecipients.isEmpty ? Disclosure.memoryLocal : Disclosure.memorySent)
                        .font(.caption).foregroundStyle(.secondary)
                }
                if appNotes.answer.enabled, !appNotes.answer.apps.isEmpty {
                    Text(Disclosure.appNotesLine(recipient: state.notesRecipient))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section(header: FormHeader("What the model sees")) {
                Toggle("Let the model see Glide", isOn: $state.letModelSeeFreefall)
                Text("Off: the buddy, pills and popover are hidden from screen capture.").font(.caption).foregroundStyle(.secondary)
            }
            memorySection
            appNotesSection
            Section(header: FormHeader("Permissions")) {
                let granted = state.currentPermissions()
                permissionRow("Screen Recording", granted.screenRecordingWorks) {
                    PermissionsModel.open("Privacy_ScreenCapture")
                }
                permissionRow(ControlPermission.name(), granted.accessibility) {
                    PermissionsModel.open("Privacy_Accessibility")
                }
                if let note = ControlPermission.note() {
                    Text(note).font(.caption).foregroundStyle(.secondary)
                }
                if let stale = InputReadiness.staleGrantNote(granted) {
                    Text(stale).font(.caption).foregroundStyle(.secondary)
                }
                permissionRow("Microphone", mic.status == .authorized,
                              button: mic.status == .notDetermined ? "Allow" : "Open") {
                    Task { await mic.resolve { PermissionsModel.open("Privacy_Microphone") } }
                }
                .disabled(mic.requesting)
                .onAppear { mic.refresh() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    mic.refresh()
                }
            }
        }
    }

    /// Running apps for the Private mode picker, keeping the saved one listed.
    static func appChoices(_ saved: String) -> [String] {
        var apps = AppState.shareableApps()
        if !saved.isEmpty, !apps.contains(saved) { apps.insert(saved, at: 0) }
        return apps
    }

    func permissionRow(_ name: String, _ ok: Bool, button: String = "Open", action: @escaping () -> Void) -> some View {
        LabeledContent(name) {
            HStack {
                Image(systemName: ok ? "checkmark.circle.fill" : "circle").foregroundStyle(ok ? P.success : P.text3)
                Button(button, action: action)
            }
        }
    }

    var shortcuts: some View {
        Form {
            Section(header: FormHeader("Keys")) {
                LabeledContent("Push to talk (hold)") {
                    ShortcutRecorder(current: state.companion.talk, others: [state.companion.stop, state.companion.open],
                                     clearable: false) { s in
                        if let s { state.companion.talk = s }
                    }
                }
                LabeledContent("Open the command box") {
                    ShortcutRecorder(current: state.companion.open, others: [state.companion.talk, state.companion.stop],
                                     clearable: true) { s in
                        state.companion.open = s
                    }
                }
                if let note = state.openShortcutNote { Text(note).font(T.callout).foregroundStyle(P.danger) }
                LabeledContent("Stop everything") { Keycap(text: "Esc Esc") }
                LabeledContent("Also stop with") {
                    ShortcutRecorder(current: state.companion.stop, others: [state.companion.talk, state.companion.open],
                                     clearable: true) { s in
                        state.companion.stop = s
                    }
                }
                LabeledContent("Confirm / cancel") { HStack { Keycap(text: "Return"); Keycap(text: "Esc") } }
                if let note = state.shortcutNote { Text(note).font(T.callout).foregroundStyle(P.danger) }
                Text("Esc twice always stops everything and cannot be changed. Shortcuts macOS already uses (Spotlight, screenshots, app switching and others) are refused.")
                    .font(.caption).foregroundStyle(.secondary)
                if state.companion.talk != .defaultTalk {
                    Button("Restore ⌃Space") { state.companion.talk = .defaultTalk }.buttonStyle(LinkButton())
                }
            }
        }
    }

    @ViewState var microphoneList: [AudioInputDevice] = []

    var handsFreeOn: Bool { LiveProviders.isHandsFree(LiveProviders.forApp(state.liveProvider)) }

    var voice: some View {
        Form {
            Section(header: FormHeader("Hands-free")) {
                Toggle(isOn: Binding(get: { state.live }, set: { state.setLive($0) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(handsFreeOn ? "Listen for the wake word" : "Live mode")
                        Text("Also in the Task menu (\u{2318}L) and the command box.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                LabeledContent("Wake word") {
                    WakeWordField(state: state).labelsHidden().textFieldStyle(.roundedBorder).frame(width: 180)
                }
                .disabled(!handsFreeOn)
                Picker("Always-on listening", selection: Binding(get: { LiveProviders.forApp(state.liveProvider) },
                                                                  set: { state.endLive(notify: true); state.liveProvider = $0 })) {
                    Text("Hands-free on this Mac (free)").tag(LiveProviders.handsFree)
                    Text("Gemini Live (paid, cloud)").tag(LiveProviders.cloud)
                }
                Text(handsFreeOn
                     ? "Start a sentence with \u{201C}\(state.wakeName)\u{201D}: \u{201C}\(state.wakeName), open Safari.\u{201D} Speech is turned into text on this Mac by the model in Speech recognition; anything that does not start with \u{201C}\(state.wakeName)\u{201D} is dropped there and never sent. Say \u{201C}\(state.wakeName), stop\u{201D} to stop. A name you rarely say, with two or more syllables, works best."
                     : "Gemini Live streams your voice and the screen to Google while it is on, and Google bills it per minute with your Gemini key. The wake word is for hands-free only.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            SpeechRecognitionSection(state: state)
            Section(header: FormHeader("Language")) {
                Picker("Language", selection: Binding(get: { state.voiceLanguage }, set: { code in
                    state.voiceLanguage = code
                    state.brainSettingsChanged()
                })) {
                    ForEach(BrainLaunch.Voice.languages, id: \.code) { Text($0.name).tag($0.code) }
                }
                Text("The language you speak. It goes to speech to text and tells the model how to read your request.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section(header: FormHeader("Microphone")) {
                Picker("Microphone", selection: Binding(get: { state.companion.microphoneUID ?? "" },
                                                        set: { state.companion.microphoneUID = $0.isEmpty ? nil : $0 })) {
                    Text("System default").tag("")
                    ForEach(microphoneList) { Text($0.name).tag($0.uid) }
                    if let uid = state.companion.microphoneUID, MicrophoneChoice.resolve(uid: uid, in: microphoneList) == nil {
                        Text("Not connected (system default)").tag(uid)
                    }
                }
                Text("It opens while you hold the talk keys, and stays open while hands-free is on. An unplugged microphone falls back to the system default. Permission: Settings > Privacy.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section(header: FormHeader("Spoken replies")) {
                Toggle(isOn: $state.voiceOn) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Speak replies")
                        Text("Off by default. Answers are always written on screen; this reads them out loud too.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Picker("Voice engine", selection: $state.voiceEngine) {
                    Text("On this Mac").tag(SpeechSettings.Engine.system)
                    Text("OpenAI (cloud)").tag(SpeechSettings.Engine.openai)
                }
                .disabled(!state.voiceOn)
                .onChange(of: state.voiceEngine) { _, _ in state.voiceName = "" }
                Picker("Voice", selection: $state.voiceName) {
                    Text("Default").tag("")
                    if state.voiceEngine == .system {
                        ForEach(SystemSpeech.voices, id: \.id) { v in Text(v.name).tag(v.id) }
                    } else {
                        ForEach(SpeechSettings.cloudVoices, id: \.self) { Text($0.capitalized).tag($0) }
                    }
                }
                .disabled(!state.voiceOn)
                HStack {
                    Text("Rate").accessibilityHidden(true)
                    Spacer()
                    Text("Slow").font(T.caption).foregroundStyle(P.text3)
                    Slider(value: $state.voiceRate, in: 0...1).frame(width: 150)
                        .accessibilityLabel("Speech rate")
                    Text("Fast").font(T.caption).foregroundStyle(P.text3)
                }
                .disabled(!state.voiceOn)
                LabeledContent("Test") {
                    Button("Play a Test Reply") { state.playTestReply() }
                        .accessibilityHint("Speaks one sample line in the chosen voice. No microphone needed.")
                }
                .disabled(!state.voiceOn)
                Text(state.voiceEngine == .system
                     ? "Spoken on this Mac: no key, nothing leaves your computer. The talk keys or Esc stop it at once."
                     : (KeychainStore.has(account: "OPENAI_API_KEY")
                        ? "Each reply's text goes to OpenAI with your OpenAI key and plays as it streams. The talk keys or Esc stop it at once."
                        : "Needs an OpenAI key (Settings > Models). Until then replies are spoken on this Mac."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section(header: FormHeader("Advanced")) {
                Toggle(isOn: Binding(get: { state.voiceLocal }, set: { on in state.setVoiceLocal(on) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Use my own Whisper server")
                        Text("Sends the talk keys' speech to a Whisper server you run on this Mac (\(BrainLaunch.Voice.localURL)) instead of the cloud. Not needed with a model in Speech recognition. Set it up with the README section Voice that stays on your Mac.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .onAppear { microphoneList = state.microphones.inputDevices() }
    }

    @ViewState var launchAtLogin = false
    @ViewState var launchNote: String?

    var startupToggle: some View {
        Toggle("Open Glide at login", isOn: Binding(get: { launchAtLogin }, set: { on in
            state.loginItem.set(on)
            launchAtLogin = state.loginItem.isOn
            launchNote = state.loginItem.note
        }))
    }

    @ViewState var memoryContents = MemoryStore.Contents()

    var memorySection: some View {
        Section(header: FormHeader("Memory")) {
            Toggle(isOn: $state.companion.memoryEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Remember my recent tasks and preferences")
                    Text("Kept only on this Mac in ~/.freefall/memory.json (readable by you alone). A short summary goes to the model you picked with each request, so it plans with your context. Nothing else leaves the Mac.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if memoryContents.isEmpty {
                Text("Nothing remembered yet.").font(T.callout).foregroundStyle(P.text3)
            } else {
                ForEach(memoryContents.preferences) { e in
                    LabeledContent("Preference") { Text(e.text).font(T.callout).lineLimit(2).textSelection(.enabled) }
                }
                ForEach(memoryContents.tasks) { e in
                    LabeledContent("Task") { Text(e.text).font(T.callout).lineLimit(1).truncationMode(.middle).textSelection(.enabled) }
                }
            }
            Button("Clear memory") {
                state.clearMemory()
                memoryContents = state.memory.load()
            }
            .disabled(memoryContents.isEmpty)
        }
        .onAppear { memoryContents = state.memory.load() }
    }

    /// Per-app notes (#143): the brain keeps them and sends an app's notes
    /// only while that app is the one Glide works in or the one in front.
    var appNotesSection: some View {
        Section(header: FormHeader("Notes for one app")) {
            Text("Instructions the model follows in one app only, such as how to sign emails in your mail app. An app's notes are sent only with requests while that app is the one Glide works in or the one in front, never for other apps. They never turn confirmations off.")
                .font(.caption).foregroundStyle(.secondary)
            Text(Disclosure.appNotesLine(recipient: state.notesRecipient)).font(.caption).foregroundStyle(.secondary)
            if !appNotes.answer.enabled {
                Text("Notes are off in the brain's config (app_notes = false), so none are sent.")
                    .font(T.callout).foregroundStyle(P.text3)
            }
            ForEach(appNotes.answer.appNames, id: \.self) { app in
                LabeledContent(app) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            // Keyed by position, never by the text: two equal notes
                            // would make SwiftUI log a fault that quotes them.
                            ForEach(Array((appNotes.answer.apps[app] ?? []).enumerated()), id: \.offset) { _, line in
                                Text(line).font(T.callout).lineLimit(2).textSelection(.enabled)
                            }
                        }
                        Button("Remove") { removeNotesApp = app }
                            .disabled(appNotes.working)
                    }
                }
            }
            Picker("App", selection: $noteApp) {
                Text("Choose a running app").tag("")
                ForEach(appNotes.choices, id: \.self) { Text($0).tag($0) }
            }
            TextField("Note", text: $noteText, prompt: Text("One line, up to 200 characters"))
            Button("Add note") {
                appNotes.add(app: noteApp, note: noteText) { ok in if ok { noteText = "" } }
            }
            .disabled(appNotes.working || noteApp.isEmpty || noteText.trimmingCharacters(in: .whitespaces).isEmpty)
            if let why = appNotes.error { Text(why).font(T.callout).foregroundStyle(.red) }
        }
        .confirmationDialog(
            "Remove all notes for \(removeNotesApp ?? "this app")?",
            isPresented: Binding(get: { removeNotesApp != nil }, set: { if !$0 { removeNotesApp = nil } }),
            titleVisibility: .visible
        ) {
            Button("Remove all notes", role: .destructive) {
                if let app = removeNotesApp { appNotes.remove(app: app) }
                removeNotesApp = nil
            }
            Button("Cancel", role: .cancel) { removeNotesApp = nil }
        } message: {
            Text("Every note for this app is deleted. This cannot be undone.")
        }
        .onAppear {
            appNotes.refreshChoices()
            appNotes.refresh()
        }
    }
}


/// Hands-free's wake word: typed here, saved on Return or when the field loses
/// focus, and used from the next time hands-free starts (it restarts if on).
struct WakeWordField: View {
    @ObservedObject var state: AppState
    @State private var text = ""

    var body: some View {
        TextField("Wake word", text: $text, prompt: Text("Glide"))
            .onAppear { text = state.wakeName }
            .onSubmit(save)
            .onDisappear(perform: save)
            .accessibilityHint("One word, such as Glide or Jarvis")
    }

    private func save() {
        let w = LiveProviders.cleanWakeWord(text)
        text = LiveProviders.displayWakeWord(w)
        guard w != state.wakeWord else { return }
        let wasOn = state.live
        if wasOn { state.endLive(notify: false) }
        state.wakeWord = w
        if wasOn { state.setLive(true) }
    }
}
