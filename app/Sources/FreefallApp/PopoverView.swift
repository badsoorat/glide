import FreefallClient
import FreefallCore
import SwiftUI

/// Menu-bar popover, width 360, in three zones that never move
/// (design/glide-ui-rebuild-2026-12-19):
/// top: header, the ask field, at most one notice;
/// middle: what is happening (answer, the running task, Recent), scrolls;
/// bottom: session settings (mode menu, Hands-free).
struct PopoverView: View {
    @ObservedObject var state: AppState
    var openSettings: () -> Void = {}
    var openHistory: () -> Void = {}
    /// The Glide menu (AppMenus.swift), shown under the ⋯ button.
    var showMenu: () -> Void = {}
    /// The tallest the box may be on the screen it opens on
    /// (`CommandBox.maxHeight`); nil for previews and `--shot` renders.
    var maximumHeight: CGFloat?
    @ViewState private var activityHeight: CGFloat = 0
    @FocusState var askFocused: Bool

    /// The controller for the popover or the floating window. AppKit places
    /// the popover from the view's size when the controller is attached, so
    /// the measured size is set first: a size that changed after placing
    /// pushed the box past the screen edge or under the menu bar (#854, #1007).
    func makeController() -> NSHostingController<PopoverView> {
        let host = NSHostingController(rootView: self)
        host.sizingOptions = [.preferredContentSize]
        host.view.setFrameSize(host.preferredContentSize)
        return host
    }

    var body: some View {
        VStack(spacing: 0) {
            header.padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 10)
            askField.padding(.horizontal, 12)
            notice.padding(.horizontal, 12)
            if maximumHeight != nil {
                // Its natural height until the screen runs out; then only the
                // answer, the steps and Recent scroll; the field and the footer stay.
                ScrollView {
                    activity.onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { activityHeight = $0 }
                }
                .frame(idealHeight: activityHeight, maxHeight: activityHeight)
                .scrollBounceBehavior(.basedOnSize)
            } else {
                activity
            }
            footer
        }
        .frame(width: 360)
        .frame(maxHeight: maximumHeight)
        .fixedSize(horizontal: false, vertical: true)
        .background(P.surface.opacity(Theme.Accessibility.reduceTransparency ? 1 : 0))
        .tint(P.accent)
        .animation(Theme.Motion.soft, value: state.current?.id)
    }

    // MARK: - Top: header, ask, one notice

    var statusText: (String, Color) {
        switch state.status {
        case .off: return ("Not connected", P.text3)
        case .connecting: return ("Connecting", P.waiting)
        case .unreachable: return ("Not reachable", P.danger)
        case .connected:
            let s = state.menuBarActivity.displayLabel
            return s == .idle ? ("Ready", P.success) : (s.word, s.dot)
        }
    }

    var header: some View {
        HStack(spacing: 7) {
            DropMark(size: 15)
            Text("Glide").font(T.headline).foregroundStyle(P.text)
            Spacer()
            HStack(spacing: 5) {
                Circle().fill(statusText.1).frame(width: 6, height: 6)
                Text(statusText.0).font(T.caption).foregroundStyle(P.text2)
            }
            .accessibilityElement(children: .combine)
            .help(state.status == .connected ? state.sendingText : "")
            Button(action: showMenu) {
                Image(systemName: "ellipsis").font(.system(size: 12, weight: .semibold)).foregroundStyle(P.text2).frame(width: 26, height: 26)
                    .glassControl(Circle(), fallback: P.surfaceSunken)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Settings, History, Help and more")
            .accessibilityLabel("More")
        }
    }

    /// The talk shortcut lives in the placeholder (design decision, 2026-12-19).
    var placeholder: String { "Ask Glide, or hold \(state.companion.talk.display) to talk" }

    var askField: some View {
        let busy = state.current != nil
        return HStack(spacing: 8) {
            Button { state.listening ? state.stopListening() : state.startListening() } label: {
                Image(systemName: "mic.fill").font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(state.listening ? .white : P.text2)
                    .frame(width: 28, height: 28)
                    .glassControl(Circle(), tint: state.listening ? P.accent : nil, fallback: P.surfaceSunken)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(state.listening ? "Stop listening" : "Talk")
            .help("Talk: hold \(state.companion.talk.display) from any app")
            TextField(placeholder, text: $state.draft)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .foregroundStyle(P.text)
                .focused($askFocused)
                .onSubmit { state.ask(state.draft) }
                .accessibilityHint("Hold \(state.companion.talk.words) to talk from any app")
            Image(systemName: "return").font(.system(size: 10, weight: .semibold)).foregroundStyle(P.text3)
                .frame(width: 20, height: 18)
                .background(RoundedRectangle(cornerRadius: 5).stroke(P.line, lineWidth: 1))
                .opacity(state.draft.isEmpty ? 0.6 : 1)
                .accessibilityHidden(true)
        }
        .padding(.leading, 7)
        .padding(.trailing, 10)
        .frame(height: 42)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(P.surface.opacity(Theme.Glass.live ? 0.7 : 1)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .stroke(askFocused ? P.accent.opacity(0.55) : (busy ? P.line : P.accent.opacity(0.25)), lineWidth: askFocused ? 1.5 : 1))
        .opacity(busy && !askFocused ? 0.7 : 1)
    }

    /// One notice at most, the most urgent: brain problem, model offer,
    /// shortcut, hidden icon, update.
    @ViewBuilder var notice: some View {
        if let note = state.brainNote, state.status != .connected {
            brainProblem(note).noticeCard(tint: { if case .unreachable = state.status { return P.danger }; return nil }()).padding(.top, 10)
        } else if let offer = state.modelOffer {
            modelOffer(offer).noticeCard(tint: P.waiting).padding(.top, 10)
        } else if let note = state.talkMovedNote ?? state.shortcutNote {
            shortcutNotice(note, dismissable: state.talkMovedNote != nil).noticeCard(tint: nil).padding(.top, 10)
        } else if state.menuBarIconHidden {
            hiddenIconNotice.noticeCard(tint: nil).padding(.top, 10)
        } else if let note = state.updateNote {
            updateNotice(note).noticeCard(tint: nil).padding(.top, 10)
        }
    }

    /// Why the brain is not there, in plain words, with a retry.
    func brainProblem(_ note: String) -> some View {
        let failed: Bool = { if case .unreachable = state.status { return true }; return false }()
        return HStack(alignment: .center, spacing: 8) {
            if !failed { ProgressView().controlSize(.mini) }
            Text(note).font(T.callout).foregroundStyle(P.text).fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Spacer(minLength: 0)
            if failed { Button("Retry") { state.connect() }.buttonStyle(PrimaryButton()) }
        }
        .accessibilityElement(children: .combine)
    }

    /// The selected model cannot do real work (the Demo model, or no key):
    /// say so plainly and offer one click to a model that can.
    func modelOffer(_ offer: ModelChoice.Offer) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Group {
                if demoOnly {
                    Text("Demo model. ").font(T.headline) + Text("It plans but never clicks.").font(T.callout)
                } else {
                    Text(offer.note).font(T.callout)
                }
            }
            .foregroundStyle(P.text).fixedSize(horizontal: false, vertical: true)
            .help(offer.note)
            .accessibilityLabel(offer.note)
            HStack(spacing: 12) {
                Button(offer.title) { if !state.acceptModelOffer() { openSettings() } }.buttonStyle(PrimaryButton())
                if offer.provider != nil {
                    Button("Other models") { openSettings() }.buttonStyle(LinkButton())
                }
            }
        }
        .onAppear { if state.chatgptSignIn == .unchecked { state.checkChatGPTPlan() } }
    }

    /// The shortcut was changed for this Mac, or the chosen one is held by
    /// macOS or another app (also in Settings > Shortcuts).
    func shortcutNotice(_ note: String, dismissable: Bool) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Text(note).font(T.callout).foregroundStyle(P.text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if dismissable {
                Button("OK") { state.talkMovedNote = nil }.buttonStyle(LinkButton())
            } else {
                Button("Change") { openSettings() }.buttonStyle(LinkButton())
            }
        }
    }

    /// The opt-in daily check found a newer release: it only tells, the user downloads.
    func updateNotice(_ note: String) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Text(note).font(T.callout).foregroundStyle(P.text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("Later") { state.updateNote = nil }.buttonStyle(LinkButton())
            Button("Download…") { state.openUpdate() }.buttonStyle(LinkButton())
        }
        .accessibilityElement(children: .contain)
    }

    /// macOS hides the menu-bar icon (System Settings > Menu Bar, or no room): say so
    /// here, since the box was then opened from the Dock, Spotlight or the shortcut.
    var hiddenIconNotice: some View {
        HStack(alignment: .center, spacing: 8) {
            Text("macOS is hiding Glide's menu-bar icon.").font(T.callout).foregroundStyle(P.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("Show It…") { NSWorkspace.shared.open(SettingsView.menuBarSettings) }.buttonStyle(LinkButton())
        }
        .accessibilityElement(children: .contain)
    }

    // MARK: - Middle: what is happening

    private var activity: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let a = state.answer { answerCard(a) }
            if let t = state.current { now(t) }
            recent
        }
        .padding(.horizontal, 12)
        .padding(.top, 14)
        .padding(.bottom, 12)
    }

    /// The latest answer in words: copy it, or type it into the field you were in.
    func answerCard(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(state.answerIsProblem ? "What happened" : "Answer").font(T.caption).foregroundStyle(P.text2)
                Spacer()
                Button { state.answer = nil } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)) }
                    .buttonStyle(.plain).foregroundStyle(P.text2).accessibilityLabel("Dismiss")
            }
            Text(text).font(T.body).foregroundStyle(P.text).lineLimit(6).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                Button("Copy") { state.copyAnswer() }.buttonStyle(SecondaryButton())
                if !state.answerIsProblem {  // an error is for reading, never for typing into an app
                    Button("Insert") { state.insertAnswer() }.buttonStyle(SecondaryButton())
                        .help("Types the answer into the field you were in, through the safety checks, in the current mode.")
                } else {
                    Button("Copy a report") { state.copyReport() }.buttonStyle(SecondaryButton())
                        .help(DiagnosticReport.contents)
                }
                Spacer()
                if let note = state.answerNote { Text(note).font(T.caption).foregroundStyle(P.text2) }
            }
        }
        .padding(12)
        .card()
    }

    /// The running task: title, time, Stop, then its steps. A step that waits
    /// for an OK can be approved here as on the screen (same safety checks).
    func now(_ t: TaskRecord) -> some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Text(t.title).font(T.headline).foregroundStyle(P.text).lineLimit(1)
                    Spacer()
                    Text(elapsed(t.duration)).font(T.callout.monospacedDigit()).foregroundStyle(P.text2)
                    Button { state.stop() } label: {
                        HStack(spacing: 5) {
                            RoundedRectangle(cornerRadius: 1.5).fill(P.danger).frame(width: 7, height: 7)
                            Text("Stop").font(T.label).foregroundStyle(P.text)
                        }
                        .padding(.horizontal, 9).frame(height: 24)
                        .background(Capsule().fill(P.text.opacity(0.06)))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("Stop the task (or press Esc twice)")
                    .accessibilityLabel("Stop task")
                }
                .padding(.bottom, 8)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(t.steps) { s in
                        stepRow(s, time: ctx.date.timeIntervalSinceReferenceDate)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
            }
            .padding(12)
            .card()
            .animation(Theme.Motion.soft, value: t.steps)
        }
    }

    func stepRow(_ s: Step, time: Double) -> some View {
        HStack(spacing: 9) {
            StepGlyph(status: s.status, time: time)
            Text(s.text).font(s.status == .active || s.status == .waiting ? T.headline : T.body)
                .foregroundStyle(s.status == .todo ? P.text3 : (s.status == .done ? P.text2 : P.text)).lineLimit(1)
            Spacer()
            if s.status == .waiting {
                Text("skips in \(state.countdown) s").font(T.caption).foregroundStyle(P.waitingDeep)
                if state.overlay.model.confirm != nil {
                    Button("Now") { state.overlay.model.answerConfirm(true, source: .click) }
                        .buttonStyle(PrimaryButton())
                        .controlSize(.small)
                        .help("Do this step now. Esc or no answer skips it.")
                }
            }
        }
        .frame(minHeight: 26)
        .accessibilityElement(children: .combine)
        .accessibilityValue(s.status.rawValue)
    }

    var recent: some View {
        let rows = Array(state.recent.prefix(state.current == nil ? 3 : 2))
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Recent").font(T.caption).foregroundStyle(P.text2)
                Spacer()
                Button("See all", action: openHistory).buttonStyle(.plain).font(T.caption).foregroundStyle(P.text2)
            }
            .padding(.horizontal, 4).padding(.bottom, 4)
            if rows.isEmpty {
                Text("Nothing yet.").font(T.callout).foregroundStyle(P.text3).padding(.horizontal, 4).frame(height: 30)
            }
            ForEach(Array(rows.enumerated()), id: \.element.id) { i, t in
                if i > 0 { Divider().overlay(P.line) }
                HStack(spacing: 8) {
                    if !t.landed { StepGlyph(status: .failed) }
                    Text(t.title).font(T.body).foregroundStyle(P.text).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(ago(t.started)).font(T.caption.monospacedDigit()).foregroundStyle(P.text3)
                }
                .padding(.horizontal, 4)
                .frame(height: 32)
                .accessibilityElement(children: .combine)
                .accessibilityValue(t.landed ? "" : "did not finish")
            }
        }
    }

    // MARK: - Bottom: session settings

    var footer: some View {
        HStack(spacing: 10) {
            modeMenu
            handsFree
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .frame(height: 44)
        .overlay(alignment: .top) { Divider().overlay(P.line) }
    }

    var demoOnly: Bool { BrainLaunch.provider(named: state.provider).scripted }

    /// The mode, with each mode's note inside the menu instead of on the panel.
    var modeMenu: some View {
        Menu {
            Picker("Mode", selection: $state.mode) {
                ForEach(InputMode.allCases, id: \.self) { m in
                    let blocked = m == .drive && !state.driveConsent
                    Button {} label: {
                        Text(m.title)
                        Text(blocked ? "Uses your real mouse and keyboard. Turn on in Settings › Safety." : m.note)
                    }
                    .tag(m)
                    .disabled(blocked)
                }
            }
            .pickerStyle(.inline)
            if demoOnly {
                Divider()
                Text("The Demo model always runs as a dry run (or Guide).")
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "slider.horizontal.3").font(.system(size: 11, weight: .medium)).foregroundStyle(P.text2)
                Text(state.mode.title).font(.system(size: 12, weight: .medium)).foregroundStyle(P.text)
            }
            .padding(.horizontal, 10).frame(height: 26)
            .glassControl(Capsule(), fallback: P.surfaceSunken)
            .contentShape(Capsule())
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help(demoOnly && state.mode != .guide ? "The Demo model always runs as a dry run (or Guide): it plans and clicks nothing." : state.mode.note)
        .accessibilityLabel("Mode: \(state.mode.title)")
    }

    /// Hands-free (wake word) or Live, whichever the voice setup gives.
    var handsFree: some View {
        let isHandsFree = LiveProviders.isHandsFree(LiveProviders.forApp(state.liveProvider))
        let name = isHandsFree ? "Hands-free" : "Live"
        return Toggle(isOn: Binding(get: { state.live }, set: { state.setLive($0) })) {
            Text(name).font(.system(size: 12, weight: .medium)).foregroundStyle(P.text)
        }
        .toggleStyle(.switch).controlSize(.mini)
        .fixedSize()
        .help(isHandsFree
              ? (state.live ? "Listening for \u{201C}\(state.wakeName), \u{2026}\u{201D}" : "Say \u{201C}\(state.wakeName), \u{2026}\u{201D} instead of holding keys. Wake word in Settings › Voice.")
              : (state.live ? (state.liveDetail ?? "Listening and watching") : "Talk while it watches and acts"))
        .accessibilityLabel(name)
    }

    // MARK: - Helpers

    func elapsed(_ s: Double) -> String { String(format: "%d:%02d", Int(s) / 60, Int(s) % 60) }

    func ago(_ d: Date) -> String {
        let s = Date().timeIntervalSince(d)
        if s < 3600 { return "\(max(1, Int(s / 60))) min" }
        if s < 86400 { return "\(Int(s / 3600)) h" }
        let f = DateFormatter()
        f.dateFormat = "EEE"
        return f.string(from: d)
    }
}

private extension View {
    /// A content card in the middle zone: plain, never glass (HIG: no glass in content).
    func card() -> some View {
        background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(P.surface.opacity(Theme.Glass.live ? 0.75 : 1)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(P.line, lineWidth: 0.5))
    }

    /// The one notice slot under the field.
    func noticeCard(tint: Color?) -> some View {
        padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill((tint ?? P.text).opacity(tint == nil ? 0.05 : 0.12)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke((tint ?? P.text).opacity(tint == nil ? 0.10 : 0.35), lineWidth: 0.5))
            .transition(.move(edge: .top).combined(with: .opacity))
    }
}
