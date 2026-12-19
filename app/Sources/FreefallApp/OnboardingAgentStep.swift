import FreefallClient
import FreefallCore
import SwiftUI

/// Where a pasted key is: not checked yet, being checked, or the answer.
enum KeyCheckPhase: Equatable {
    case idle, checking
    case done(KeyCheck.Verdict)
}

/// Step 1, Agent: accounts already signed in on this Mac first ("Use
/// ChatGPT"), then Another model (a key into the login Keychain,
/// checked before it is saved, or Ollama on this Mac), then the Demo model.
extension OnboardingView {
    static let manualProviders: [(value: String, title: String)] = [
        ("OpenAI", "OpenAI"), ("Anthropic", "Anthropic"), ("Gemini", "Gemini"),
        ("OpenRouter", "OpenRouter"), ("DeepSeek", "DeepSeek"), ("Local", "Ollama"),
    ]

    var chosen: BrainLaunch.Provider { BrainLaunch.provider(named: state.provider) }
    var hasKey: Bool { chosen.keyAccount.map { state.keyIsSaved($0) } ?? true }

    var checkingAccounts: Bool { state.agentAccounts.isEmpty || state.agentAccounts.values.contains(.checking) }
    var signedInCLIs: [AgentCLI] { AgentAccounts.signedIn(state.agentAccounts) }

    /// Open when nothing is signed in, or when a manual provider is already
    /// set up (its key saved, or Ollama). A first run on the default provider
    /// with no key and a signed-in account keeps it folded: the account comes first.
    var showManual: Bool {
        let manual = Self.manualProviders.contains { $0.value == state.provider }
        return manualOpen ?? (signedInCLIs.isEmpty && !checkingAccounts || manual && hasKey)
    }

    /// Who receives data with this provider, from the same rule as the
    /// disclosure (Live off, as it is during setup).
    func dataLine(_ provider: String) -> String {
        let model = provider == state.provider ? state.model : ModelChoice.preselectedModel(provider: provider)
        let r = Disclosure.recipients(provider: provider, model: model, liveProvider: nil,
                                      openAIKey: state.keyIsSaved("OPENAI_API_KEY"),
                                      localBaseURL: state.localBaseURL, voiceLocal: state.voiceStaysLocal)
        return r.isEmpty ? "Data stays on this Mac" : "Data goes to \(Disclosure.list(r))"
    }

    func pick(_ name: String) {
        let before = state.provider
        state.chooseModel(name)  // restarts a running brain (Run onboarding again)
        if state.provider != before {
            keyDraft = KeychainDraft()
            keyCheck = .idle
        }
    }

    /// Under the Demo model. Not "nothing leaves this Mac": with a saved key,
    /// speech to text and the safety check still go to that company.
    static let demoLine = "Demo runs on this Mac and never acts. It shows a plan and where it would act. Pick a real model to get work done."

    static let firstLookHint = "A dry run with no model, no key and no permission: Glide turns the words into a "
        + "scroll and shows it. Nothing moves, nothing is captured and nothing leaves this Mac."

    /// What the first look did, in one line; nil before it ran.
    var firstLookLine: String? {
        switch state.firstLookState {
        case .idle: return nil
        case .running: return state.brainNote ?? "Starting Glide on this Mac"
        case .done:
            let time = state.firstLookMS.map { " in \($0) ms" } ?? ""
            return "Done\(time): \u{201C}\(AppState.instantDemoText)\u{201D} became a scroll, with no model. Dry run, nothing moved."
        case .failed(let why): return why
        }
    }

    /// "See it work first", before any choice: the instant dry run (OnboardingFlow.firstLookAllowed).
    @ViewBuilder var firstLookSection: some View {
        if state.firstLookAvailable || state.firstLookState != .idle {
            HStack(spacing: 10) {
                Button(state.firstLookState == .idle ? "See it work first: try \u{201C}\(AppState.instantDemoText)\u{201D}"
                                                     : "Try \u{201C}\(AppState.instantDemoText)\u{201D} again") {
                    state.runFirstLook()
                }
                .buttonStyle(OBTextButton(accent: true))
                .disabled(state.firstLook || !state.firstLookAvailable)
                .obControl("See it work first: try \(AppState.instantDemoText)", hint: Self.firstLookHint)
                if let line = firstLookLine {
                    Text(line).font(.callout).foregroundStyle(OB.ink2).lineLimit(2)
                        .obLabel(line)
                }
            }
        }
    }

    /// One list of choices, the recommended one first and picked
    /// (design/glide-ui-rebuild-2026-12-19): signed-in accounts, Another
    /// model (the manual setup opens inside its row), then Demo.
    @ViewBuilder var agentStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(spacing: 8) {
                if checkingAccounts {
                    HStack(spacing: 8) {
                        if isStatic { Image(systemName: "hourglass").foregroundStyle(OB.ink2) } else { ProgressView().controlSize(.small) }
                        Text("Looking for agents signed in on this Mac").font(.callout).foregroundStyle(OB.ink2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(OB.card))
                    .obLabel("Looking for agents signed in on this Mac")
                }
                if !checkingAccounts && signedInCLIs.isEmpty {
                    Text("No signed-in agent found on this Mac. Set one up below.")
                        .font(.callout).foregroundStyle(OB.ink2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
                        .obLabel("No signed-in agent found on this Mac. Set one up below.")
                }
                ForEach(signedInCLIs, id: \.self) { cli in accountRow(cli) }
                manualRow
                demoRow
            }
            if !checkingAccounts, [.signedOut, .apiKeyOnly].contains(state.agentAccounts[.codex]) || state.chatgptSigningIn != .idle {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Codex is on this Mac but not signed in with ChatGPT. Sign in to use your ChatGPT plan, with no API key.")
                        .font(.callout).foregroundStyle(OB.ink2).fixedSize(horizontal: false, vertical: true)
                    ChatGPTSignInControls(state: state)
                }
            }
            HStack(spacing: 10) {
                Text("Glide only asks each tool whether it is signed in. It never opens their sign-in files.")
                    .font(.caption).foregroundStyle(OB.ink2).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button("Check again") { state.checkAgentAccounts() }
                    .buttonStyle(OBTextButton(accent: true))
                    .font(.caption)
                    .disabled(checkingAccounts && !state.agentAccounts.isEmpty)
                    .obControl("Check again", hint: "Asks the Codex, Claude and Antigravity command line tools again whether they are signed in")
            }
            firstLookSection
        }
        // Ask each agent CLI whether it is signed in, once, when this page shows.
        .onAppear { if state.agentAccounts.isEmpty && !isStatic { state.checkAgentAccounts() } }
    }

    func accountIcon(_ cli: AgentCLI) -> String {
        switch cli {
        case .codex: return "bubble.left.and.text.bubble.right.fill"
        case .claude: return "asterisk"
        case .antigravity: return "triangle.fill"
        }
    }

    /// A choice: radio, icon, name, one or two lines. The whole row is the button.
    func optionRow<Extra: View>(selected: Bool, icon: String, title: String, badge: String? = nil, lines: [String],
                                strongLine: String? = nil, label: String, hint: String,
                                action: @escaping () -> Void, @ViewBuilder extra: () -> Extra = { EmptyView() }) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: action) {
                HStack(spacing: 14) {
                    Circle().strokeBorder(selected ? OB.action : OB.ink2.opacity(0.45), lineWidth: selected ? 5 : 1.5)
                        .background(Circle().fill(OB.surface))
                        .frame(width: 18, height: 18)
                        .accessibilityHidden(true)
                    Image(systemName: icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(OB.ink)
                        .frame(width: 34, height: 34)
                        .background(RoundedRectangle(cornerRadius: 9).fill(OB.surface))
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(OB.line, lineWidth: 0.5))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 7) {
                            Text(title).font(.system(.body, weight: .semibold)).foregroundStyle(OB.ink)
                            if let badge {
                                Text(badge).font(.system(.caption, weight: .semibold)).foregroundStyle(OB.accentText)
                                    .padding(.horizontal, 7).padding(.vertical, 2)
                                    .background(Capsule().fill(OB.action.opacity(0.12)))
                                    .obLabel(badge)
                            }
                        }
                        ForEach(lines, id: \.self) { l in
                            Text(l).font(.callout).foregroundStyle(OB.ink2).fixedSize(horizontal: false, vertical: true)
                        }
                        if let strongLine {
                            Text(strongLine).font(.system(.callout, weight: .semibold)).foregroundStyle(OB.ink)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .obControl(label, hint: hint, value: selected ? "Selected" : nil)
            extra()
        }
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(selected ? OB.cardOn : OB.card))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(selected ? OB.action : OB.line, lineWidth: selected ? 2 : 1))
    }

    func accountRow(_ cli: AgentCLI) -> some View {
        let selected: Bool = {
            switch cli.route {
            case .provider(let name): return state.provider == name
            case .manual: return false
            }
        }()
        var data: String? = nil
        if case .provider(let name) = cli.route { data = dataLine(name) }
        return optionRow(selected: selected, icon: accountIcon(cli), title: cli.accountName, badge: "Signed in on this Mac",
                         lines: [cli.cardLine], strongLine: data, label: cli.buttonTitle, hint: cli.cardLine) { use(cli) }
    }

    func use(_ cli: AgentCLI) {
        switch cli.route {
        case .provider(let name): pick(name)
        case .manual(let name):
            pick(name)
            withAnimation(pageAnimation) { manualOpen = true }
        }
    }

    var manualChosen: Bool { Self.manualProviders.contains { $0.value == state.provider } }

    var manualRow: some View {
        optionRow(selected: manualChosen || (showManual && state.provider != "Demo" && !signedInCLIs.contains { if case .provider(let n) = $0.route { return n == state.provider }; return false }),
                  icon: "slider.horizontal.3", title: "Another model", lines: ["OpenRouter, a local model, or an API key."],
                  label: "Another model", hint: "An API key, kept in the Keychain, or a model running on this Mac",
                  action: { withAnimation(pageAnimation) { manualOpen = !showManual } }) {
            if showManual { manualSection.padding(.horizontal, 14).padding(.bottom, 14) }
        }
    }

    var demoRow: some View {
        optionRow(selected: state.provider == "Demo", icon: "play", title: "Demo", lines: [Self.demoLine],
                  label: "Demo", hint: "A scripted model with no key and no network, for a first look") { pick("Demo") }
    }

    // MARK: Configure manually

    @ViewBuilder var manualSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Group {
                VStack(alignment: .leading, spacing: 10) {
                    OBSegments(label: "Provider", options: Self.manualProviders,
                               selection: Binding(get: { state.provider }, set: { pick($0) }))
                    if Self.manualProviders.contains(where: { $0.value == state.provider }) {
                        if state.provider == "Local" {
                            Text(BrainLaunch.localPullHint(model: state.model))
                                .font(.callout).foregroundStyle(OB.ink2).fixedSize(horizontal: false, vertical: true)
                        } else {
                            keyRow
                        }
                        modelRow
                        ModelPicksNote(provider: state.provider, model: state.model)
                        Text(dataLine(state.provider)).font(.system(.callout, weight: .semibold)).foregroundStyle(OB.ink)
                    }
                    if !state.chatgptSignIn.usable, state.chatgptSignIn != .unchecked, state.chatgptSignIn != .missing {
                        Label("ChatGPT plan: \(state.chatgptSignIn.summary)", systemImage: "info.circle")
                            .font(.callout).foregroundStyle(OB.ink2).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    @ViewBuilder var keyRow: some View {
        if let account = chosen.keyAccount {
            HStack(spacing: 10) {
                if hasKey && !keyDraft.replacing {
                    OBStatusTag(on: true, onText: keyCheck == .done(.notVerified) ? "Key saved, not verified" : "Key saved in Keychain")
                    Button("Replace") { keyDraft.beginReplacement(); keyCheck = .idle }.buttonStyle(OBTextButton(accent: true))
                        .obControl("Replace key", hint: "Paste a new \(chosen.name) key")
                } else {
                    Group {
                        if isStatic {
                            OBFieldLook(text: "Paste your \(chosen.name) key", placeholder: true)
                        } else {
                            SecureField("Paste your \(chosen.name) key", text: $keyDraft.value)
                                .textFieldStyle(.roundedBorder).font(.body)
                                .onSubmit(checkAndSaveKey)
                        }
                    }
                    .obControl("\(chosen.name) API key", hint: "Checked with \(chosen.name), then saved to the login Keychain, never to a file. Return does this.")
                    Button(keyCheck == .checking ? "Checking" : "Check and save", action: checkAndSaveKey)
                        .buttonStyle(OBSecondaryButton())
                        .disabled(!keyDraft.canSave || keyCheck == .checking)
                        .obControl("Check and save key", hint: "Asks \(chosen.name) whether the key works (a free request, no screenshot), then saves it to the login Keychain")
                }
            }
            if case .done(let verdict) = keyCheck {
                HStack(spacing: 10) {
                    Label(verdict.message, systemImage: verdict.saves ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.callout).foregroundStyle(verdict.saves ? OB.ok : OB.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .obLabel(verdict.message)
                    if (verdict == .unreachable || verdict == .refused) && keyDraft.canSave {
                        Button("Save without checking") {
                            saveKey()
                            if hasKey { keyCheck = .done(.notVerified) }
                        }
                        .buttonStyle(OBTextButton(accent: true))
                            .obControl("Save without checking", hint: "Saves the key to the login Keychain without asking \(chosen.name)")
                    }
                }
            }
            if keyDraft.saveFailed {
                Label("Could not save to Keychain. Try again.", systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(OB.ink)
            }
            Text("Get one at \(chosen.keyHint). Kept as \(account) in your login Keychain.")
                .font(.callout).foregroundStyle(OB.ink2)
        }
    }

    var modelRow: some View {
        HStack(spacing: 10) {
            Text("Model").font(.system(.callout, weight: .semibold)).foregroundStyle(OB.ink2)
            Group {
                if isStatic {
                    OBFieldLook(text: state.model, mono: true).frame(width: 220)
                } else {
                    TextField("Model", text: $state.model).font(.system(.body, design: .monospaced))
                        .textFieldStyle(.roundedBorder).frame(width: 220)
                        .onSubmit { state.applyBrainSettings() }  // as in Settings: a running brain picks it up
                }
            }
            .obControl("Model name", hint: "The model id for \(chosen.name). The default is fine.")
        }
    }

    /// Asks the provider whether the key works (one free request, no
    /// screenshot), then saves it. A refused key is not saved; with no answer
    /// the user may save it anyway.
    func checkAndSaveKey() {
        guard chosen.keyAccount != nil, keyDraft.canSave, keyCheck != .checking else { return }
        let provider = chosen.name, key = keyDraft.value
        keyCheck = .checking
        Task { @MainActor in
            // Where the brain will send this key: a custom base URL (a gateway) when one is set.
            let base = KeyCheck.vendor(provider: provider).flatMap { state.brainBaseURL(vendor: $0) }
            let cleartext = ProcessInfo.processInfo.environment["FREEFALL_ALLOW_CLEARTEXT_BASE_URL"] == "1"
            let verdict = await KeyCheck.check(provider: provider, key: key, baseURL: base, allowCleartext: cleartext,
                                               send: Self.send)
            guard state.provider == provider, keyDraft.value == key else { return }  // changed meanwhile
            keyCheck = .done(verdict)
            if verdict.saves { saveKey() }
        }
    }

    func saveKey() {
        guard let account = chosen.keyAccount else { return }
        if keyDraft.save(using: { KeychainStore.save($0, account: account) }) {
            state.keySaved(account: account)
        }
    }

    /// The key check's network: an ephemeral session (no cookies, no cache).
    static func send(_ request: URLRequest) async -> Int? {
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        guard let (_, response) = try? await session.data(for: request) else { return nil }
        return (response as? HTTPURLResponse)?.statusCode
    }
}
