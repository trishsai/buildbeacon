import SwiftUI
import TugCore

/// The larger record browser: projects on the left, one run on the right.
struct RecordWindowView: View {
    @Bindable var state: AppState
    @Bindable var nav: PanelNav
    @State private var search = ""
    @FocusState private var finding: Bool
    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Find a run", text: $search).textFieldStyle(.plain).focused($finding)
                    if !search.isEmpty { Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Clear search") }
                }
                .font(.system(size: 12.5)).padding(.horizontal, 9).frame(height: 28)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.primary.opacity(0.07)))
                .padding(.horizontal, 10).padding(.top, 10).padding(.bottom, 4)
                List(selection: $nav.windowRun) {
                    ForEach(groups) { g in
                        Section {
                            ForEach(g.runs) { r in SidebarRow(state: state, run: r).tag(r.id).contextMenu { RunMenu(state: state, run: r) } }
                        } header: { Text(g.name) }
                    }
                }.listStyle(.sidebar)
                .overlay { if groups.isEmpty, !search.isEmpty { Text("No run matches “\(search)”.").font(.system(size: 12.5)).foregroundStyle(.secondary) } }
            }
            .frame(minWidth: 240, idealWidth: 280, maxWidth: 380)
            Group {
                if let id = nav.windowRun, state.run(id) != nil { RunDetailView(state: state, runID: id) }
                else {
                    VStack(spacing: 12) {
                        Mark(size: 44)
                        Text(state.runs.isEmpty ? "Runs appear here once you start one." : "Choose a run to read its record.").font(.system(size: 13)).foregroundStyle(Tone.soft)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Tone.ground)
                }
            }.frame(minWidth: 520, maxWidth: .infinity, maxHeight: .infinity).layoutPriority(1)
        }
        .background { Button("") { finding = true }.keyboardShortcut("f", modifiers: [.command, .option]).opacity(0).accessibilityHidden(true) }
        .frame(minWidth: 820, minHeight: 520)
        .onAppear { if nav.windowRun == nil { nav.windowRun = state.projects.first?.runs.first?.id } }
    }
    private var groups: [ProjectGroup] {
        guard !search.isEmpty else { return state.projects }
        return state.projects.compactMap { g in
            var g = g; g.runs = g.runs.filter { ($0.title + $0.commandLine + g.name + $0.lastEvent + $0.state.label).localizedCaseInsensitiveContains(search) }
            return g.runs.isEmpty ? nil : g
        }
    }
}

struct SidebarRow: View {
    var state: AppState, run: RunRecord
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            StateGlyph(state: run.state, size: 13, activity: run.lastOutputAt).padding(.top, 1.5)
            VStack(alignment: .leading, spacing: 3) {
                Text(run.title).font(.system(size: 12, weight: run.needsAttention ? .semibold : .regular, design: run.kind == .agent ? .default : .monospaced)).lineLimit(1)
                HStack { Text(run.state.label); Spacer(); Text(run.state.isActive ? Fmt.span(state.elapsed(run)) : Fmt.ago(run.endedAt ?? run.updatedAt, now: state.now)).monospacedDigit() }.font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }.padding(.vertical, 3).accessibilityElement(children: .combine)
    }
}

/// First launch: say what is asked for, then watch one real command.
struct WelcomeView: View {
    @Bindable var state: AppState
    var nav: PanelNav
    var finish: () -> Void
    @AppStorage("composer.directory") private var directory = NSHomeDirectory()
    @State private var command = ""
    @State private var runID: String?
    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Mark(size: 44).padding(.bottom, 16)
                Text("Watch one real command").font(.system(size: 25, weight: .semibold, design: .rounded)).tracking(-0.4)
                Text("Pick a project and type a command you already run there. It shows up by the camera the moment it starts.").font(.system(size: 13)).lineSpacing(3).foregroundStyle(Tone.soft).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
                VStack(alignment: .leading, spacing: 10) {
                    TextField("Command", text: $command, prompt: Text("npm run build")).textFieldStyle(.plain).font(.command).onSubmit(start)
                        .padding(.horizontal, 12).frame(height: 36).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Tone.well))
                    HStack { FolderPicker(path: $directory); Spacer(); Button("Run and watch", action: start).buttonStyle(ActionButtonStyle(prominent: true)).disabled(command.isEmpty) }
                }.padding(.top, 22)
                if let e = state.lastError { Text(e).font(.small).foregroundStyle(Tone.fault).padding(.top, 8) }
                if let id = runID, let r = state.run(id) {
                    RunRow(state: state, run: r, axis: TraceAxis(runs: [r], now: state.now), selected: false) { state.openRunHandler?(id) }
                        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Tone.raised)).padding(.top, 18)
                }
                Spacer(minLength: 16)
                Text("From any terminal, this does the same").font(.small).foregroundStyle(Tone.soft)
                CopyLine(text: "tug \(command.isEmpty ? "npm run build" : command)").padding(.top, 6)
                HStack { Text(state.cliStatus.summary).font(.small).foregroundStyle(Tone.soft).fixedSize(horizontal: false, vertical: true); Spacer(); if !state.cliStatus.installed { Button("Install tug command") { state.installCLI() }.buttonStyle(ActionButtonStyle()) } }.padding(.top, 8)
            }.padding(28).frame(width: 440, alignment: .topLeading)
            VStack(alignment: .leading, spacing: 20) {
                Text("What Sleevetug asks for").font(.title)
                ask("Notifications", "Optional. To tell you when a run fails, finishes or asks for you.") {
                    switch state.notificationPermission {
                    case .authorized: Text("Allowed").font(.small).foregroundStyle(Tone.soft)
                    case .denied: Button("Open System Settings") { state.openNotificationSettings() }.buttonStyle(ActionButtonStyle())
                    case .notDetermined: Button("Allow notifications") { state.requestNotificationPermission() }.buttonStyle(ActionButtonStyle())
                    case .unavailable: Text("Not available in this build").font(.small).foregroundStyle(Tone.soft)
                    }
                }
                ask("Terminal control", "macOS asks the first time you choose Show Terminal Tab. It is only used to bring that tab forward.") { EmptyView() }
                ask("Nothing else", "No account, screen recording or accessibility access. Records stay in your Library folder. Sleevetug goes online only if you add an AI provider and press Explain.") { EmptyView() }
                Spacer(minLength: 0)
                Button("Done", action: finish).buttonStyle(ActionButtonStyle(prominent: runID != nil))
            }.padding(28).frame(width: 290, alignment: .topLeading).frame(maxHeight: .infinity).background(Tone.raised)
        }
        .frame(width: 730, height: 560).background(Tone.ground).foregroundStyle(Tone.ink)
    }
    private func start() { let c = command.trimmingCharacters(in: .whitespaces); if !c.isEmpty { runID = state.startCommand(c, directory: directory) } }
    private func ask<V: View>(_ t: String, _ b: String, @ViewBuilder _ v: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 6) { Text(t).font(.system(size: 12.5, weight: .medium)); Text(b).font(.bodyText).lineSpacing(2).foregroundStyle(Tone.soft).fixedSize(horizontal: false, vertical: true); v() }
    }
}

struct SettingsView: View {
    @Bindable var state: AppState
    var nav: PanelNav
    enum Tab: String, CaseIterable, Identifiable {
        case general = "General", notifications = "Notifications", agents = "Agents", deck = "Deck", shortcuts = "Shortcuts", projects = "Projects", commands = "Saved commands", explain = "AI explanation", history = "History"
        var id: String { rawValue }
        var icon: String { ["General": "switch.2", "Deck": "square.grid.3x2", "Shortcuts": "command", "Notifications": "bell", "Projects": "folder", "Saved commands": "bookmark", "Agents": "point.3.connected.trianglepath.dotted", "AI explanation": "text.magnifyingglass", "History": "clock"][rawValue]! }
    }
    @State var tab: Tab = .general
    @AppStorage(UIPrefs.notch) private var notch = true
    @AppStorage(UIPrefs.notchHover) private var notchHover = true
    @AppStorage(UIPrefs.notchAnywhere) private var notchAnywhere = false
    @AppStorage(UIPrefs.notchBanner) private var notchBanner = false
    @AppStorage(UIPrefs.menuText) private var menuText = true
    @State private var key = ""
    @State private var confirmClear = false
    @State private var draft: SavedCommand?

    var body: some View {
        NavigationSplitView {
            List(Tab.allCases, selection: Binding(get: { tab }, set: { if let t = $0 { tab = t } })) { Label($0.rawValue, systemImage: $0.icon).tag($0) }.toolbar(removing: .sidebarToggle).navigationSplitViewColumnWidth(min: 200, ideal: 200, max: 200)
        } detail: { Form { content }.formStyle(.grouped).navigationTitle(tab.rawValue) }
        .frame(width: 720, height: 500).tint(Tone.of(.running))
        .onAppear { state.refreshIntegrations() }
    }

    private var hasIsland: Bool { NSScreen.screens.contains { ScreenShape.of($0).cutout == .island } }

    @ViewBuilder private var content: some View {
        switch tab {
        case .general:
            Section {
                Toggle(hasIsland ? "Live in the Dynamic Island" : "Live in the notch", isOn: $notch)
                if !hasIsland { Toggle("Open when the pointer rests on it", isOn: $notchHover).disabled(!notch) }
                Toggle("Draw one on displays without a notch or island", isOn: $notchAnywhere).disabled(!notch)
            } header: { Text(hasIsland ? "Dynamic Island" : "Notch") } footer: {
                Footnote(hasIsland ? "While something runs or waits for you, macOS shows it in the island as a Live Activity. Click it to open Sleevetug. A card grows from the island when a run needs you."
                    : "When nothing is running it is just your notch. A thread and a few words under it say what is going on, and it grows downward when a run needs you. Click it for everything.")
            }
            Section {
                Toggle("Name the project in the menu bar when something needs you", isOn: $menuText)
            } header: { Text("Menu bar") } footer: { if nav.iconHidden { Footnote("Your menu bar is full, so macOS is hiding the Sleevetug icon behind the camera. Everything is still one click away from there.") } }
            Section { Toggle("Open at login", isOn: Binding(get: { state.launchAtLogin }, set: { state.launchAtLogin = $0 })) }
            Section("tug command") {
                LabeledContent(state.cliStatus.summary) { if state.cliStatus.installed { Button("Remove") { state.uninstallCLI() } } else { Button("Install") { state.installCLI() } } }
            }
        case .notifications:
            Section {
                Toggle("Send notifications", isOn: $state.settings.notifications.enabled)
                if state.notificationPermission == .notDetermined { LabeledContent("macOS has not been asked yet") { Button("Allow notifications") { state.requestNotificationPermission() } } }
                if state.notificationPermission == .denied { LabeledContent("Turned off in System Settings") { Button("Open System Settings") { state.openNotificationSettings() } } }
            }
            Section("Tell me when") {
                Toggle("A run fails", isOn: $state.settings.notifications.onFailure)
                Toggle("An agent asks for approval or an answer", isOn: $state.settings.notifications.onNeedsInput)
                Toggle("An agent finishes its turn", isOn: $state.settings.notifications.onTurnFinished)
                Toggle("A run succeeds", isOn: $state.settings.notifications.onSuccess)
                if state.settings.notifications.onSuccess { Stepper("Only if it took at least \(Int(state.settings.notifications.minimumSuccessSeconds)) seconds", value: $state.settings.notifications.minimumSuccessSeconds, in: 0...600, step: 5) }
                Toggle("Play a sound", isOn: $state.settings.notifications.sound)
                Toggle(hasIsland ? "Send a macOS banner as well as the card" : "Send a macOS banner as well as using the notch", isOn: $notchBanner).disabled(!notch)
            }.disabled(!state.settings.notifications.enabled)
            Section {
                Toggle("Quiet hours", isOn: $state.settings.notifications.quietHoursEnabled)
                if state.settings.notifications.quietHoursEnabled {
                    DatePicker("From", selection: minutes($state.settings.notifications.quietStartMinute), displayedComponents: .hourAndMinute)
                    DatePicker("Until", selection: minutes($state.settings.notifications.quietEndMinute), displayedComponents: .hourAndMinute)
                }
            } footer: { Footnote("During quiet hours the menu bar still changes, but nothing is sent. Notifications are grouped by project.") }
        case .deck: DeckSettingsView(state: state)
        case .shortcuts: ShortcutSettingsView(state: state)
        case .projects:
            Section {
                if state.projects.isEmpty { Text("Projects appear after their first run.").foregroundStyle(.secondary) }
                ForEach(state.projects) { g in
                    LabeledContent {
                        HStack { TextField("Label", text: Binding(get: { state.settings.projects[g.path]?.label ?? "" }, set: { state.setProjectLabel(g.path, $0.isEmpty ? nil : $0) }), prompt: Text((g.path as NSString).lastPathComponent)).labelsHidden().frame(width: 150)
                            Toggle("Notify", isOn: Binding(get: { !g.muted }, set: { state.setProjectMuted(g.path, !$0) })).toggleStyle(.switch).controlSize(.small) }
                    } label: { Text(Fmt.path(g.path)).lineLimit(1).truncationMode(.middle) }
                }
            } footer: { Footnote("A label replaces the folder name everywhere in Sleevetug.") }
        case .commands:
            Section {
                if state.savedCommands.isEmpty { Text("Save the commands you start most, then run them from the menu bar.").foregroundStyle(.secondary) }
                ForEach(state.savedCommands) { c in
                    LabeledContent { HStack { Toggle("On deck", isOn: Binding(get: { c.isOnDeck }, set: { var n = c; n.isOnDeck = $0; state.save(n) })).toggleStyle(.checkbox); Button("Edit") { draft = c }; Button("Remove") { state.removeSavedCommand(c.id) } } } label: { VStack(alignment: .leading, spacing: 2) { Text(c.name); Text("\(c.command) in \(Fmt.path(c.directory))").font(.caption).foregroundStyle(.secondary).lineLimit(1) } }
                }
                Button("Add command") { draft = SavedCommand(name: "", command: "", directory: NSHomeDirectory()) }
            }.sheet(item: $draft) { d in SavedEditor(command: d) { if let c = $0 { state.save(c) }; draft = nil } }
        case .agents:
            ForEach(state.hookStatuses, id: \.provider) { h in
                Section(h.provider.displayName) {
                    LabeledContent { if h.installed { Button("Disconnect") { state.uninstallHooks(h.provider) } } else { Button("Connect") { state.installHooks(h.provider) }.disabled(!h.cliFound) } } label: { Text(h.summary).fixedSize(horizontal: false, vertical: true) }
                    if h.needsTrust { Text("Codex runs a new hook only after you approve it. Open Codex, type /hooks and trust the Sleevetug entries.").font(.callout).foregroundStyle(Tone.request) }
                    LabeledContent("Settings file", value: Fmt.path(h.configPath))
                }
            }
            Section {
                Toggle("Answer approvals from Sleevetug", isOn: $state.settings.answerFromApp)
            } footer: { Footnote("Adds Allow once and Deny to the notch and the panel while an agent waits. You always see the whole request. The agent’s own prompt keeps working, and takes over if you don’t answer in time: \(state.settings.claudeAnswerSeconds) seconds for Claude Code, \(state.settings.codexAnswerSeconds) for Codex.") }
            Section {} footer: { Footnote("Connecting adds Sleevetug to the agent's own documented hooks and keeps a backup of the file. A session is marked as needing you only when the agent sends that event. Sleevetug never reads transcripts or guesses from silence.") }
        case .explain:
            Section {
                Picker("Provider", selection: $state.settings.ai.provider) { ForEach(AIProviderKind.allCases) { Text($0.displayName).tag($0) } }
                TextField("Address", text: $state.settings.ai.baseURL, prompt: Text(state.settings.ai.effectiveBaseURL))
                TextField("Model", text: $state.settings.ai.model, prompt: Text("Provider default"))
                HStack { SecureField("API key", text: $key, prompt: Text(state.hasAPIKey ? "Saved in Keychain" : "Paste a key")); Button("Save") { state.setAPIKey(key); key = "" }.disabled(key.isEmpty); if state.hasAPIKey { Button("Remove") { state.setAPIKey(nil) } } }
            } footer: { Footnote("Off until you add a key. Nothing is sent until you press Explain on a run and approve the exact text. The answer is always labelled as an interpretation and sits beside the original lines.") }
        case .history:
            Section {
                Stepper("Count me as away after \(state.settings.awayMinutes) minutes without input", value: $state.settings.awayMinutes, in: 1...120)
            } footer: { Footnote("Locking the screen counts straight away. When you’re back, one card lists what finished, what failed and who is waiting.") }
            Section {
                Stepper("Keep finished runs for \(state.settings.retentionDays) days", value: $state.settings.retentionDays, in: 1...365)
                Stepper("Keep at most \(state.settings.maxRuns) runs", value: $state.settings.maxRuns, in: 50...5000, step: 50)
                Picker("Keep up to this much log per run", selection: $state.settings.maxLogBytes) { ForEach([1, 5, 20, 50], id: \.self) { Text("\($0) MB").tag($0 * 1024 * 1024) } }
            } footer: { Footnote("Records are plain files in Library/Application Support/Sleevetug, readable only by you. Logs can contain anything your commands print.") }
            Section { Button("Delete all finished runs…", role: .destructive) { confirmClear = true }.confirmationDialog("Delete every finished run and its log?", isPresented: $confirmClear) { Button("Delete finished runs", role: .destructive) { state.clearHistory() } } message: { Text("This can't be undone. Active runs are kept.") } }
        }
    }
    private func minutes(_ b: Binding<Int>) -> Binding<Date> {
        Binding(get: { Calendar.current.startOfDay(for: Date()).addingTimeInterval(Double(b.wrappedValue) * 60) },
                set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); b.wrappedValue = (c.hour ?? 0) * 60 + (c.minute ?? 0) })
    }
}

struct SavedEditor: View {
    @State var command: SavedCommand
    var done: (SavedCommand?) -> Void
    var body: some View {
        VStack(spacing: 0) {
            Form {
                TextField("Name", text: $command.name, prompt: Text("API tests"))
                TextField("Command", text: $command.command, prompt: Text("npm test")).font(.system(size: 13, design: .monospaced))
                LabeledContent("Folder") { FolderPicker(path: $command.directory) }
            }.formStyle(.grouped)
            HStack { Spacer(); Button("Cancel") { done(nil) }.keyboardShortcut(.cancelAction); Button("Save command") { if command.name.isEmpty { command.name = command.command }; done(command) }.keyboardShortcut(.defaultAction).disabled(command.command.isEmpty) }.padding(16)
        }.frame(width: 440)
    }
}

struct Footnote: View {
    var text: LocalizedStringKey
    init(_ t: LocalizedStringKey) { text = t }
    var body: some View { Text(text).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true) }
}
