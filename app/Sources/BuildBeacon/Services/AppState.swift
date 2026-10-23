import AppKit
import BeaconCore
import Observation
import ServiceManagement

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
    private var storedSettings: BeaconSettings
    private var loginItemRevision = 0
    private var keyRevision = 0

    @ObservationIgnored private let store: BeaconStore
    @ObservationIgnored private let notifier = Notifier()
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

    init(store: BeaconStore = BeaconStore()) {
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
        refresh()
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
        if settings != storedSettings { storedSettings = settings }
        var next = cache.load(store)
        next = next.map { $0.state.isActive ? store.reconcile($0) : $0 }
        if next != runs { runs = next }
        let lastHooks = store.hookLastSeen()
        for i in hookStatuses.indices where hookStatuses[i].lastEventAt != lastHooks[hookStatuses[i].provider.rawValue] {
            hookStatuses[i].lastEventAt = lastHooks[hookStatuses[i].provider.rawValue]
        }
        announce(next)
        updateTicker()
    }

    private func announce(_ list: [RunRecord]) {
        var current: [String: String] = [:]
        var resolved: [String] = []
        for r in list {
            let key = "\(r.state.rawValue)@\(Int(r.stateChangedAt.timeIntervalSince1970 * 1000))"
            current[r.id] = key
            // A short command can finish before we ever saw it running.
            let isNews = seen[r.id].map { $0 != key } ?? (r.stateChangedAt > startedAt)
            if baselined && isNews { notifier.post(r, settings: storedSettings) }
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

    var attentionRuns: [RunRecord] {
        runs.filter(\.needsAttention).sorted { ($0.attentionRank, $1.stateChangedAt) < ($1.attentionRank, $0.stateChangedAt) }
    }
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

    var headline: Headline {
        if let top = attentionRuns.first {
            let same = attentionRuns.filter { $0.state == top.state }.count
            let kind: Headline.Kind = switch top.state {
            case .needsInput: .needsInput
            case .failed: .failed
            case .yourTurn: .yourTurn
            default: .unknown
            }
            let one = switch kind {
            case .needsInput: "\(top.projectName) needs you"
            case .failed: "\(top.projectName) failed"
            case .yourTurn: "\(top.projectName): your turn"
            default: "\(top.projectName): outcome unknown"
            }
            let many = switch kind {
            case .needsInput: "\(same) runs need you"
            case .failed: "\(same) runs failed"
            case .yourTurn: "\(same) agents finished a turn"
            default: "\(same) outcomes unknown"
            }
            return Headline(kind: kind, text: same > 1 ? many : one, detail: top.state == .failed ? "\(top.title): \(top.resultDescription)" : top.resultDescription, runID: top.id, count: same)
        }
        let running = runs.filter { $0.state == .running }
        if let first = running.first {
            return Headline(kind: .running, text: running.count == 1 ? "\(first.projectName) is running" : "\(running.count) running",
                            detail: first.title, runID: first.id, count: running.count)
        }
        if let last = runs.first(where: { $0.state == .succeeded && now.timeIntervalSince($0.endedAt ?? .distantPast) < 600 }) {
            return Headline(kind: .succeeded, text: "\(last.projectName) succeeded", detail: last.title, runID: last.id, count: 1)
        }
        return Headline(kind: .idle, text: "Nothing running", detail: nil, runID: nil, count: 0)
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

    // MARK: Start and stop

    func canStop(_ run: RunRecord) -> Bool { store.canStop(run) }

    func stop(_ id: String) {
        let store = store
        Task {
            do { try await Task.detached { try store.stop(id, by: "BuildBeacon app") }.value }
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
        guard let tool = CLIInstaller.bundled else { lastError = "The beacon tool is missing from this build."; return nil }
        do {
            return try RunLauncher.startHeadless(beacon: tool.path, commandLine: line,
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

    var settings: BeaconSettings {
        get { storedSettings }
        set {
            storedSettings = newValue
            do { try store.saveSettings(newValue) } catch { report(error) }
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
        Task {
            let outcome = await ReturnRouter.perform(for: r, home: store.root)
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
                              configPath: installer.configURL.path, lastEventAt: seen[p.rawValue])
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
            try HookInstaller(provider: provider, store: store).install(beacon: tool.path)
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
                lastError = "Approve BuildBeacon in System Settings → General → Login Items."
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
