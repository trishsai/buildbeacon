import AppKit
import TugCore
import Observation
import ServiceManagement
import TugDeck

@Observable @MainActor
final class AppState {
    private(set) var runs: [RunRecord] = []
    var now = Date()
    private(set) var lastError: String?
    var selectedRunID: String?
    @ObservationIgnored var openRunHandler: ((String) -> Void)?
    private(set) var lastReturn: ReturnOutcome?
    private(set) var hookStatuses: [HookStatus] = []
    private(set) var cliStatus = CLIStatus()
    private(set) var notificationPermission: NotificationPermission = .notDetermined
    private(set) var explanations: [String: ExplanationState] = [:]
    private(set) var changes: [String: ChangesState] = [:]
    /// What happened while you were away. nil until you return, and after `dismissCatchUp()`.
    private(set) var catchUp: CatchUp?
    private(set) var deck = DeckStatus()
    private(set) var hotkeyProblems: [HotkeyAction: String] = [:]
    /// `sleevetug://` links, hot keys and the deck ask the UI to show something.
    @ObservationIgnored var openLinkHandler: ((DeepLink) -> Void)?
    private var storedSettings: TugSettings
    private var loginItemRevision = 0
    private var keyRevision = 0

    @ObservationIgnored private let store: TugStore
    @ObservationIgnored private let notifier = Notifier()
    /// The notch, when it is about to say the same thing. A banner as well would be saying it twice.
    @ObservationIgnored var saidElsewhere: ((RunRecord) -> Bool)?
    @ObservationIgnored private var watcher: StoreWatcher?
    @ObservationIgnored private var cache = RecordCache()
    @ObservationIgnored private var ticker: Timer?
    @ObservationIgnored private var maintenance: Timer?
    @ObservationIgnored private var tickCount = 0
    /// state + time of state, per run, to notify on transitions only.
    @ObservationIgnored private var seen: [String: String] = [:]
    @ObservationIgnored private var baselined = false
    @ObservationIgnored private var loginPATH = LoginShell.fallbackPATH
    @ObservationIgnored private let startedAt = Date()
    @ObservationIgnored private let deckService = DeckService()
    @ObservationIgnored private let hotkeys = HotkeyCenter()
    @ObservationIgnored private let away = AwayMonitor()
    @ObservationIgnored private var appliedHotkeys: HotkeySettings?
    @ObservationIgnored private var awayWindow: AwayWindow?

    init(store: TugStore = TugStore()) {
        self.store = store
        self.storedSettings = store.loadSettings()
    }

    // MARK: Lifecycle

    func start() {
        guard watcher == nil else { return }
        do { try store.prepare() } catch { report(error) }
        notifier.onOpen = { [weak self] id in
            self?.selectedRunID = id
            self?.openRunHandler?(id)
        }
        notifier.onPermission = { [weak self] p in self?.notificationPermission = p }
        notifier.start()
        store.prune(storedSettings)
        AppPresence.announce(store)
        refresh()
        deckService.onChange = { [weak self] s in self?.deck = s }
        hotkeys.onPress = { [weak self] action in self?.perform(action) }
        away.threshold = { [weak self] in Double(max(1, self?.storedSettings.awayMinutes ?? 5)) * 60 }
        away.onReturn = { [weak self] window in self?.returned(window) }
        away.start()
        applyServices()
        watcher = StoreWatcher(path: store.root.path) { [weak self] in
            MainActor.assumeIsolated { self?.refresh() }
        }
        maintenance = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.store.prune(self.storedSettings)
                self.refresh()
            }
        }
        Task {
            loginPATH = await LoginShell.resolvePATH()
            // Keep the copy the hooks call in step with this build.
            if FileManager.default.fileExists(atPath: cli.stable.path) { _ = try? cli.installStableCopy() }
            refreshIntegrations()
        }
    }

    func refresh() {
        let settings = store.loadSettings()
        if settings != storedSettings { storedSettings = settings; applyServices() }
        var next = cache.load(store)
        next = next.map { $0.state.isActive ? store.reconcile($0) : $0 }
        if next != runs { runs = next }
        let lastHooks = store.hookLastSeen()
        for i in hookStatuses.indices where hookStatuses[i].lastEventAt != lastHooks[hookStatuses[i].provider.rawValue] {
            hookStatuses[i].lastEventAt = lastHooks[hookStatuses[i].provider.rawValue]
        }
        announce(next)
        updateTicker()
        updateCatchUp()
        deckService.publish()
    }

    private func announce(_ list: [RunRecord]) {
        var current: [String: String] = [:]
        var resolved: [String] = []
        for r in list {
            let key = "\(r.state.rawValue)@\(Int(r.stateChangedAt.timeIntervalSince1970 * 1000))"
            current[r.id] = key
            // A short command can finish before we ever saw it running.
            let isNews = seen[r.id].map { $0 != key } ?? (r.stateChangedAt > startedAt)
            if baselined && isNews && !(saidElsewhere?(r) ?? false) { notifier.post(r, settings: storedSettings) }
            if seen[r.id] != nil && isNews && (r.state == .running || (r.state.isActive && !r.needsAttention)) { resolved.append(r.id) }
        }
        resolved += seen.keys.filter { current[$0] == nil }
        notifier.withdraw(resolved)
        seen = current
        baselined = true
    }

    /// Ticks only while something is running.
    private func updateTicker() {
        let needed = runs.contains { $0.state.isActive }
        if needed && ticker == nil {
            now = Date()
            ticker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.now = Date()
                    self.tickCount += 1
                    // A dead process writes nothing, so look for it now and then.
                    if self.tickCount % 3 == 0 { self.refresh() }
                }
            }
            ticker?.tolerance = 0.2
        } else if !needed {
            ticker?.invalidate()
            ticker = nil
        }
    }

    private func report(_ error: Error) { lastError = error.localizedDescription }
    func clearError() { lastError = nil }

    // MARK: Derived

    var attentionRuns: [RunRecord] { runs.byUrgency }
    var activeRuns: [RunRecord] { runs.filter(\.state.isActive) }
    var finishedRuns: [RunRecord] { runs.filter { !$0.state.isActive } }
    var attentionCount: Int { runs.filter(\.needsAttention).count }

    var projects: [ProjectGroup] {
        Dictionary(grouping: runs, by: \.projectPath).map { path, list in
            let sorted = list.sorted { ($0.attentionRank, $1.startedAt) < ($1.attentionRank, $0.startedAt) }
            let prefs = storedSettings.projects[path]
            return ProjectGroup(path: path, name: prefs?.label ?? sorted[0].projectName, muted: prefs?.notificationsMuted ?? false, runs: sorted)
        }
        .sorted { a, b in
            let l = a.runs[0], r = b.runs[0]
            if l.attentionRank != r.attentionRank { return l.attentionRank < r.attentionRank }
            return (a.runs.map(\.startedAt).max() ?? .distantPast) > (b.runs.map(\.startedAt).max() ?? .distantPast)
        }
    }

    /// The single fact for the menu bar.
    var headline: Headline {
        // Only "succeeded" expires with time; reading `now` otherwise would redraw the menu bar every second.
        runs.contains { $0.needsAttention || $0.state == .running } ? Headline.of(runs) : Headline.of(runs, now: now)
    }

    func run(_ id: String) -> RunRecord? { runs.first { $0.id == id } }
    func events(for id: String) -> [RunEvent] { store.events(id) }
    func outputTail(for id: String, maxBytes: Int = 65536) -> String { store.outputTail(id, maxBytes: maxBytes) }
    func outputURL(for id: String) -> URL { store.outputURL(id) }
    func elapsed(_ run: RunRecord) -> TimeInterval { max(0, (run.endedAt ?? now).timeIntervalSince(run.startedAt)) }

    // MARK: Attention and history

    func acknowledge(_ id: String) {
        store.update(id) { $0.acknowledgedAt = Date() }
        notifier.withdraw([id])
        refresh()
    }

    func acknowledgeAll() {
        let ids = runs.filter(\.needsAttention).map(\.id)
        for id in ids { store.update(id) { $0.acknowledgedAt = Date() } }
        notifier.withdraw(ids)
        refresh()
    }

    func delete(_ id: String) {
        guard let r = run(id), !r.state.isActive, !store.canStop(r) else { return }
        store.delete(id)
        explanations[id] = nil
        refresh()
    }

    func clearHistory() {
        for r in runs where !r.state.isActive && !store.canStop(r) { store.delete(r.id) }
        explanations = [:]
        refresh()
    }

    // MARK: Run memory

    /// Past outcomes of the same command in the same folder; nil for agent sessions.
    func history(for id: String) -> RunHistory? { run(id).flatMap { RunHistory.of($0, in: runs) } }

    /// Fills `changes[id]` for a failed command. Runs git in the background.
    func loadChanges(for id: String) {
        guard let r = run(id), r.kind == .command, r.state == .failed, changes[id] != .loading else { return }
        changes[id] = .loading
        let all = runs
        Task {
            let result = await Task.detached { ChangesSincePass.compute(for: r, in: all) }.value
            changes[id] = result.map(ChangesState.ready)
        }
    }

    // MARK: Catch-up

    private func returned(_ window: AwayWindow) {
        // A digest not yet dismissed keeps its start, so nothing in it is lost.
        let whole = AwayWindow(from: min(awayWindow?.from ?? window.from, window.from), to: window.to)
        store.saveAway(whole)
        awayWindow = whole
        // Re-read first: what happened just before you returned may not have been picked up yet.
        refresh()
    }

    private func updateCatchUp() {
        guard let w = awayWindow else { return }
        let digest = CatchUp.build(runs, from: w.from, to: w.to)
        let shown = digest.isEmpty ? nil : digest
        if shown != catchUp { catchUp = shown }
        if shown == nil { awayWindow = nil }
    }

    /// The last time away, or the last hour, for when the user asks.
    func showLastCatchUp() {
        guard catchUp == nil else { return }
        awayWindow = store.lastAway() ?? AwayWindow(from: Date().addingTimeInterval(-3600), to: Date())
        updateCatchUp()
        deckService.publish()
    }

    func dismissCatchUp() {
        awayWindow = nil
        catchUp = nil
        deckService.publish()
    }

    // MARK: Answering agents

    /// The approval a hook is waiting on for this run, if any. Always shows all of what was asked.
    func answerRequest(for runID: String) -> AnswerRequest? {
        _ = now
        return (run(runID)?.pendingInputs ?? []).lazy.compactMap { $0.answerID.flatMap { self.store.liveAnswer($0) } }.first
    }

    /// A request by its own ID, only while its run is still asking it: not once it was settled somewhere else.
    func waitingRequest(_ id: String) -> AnswerRequest? {
        guard let r = store.liveAnswer(id), store.load(r.runID)?.pendingInputs?.contains(where: { $0.answerID == id }) == true else { return nil }
        return r
    }

    /// Allow once, or deny. False if the request is no longer waiting.
    @discardableResult
    func answer(_ requestID: String, allow: Bool, by: String = "Sleevetug") -> Bool {
        let sent = store.answer(requestID, allow: allow, by: by)
        if !sent { lastError = "That request is no longer waiting." }
        refresh()
        return sent
    }

    // MARK: Links, hot keys and the deck

    /// Returns to the run that needs you most.
    func goToNext() {
        if let top = attentionRuns.first { returnToWork(top.id) }
        else { lastReturn = ReturnOutcome(success: true, message: "Nothing needs you") }
    }

    /// `sleevetug://` URLs: navigation, and the island's answers.
    func open(_ url: URL) {
        guard let link = DeepLink(url) else { return }
        follow(link)
    }
    /// The island's Allow once or Deny; the notch controller holds the token that has to match.
    @ObservationIgnored var islandAnswer: ((_ token: String, _ allow: Bool) -> Void)?

    private func follow(_ link: DeepLink) {
        switch link {
        case .next: goToNext()
        case .catchup: showLastCatchUp(); openLinkHandler?(link)
        case .panel, .run: openLinkHandler?(link)
        case .answer(let token, let allow): islandAnswer?(token, allow)
        }
    }

    private func perform(_ action: HotkeyAction) {
        follow(action == .next ? .next : action == .panel ? .panel : .catchup)
    }

    /// Set or clear a global shortcut; problems appear in `hotkeyProblems`.
    func setHotkey(_ action: HotkeyAction, _ hotkey: Hotkey?) { settings.hotkeys[action] = hotkey }

    /// Every paired device has to pair again.
    func revokeDeckPairing() { deckService.revokePairing() }

    private func applyServices() {
        if appliedHotkeys != storedSettings.hotkeys {
            appliedHotkeys = storedSettings.hotkeys
            hotkeyProblems = hotkeys.apply(storedSettings.hotkeys)
        }
        deckService.apply(storedSettings.deck, home: store.root, controller: deckController)
    }

    private var deckController: DeckController {
        DeckController(
            store: store,
            source: .init(runs: { [weak self] in MainActor.assumeIsolated { self?.runs ?? [] } },
                          settings: { [weak self] in MainActor.assumeIsolated { self?.storedSettings ?? TugSettings() } },
                          catchUp: { [weak self] in MainActor.assumeIsolated { self?.catchUp } }),
            actions: .init(
                next: { [weak self] in
                    MainActor.assumeIsolated {
                        guard let self, let top = self.attentionRuns.first else { return DeckReply(true, "Nothing needs you") }
                        self.returnToWork(top.id)
                        return DeckReply(true, "Going to \(top.projectName)")
                    }
                },
                open: { [weak self] id in MainActor.assumeIsolated { self?.follow(.run(id)) } },
                catchUp: { [weak self] in MainActor.assumeIsolated { self?.follow(.catchup) } },
                start: { [weak self] command in MainActor.assumeIsolated { self?.startSaved(command) } },
                changed: { [weak self] in MainActor.assumeIsolated { self?.refresh() } }))
    }

    /// Call when the app quits.
    func shutdown() {
        deckService.shutdown()
        AppPresence.withdraw(store)
    }

    #if TUG_DRIVE
    func driveAway(_ locked: Bool) { away.simulate(locked: locked) }
    #endif

    // MARK: Start and stop

    func canStop(_ run: RunRecord) -> Bool { store.canStop(run) }

    func stop(_ id: String) {
        let store = store
        Task {
            do { try await Task.detached { try store.stop(id, by: "Sleevetug app") }.value }
            catch { report(error) }
            refresh()
        }
    }

    @discardableResult
    func startCommand(_ commandLine: String, directory: String, label: String? = nil) -> String? {
        start(commandLine, directory: directory, label: label, savedID: nil)
    }

    @discardableResult
    func startSaved(_ command: SavedCommand) -> String? {
        start(command.command, directory: command.directory, label: command.name, savedID: command.id)
    }

    private func start(_ line: String, directory: String, label: String?, savedID: String?) -> String? {
        guard let tool = CLIInstaller.bundled else { lastError = "The tug tool is missing from this build."; return nil }
        do {
            return try RunLauncher.startHeadless(tug: tool.path, commandLine: line,
                                                 directory: (directory as NSString).expandingTildeInPath, label: label,
                                                 savedCommandID: savedID, store: store, path: loginPATH)
        } catch { report(error); return nil }
    }

    func canRerun(_ run: RunRecord) -> Bool { run.kind == .command }

    @discardableResult
    func rerun(_ id: String) -> String? {
        guard let r = run(id), canRerun(r) else { return nil }
        return start(r.commandLine, directory: r.directory, label: r.label, savedID: r.savedCommandID)
    }

    // MARK: Saved commands, projects, settings

    var settings: TugSettings {
        get { storedSettings }
        set {
            storedSettings = newValue
            do { try store.saveSettings(newValue) } catch { report(error) }
            if watcher != nil { applyServices(); deckService.publish() }
        }
    }

    var savedCommands: [SavedCommand] { storedSettings.savedCommands }

    func save(_ command: SavedCommand) {
        if let i = settings.savedCommands.firstIndex(where: { $0.id == command.id }) { settings.savedCommands[i] = command }
        else { settings.savedCommands.append(command) }
    }

    func removeSavedCommand(_ id: String) { settings.savedCommands.removeAll { $0.id == id } }

    func setProjectLabel(_ path: String, _ label: String?) {
        let clean = label?.trimmingCharacters(in: .whitespacesAndNewlines)
        var prefs = settings.projects[path] ?? ProjectPrefs()
        prefs.label = (clean?.isEmpty ?? true) ? nil : clean
        settings.projects[path] = prefs
        let name = prefs.label ?? URL(fileURLWithPath: path).lastPathComponent
        for r in runs where r.projectPath == path { store.update(r.id) { $0.projectName = name } }
        refresh()
    }

    func setProjectMuted(_ path: String, _ muted: Bool) {
        var prefs = settings.projects[path] ?? ProjectPrefs()
        prefs.notificationsMuted = muted
        settings.projects[path] = prefs
    }

    // MARK: Return to work

    func returnTitle(for run: RunRecord) -> String { ReturnRouter.title(for: run) }
    func resumeCommand(for run: RunRecord) -> String? { AgentResume.command(for: run) }

    func returnToWork(_ id: String) {
        guard let r = run(id) else { return }
        lastReturn = nil
        let home = store.root
        Task {
            let outcome = await Task.detached { ReturnRouter.perform(for: r, home: home) }.value
            lastReturn = outcome
            if outcome.success && r.state != .needsInput { acknowledge(id) }
        }
    }

    func openFile(_ file: FileRef) {
        let url = URL(fileURLWithPath: file.path)
        // `xed` keeps the line number; without Xcode's tools the file just opens.
        if let line = file.line, FileManager.default.isExecutableFile(atPath: "/usr/bin/xed"),
           NSWorkspace.shared.urlForApplication(toOpen: url)?.lastPathComponent == "Xcode.app" {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/xed")
            p.arguments = ["--line", "\(line)", file.path]
            if (try? p.run()) != nil { return }
        }
        // Never "open" something that would execute.
        if FileManager.default.isExecutableFile(atPath: file.path) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        else if !NSWorkspace.shared.open(url) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }

    func openDirectory(_ id: String) {
        guard let r = run(id) else { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: r.directory, isDirectory: true))
    }

    func openLog(_ id: String) {
        let url = store.outputURL(id)
        guard FileManager.default.fileExists(atPath: url.path) else { lastError = "This run has no captured output."; return }
        NSWorkspace.shared.open(url)
    }

    // MARK: Integrations

    private var cli: CLIInstaller { CLIInstaller(home: store.root) }

    func refreshIntegrations() {
        let seen = store.hookLastSeen()
        hookStatuses = AgentProvider.allCases.map { p in
            let installer = HookInstaller(provider: p, store: store)
            return HookStatus(provider: p, cliFound: LoginShell.find(p.rawValue, in: loginPATH), installed: installer.isInstalled,
                              outdated: installer.isOutdated, configPath: installer.configURL.path, lastEventAt: seen[p.rawValue])
        }
        cliStatus = cli.status(path: loginPATH)
        notifier.refreshPermission()
    }

    func installCLI() {
        do { try cli.install() } catch { report(error) }
        refreshIntegrations()
    }

    func uninstallCLI() {
        do { try cli.uninstall(keepStableCopy: AgentProvider.allCases.contains { HookInstaller(provider: $0, store: store).isInstalled }) }
        catch { report(error) }
        refreshIntegrations()
    }

    func installHooks(_ provider: AgentProvider) {
        do {
            let tool = try cli.installStableCopy()
            try HookInstaller(provider: provider, store: store).install(tug: tool.path)
        } catch { report(error) }
        refreshIntegrations()
    }

    func uninstallHooks(_ provider: AgentProvider) {
        do { try HookInstaller(provider: provider, store: store).uninstall() } catch { report(error) }
        refreshIntegrations()
    }

    var launchAtLogin: Bool {
        get { _ = loginItemRevision; return SMAppService.mainApp.status == .enabled }
        set {
            do { if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
            catch { lastError = "Launch at login: \(error.localizedDescription)" }
            if newValue && SMAppService.mainApp.status == .requiresApproval {
                lastError = "Approve Sleevetug in System Settings → General → Login Items."
            }
            loginItemRevision += 1
        }
    }

    func requestNotificationPermission() { notifier.requestPermission() }

    func openNotificationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") { NSWorkspace.shared.open(url) }
    }

    // MARK: AI explanation

    var hasAPIKey: Bool { _ = keyRevision; return Keychain.has(storedSettings.ai.provider.rawValue) }

    func setAPIKey(_ key: String?) {
        if !Keychain.write(key?.trimmingCharacters(in: .whitespacesAndNewlines), storedSettings.ai.provider.rawValue) {
            lastError = "Could not save the key in the Keychain."
        }
        keyRevision += 1
    }

    func explanationRequestPreview(for id: String) -> String {
        guard let r = run(id) else { return "" }
        return AIExplainer.excerpt(r, tail: store.outputTail(id, maxBytes: 8000))
    }

    /// Call only from an explicit user action.
    func explain(_ id: String) {
        guard run(id) != nil, explanations[id] != .loading else { return }
        let ai = storedSettings.ai
        let key = Keychain.read(ai.provider.rawValue) ?? ""
        let localEndpoint = ai.effectiveBaseURL.hasPrefix("http://")
        guard !key.isEmpty || localEndpoint else { explanations[id] = .failed("Add an API key in Settings first."); return }
        explanations[id] = .loading
        let excerpt = explanationRequestPreview(for: id)
        Task {
            do {
                let request = try AIExplainer.request(ai, key: key, excerpt: excerpt)
                let text = try await AIExplainer.send(request, provider: ai.provider)
                explanations[id] = .ready(Explanation(text: text, provider: ai.provider.displayName, model: AIExplainer.model(ai), createdAt: Date()))
            } catch {
                explanations[id] = .failed(error.localizedDescription)
            }
        }
    }
}
