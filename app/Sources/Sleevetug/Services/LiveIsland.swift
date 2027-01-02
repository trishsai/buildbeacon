import AppKit
import TugCore
import TugLive
#if os(macOS) && compiler(>=6.4) && canImport(ActivityKit, _version: 313)
import ActivityKit
#endif

/// The system's Dynamic Island, through ActivityKit. Only macOS draws there; we say what it should show.
@MainActor protocol LiveIsland: AnyObject {
    /// macOS is showing our Live Activity, so the app draws nothing of its own at rest.
    var showing: Bool { get }
    /// macOS ended or removed the activity; lay the app's own surface out again.
    var onChange: () -> Void { get set }
    /// Bring a running activity up to date, or end it when there is nothing to say. Allowed from the background.
    func sync(_ brief: Brief?)
    /// Someone swiped this away. The app must not put its own copy in its place.
    func wasDismissed(_ brief: Brief) -> Bool
    /// Ask for an activity. macOS allows this only while one of our windows is on screen.
    func start(_ brief: Brief) -> LiveStart
    func end() async
    /// Ends it before returning, for use while the app is quitting.
    func endBeforeQuit()
}

enum LiveStart {
    case started
    /// No window of ours was on screen yet; try again shortly.
    case notVisible
    /// Turned off, refused, or not worth asking again for now.
    case refused
}

enum LiveIslands {
    /// nil below macOS 27.3, and in builds made without an SDK that has ActivityKit for macOS.
    @MainActor static func make() -> LiveIsland? {
        #if os(macOS) && compiler(>=6.4) && canImport(ActivityKit, _version: 313)
        // Run outside an app bundle (swift run, tests) there is no widget extension to draw it.
        if #available(macOS 27.3, *), Bundle.main.bundlePath.hasSuffix(".app") { return ActivityIsland() }
        #endif
        return nil
    }
}

#if os(macOS) && compiler(>=6.4) && canImport(ActivityKit, _version: 313)
@available(macOS 27.3, *)
@MainActor private final class ActivityIsland: LiveIsland {
    var onChange: () -> Void = {}
    private var activity: Activity<TugAttributes>?
    private var shown: Brief?
    private var watch: Task<Void, Never>?
    private var refresh: Timer?
    private var quietUntil = Date.distantPast
    /// What someone swiped away. It stays away until there is something different to say.
    private var dismissed: Brief?
    /// If the app dies, macOS marks the activity stale this long after the last update.
    private let staleAfter: TimeInterval = 150

    init() {
        // A previous run that was killed may have left one behind.
        let left = Activity<TugAttributes>.activities
        Task { for a in left { await a.end(nil, dismissalPolicy: .immediate) } }
    }

    var showing: Bool {
        guard let activity else { return false }
        switch activity.activityState {
        case .ended, .dismissed: return false
        default: return true
        }
    }

    func sync(_ brief: Brief?) {
        guard let brief else { drop(); return }
        if brief != dismissed { dismissed = nil }
        guard showing, brief != shown else { return }
        push(brief)
    }

    func wasDismissed(_ brief: Brief) -> Bool { brief == dismissed }

    func start(_ brief: Brief) -> LiveStart {
        guard !showing else { return .started }
        guard Date() >= quietUntil, brief != dismissed else { return .refused }
        do {
            let a = try Activity.request(attributes: TugAttributes(), content: content(brief), pushType: nil)
            activity = a; shown = brief
            follow(a)
            return .started
        } catch ActivityAuthorizationError.visibility {
            return .notVisible
        } catch {
            // Turned off in Settings, not installed where macOS can see it, or too many already: our own surface carries on.
            NSLog("Sleevetug: no Live Activity (%@)", String(describing: error))
            quietUntil = Date().addingTimeInterval(60)
            return .refused
        }
    }

    func end() async {
        let a = activity
        forget()
        await a?.end(nil, dismissalPolicy: .immediate)
    }

    func endBeforeQuit() {
        forget()
        // Off the main actor and waited for here. Quit can arrive while the main queue is already busy (`kill` does),
        // and a task that needed the main queue would then never run.
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            for a in Activity<TugAttributes>.activities { await a.end(nil, dismissalPolicy: .immediate) }
            done.signal()
        }
        _ = done.wait(timeout: .now() + 1.5)
    }

    private func content(_ b: Brief) -> ActivityContent<Brief> {
        let weight: Double = b.state == .needsInput ? 100 : b.state == .failed ? 75 : 50
        return ActivityContent(state: b, staleDate: Date().addingTimeInterval(staleAfter), relevanceScore: weight)
    }
    private func push(_ b: Brief) {
        guard let activity else { return }
        shown = b
        let c = content(b)
        Task { await activity.update(c) }
    }
    private func drop() {
        dismissed = nil
        guard activity != nil else { return }
        Task { await end() }
    }
    private func forget() {
        watch?.cancel(); watch = nil; refresh?.invalidate(); refresh = nil
        activity = nil; shown = nil
    }
    private func follow(_ a: Activity<TugAttributes>) {
        watch?.cancel()
        watch = Task { [weak self] in
            for await s in a.activityStateUpdates where s == .dismissed || s == .ended {
                guard !Task.isCancelled, let self, self.activity?.id == a.id else { return }
                if s == .dismissed { self.dismissed = self.shown }
                self.forget()
                self.onChange()
                return
            }
        }
        refresh?.invalidate()
        refresh = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { if let self, let b = self.shown { self.push(b) } }
        }
    }
}
#endif
