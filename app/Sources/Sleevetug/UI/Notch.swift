import AppKit
import Observation
import SwiftUI
import TugCore

/// Where the notch is, in the display's own points. Read from macOS, never assumed.
struct NotchSpace: Equatable {
    var width: CGFloat, height: CGFloat, midX: CGFloat, top: CGFloat
    /// False on a display without one. The same shape is drawn there instead, and it goes away when there is nothing to say.
    var real: Bool

    static func of(_ s: NSScreen) -> NotchSpace {
        if let l = s.auxiliaryTopLeftArea, let r = s.auxiliaryTopRightArea, r.minX > l.maxX, s.safeAreaInsets.top > 0 {
            return NotchSpace(width: r.minX - l.maxX, height: s.safeAreaInsets.top, midX: (l.maxX + r.minX) / 2, top: s.frame.maxY, real: true)
        }
        return NotchSpace(width: 170, height: max(24, s.frame.maxY - s.visibleFrame.maxY), midX: s.frame.midX, top: s.frame.maxY, real: false)
    }
}

@Observable @MainActor final class NotchModel {
    /// The notch is always one of these. Each is the same black shape, larger.
    enum Mode: Equatable {
        case rest               // exactly the hardware notch: nothing to see
        case lip                // something is going on: a thread along the bottom edge
        case card(String)       // one run has something to say
        case glance             // the pointer is resting on it
        case full               // the whole panel
        var open: Bool { self != .rest && self != .lip }
    }
    var mode: Mode = .rest
    var space = NotchSpace(width: 180, height: 32, midX: 0, top: 0, real: true)
    /// Height available to the full panel, below the camera.
    var room: CGFloat = 480
    /// What the content below the camera measures.
    var content = CGSize.zero

    var flare: CGFloat { mode.open ? 14 : mode == .lip ? 6 : 0 }
    var radius: CGFloat { mode == .full ? 26 : mode.open ? 24 : 10 }
    var size: CGSize {
        guard mode != .rest else { return CGSize(width: space.width, height: space.real ? space.height : 0) }
        return CGSize(width: max(space.width, content.width), height: space.height + content.height)
    }
}

/// The outline of a notch: flush with the top edge, concave where it meets it, round below.
struct NotchShape: Shape {
    var radius: CGFloat, flare: CGFloat
    var animatableData: AnimatablePair<CGFloat, CGFloat> { get { .init(radius, flare) } set { radius = newValue.first; flare = newValue.second } }
    func path(in b: CGRect) -> Path {
        let f = max(0, min(flare, b.height / 2)), l = b.minX + f, r = b.maxX - f, q = max(0, min(radius, (r - l) / 2, b.height - f))
        var p = Path()
        p.move(to: CGPoint(x: b.minX, y: b.minY))
        p.addQuadCurve(to: CGPoint(x: l, y: b.minY + f), control: CGPoint(x: l, y: b.minY))
        p.addLine(to: CGPoint(x: l, y: b.maxY - q))
        p.addCurve(to: CGPoint(x: l + q, y: b.maxY), control1: CGPoint(x: l, y: b.maxY - q * 0.36), control2: CGPoint(x: l + q * 0.36, y: b.maxY))
        p.addLine(to: CGPoint(x: r - q, y: b.maxY))
        p.addCurve(to: CGPoint(x: r, y: b.maxY - q), control1: CGPoint(x: r - q * 0.36, y: b.maxY), control2: CGPoint(x: r, y: b.maxY - q * 0.36))
        p.addLine(to: CGPoint(x: r, y: b.minY + f))
        p.addQuadCurve(to: CGPoint(x: b.maxX, y: b.minY), control: CGPoint(x: r, y: b.minY))
        p.closeSubpath()
        return p
    }
}

/// One surface that changes shape. Everything it shows sits below the camera; nothing is placed beside it.
struct NotchSurface: View {
    @Bindable var state: AppState
    @Bindable var nav: PanelNav
    @Bindable var model: NotchModel
    var act: NotchActions
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let size = model.size, outer = size.width + model.flare * 2
        let grow: Animation = still ? .easeOut(duration: 0.16) : model.mode.open ? Motion.arrive : Motion.settle
        ZStack(alignment: .top) { body(shape); words(shape, outer, size.height) }
            .frame(width: outer, height: size.height, alignment: .top)
            .opacity(model.space.real || model.mode != .rest ? 1 : 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .animation(grow, value: size)
            .animation(still ? nil : Motion.settle, value: model.flare)
            .environment(\.ground, .black).environment(\.colorScheme, .dark).foregroundStyle(Tone.ink)
    }
    private var shape: NotchShape { NotchShape(radius: model.radius, flare: model.flare) }
    private func body(_ shape: NotchShape) -> some View {
        shape.fill(.black)
            .shadow(color: .black.opacity(model.mode.open ? 0.32 : 0), radius: 12, y: 6)
            .contentShape(shape).onTapGesture { act.press() }
            .accessibilityHidden(true)
    }
    private func words(_ shape: NotchShape, _ width: CGFloat, _ height: CGFloat) -> some View {
        ZStack(alignment: .top) {
            content.fixedSize(horizontal: true, vertical: true)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { act.measured($0) }
        }
        .padding(.top, model.space.height)
        .frame(width: width, height: height, alignment: .top)
        .clipShape(shape)
    }

    private var swap: AnyTransition {
        still ? .opacity : .asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.92, anchor: .top)).animation(.easeOut(duration: 0.24).delay(0.06)), removal: .opacity.animation(.easeOut(duration: 0.09)))
    }
    @ViewBuilder private var content: some View {
        switch model.mode {
        case .rest: Color.clear.frame(width: model.space.width, height: 0)
        case .lip: NotchLip(state: state, width: model.space.width).transition(.opacity)
        case .card(let id): NotchCard(state: state, nav: nav, runID: id, act: act).id(id).transition(swap)
        case .glance: NotchGlance(state: state, nav: nav, act: act).transition(swap)
        case .full: PanelView(state: state, nav: nav).frame(width: Metric.panelWidth, height: model.room).transition(swap)
        }
    }
}

/// What the surface can ask its controller to do.
@MainActor struct NotchActions {
    var press: () -> Void = {}
    var measured: (CGSize) -> Void = { _ in }
    var full: (String?) -> Void = { _ in }
    var close: () -> Void = {}
}

// MARK: - Contents

/// A thread that moves when the command prints something, and only then.
struct NotchThread: View {
    var tint: Color
    var activity: Date?
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var plucked: Date?
    private let ring: TimeInterval = 1.1
    private func wave(_ s: CGSize, _ age: TimeInterval) -> Path {
        let left = max(0, 1 - age / ring), amp = Double(s.height) * 0.42 * left * left, mid = Double(s.height) / 2, w = Double(s.width) - 3
        var p = Path()
        for i in 0...24 {
            let k = Double(i) / 24, y = mid + sin(k * 9 + age * 21) * amp * sin(k * .pi), at = CGPoint(x: 1.5 + k * w, y: y)
            if i == 0 { p.move(to: at) } else { p.addLine(to: at) }
        }
        return p
    }
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: plucked == nil)) { t in
            Canvas { c, s in
                let age = plucked.map { t.date.timeIntervalSince($0) } ?? ring
                c.stroke(wave(s, age), with: .color(tint), style: .init(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
            }
        }
        .onChange(of: activity) { _, _ in
            guard !still else { return }
            let now = Date(); plucked = now
            DispatchQueue.main.asyncAfter(deadline: .now() + ring) { if plucked == now { plucked = nil } }
        }
    }
}

struct NotchLip: View {
    var state: AppState
    var width: CGFloat
    var body: some View {
        let waiting = state.attentionRuns.filter(\.needsAttention), running = state.runs.filter { $0.state == .running }
        HStack(spacing: 9) {
            ForEach(waiting.prefix(4)) { StateShape(state: $0.state).fill(Tone.of($0.state)).frame(width: 12, height: 12) }
            ForEach(Array(running.prefix(3).enumerated()), id: \.element.id) { i, r in
                NotchThread(tint: Tone.flare[i % 3], activity: r.lastOutputAt).frame(maxWidth: running.count == 1 ? 84 : 34)
            }
        }
        .padding(.horizontal, 20).frame(width: width, height: waiting.isEmpty ? 11 : 20)
        .animation(Motion.quick, value: waiting.map(\.id) + running.map(\.id))
        .accessibilityElement(children: .ignore).accessibilityLabel(state.headline.text)
    }
}

/// One run speaking up: what happened, and the few things you might do about it.
struct NotchCard: View {
    var state: AppState
    var nav: PanelNav
    var runID: String
    var act: NotchActions
    var body: some View {
        if let run = state.run(runID) {
            let ask = run.state == .needsInput ? state.answerRequest(for: run.id) : nil
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    StateBadge(state: run.state)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Say.title(run, name: state.name(run))).font(.title).lineLimit(1)
                        if ask == nil { Text(Say.note(run, history: state.history(for: run.id))).font(.bodyText).foregroundStyle(Tone.soft).lineLimit(2).frame(maxWidth: 330, alignment: .leading).fixedSize(horizontal: false, vertical: true) }
                        else { Text("\(run.provider?.displayName ?? "Agent") is waiting for an answer").font(.bodyText).foregroundStyle(Tone.soft) }
                    }
                }
                .frame(maxWidth: 390, alignment: .leading).accessibilityElement(children: .combine)
                if let ask {
                    Text(ask.message).font(.output).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 12).padding(.vertical, 9).frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Tone.raised))
                }
                HStack(spacing: 7) {
                    if let ask {
                        Button("Allow once") { state.answer(ask.id, allow: true); act.close() }.buttonStyle(ActionButtonStyle(prominent: true, large: true))
                        Button("Deny") { state.answer(ask.id, allow: false); act.close() }.buttonStyle(ActionButtonStyle(large: true))
                        Spacer(minLength: 0)
                        Button(state.returnTitle(for: run)) { state.returnToWork(run.id); act.close() }.buttonStyle(ActionButtonStyle(large: true))
                    } else if run.needsAttention {
                        let compare = run.state == .failed && state.history(for: run.id)?.lastPass != nil
                        if compare { Button("What changed?") { act.full(run.id) }.buttonStyle(ActionButtonStyle(prominent: true, large: true)) }
                        Button(state.returnTitle(for: run)) { state.returnToWork(run.id); act.close() }.buttonStyle(ActionButtonStyle(prominent: !compare, large: true))
                        Button("Mark seen") { state.acknowledge(run.id); act.close() }.buttonStyle(ActionButtonStyle(large: true))
                    }
                }
            }
            .fixedSize(horizontal: ask == nil, vertical: true).padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 18).frame(minWidth: 300, maxWidth: ask == nil ? nil : 440, alignment: .leading)
        }
    }
}

/// The pointer is resting on the notch: the state of everything, in one look.
struct NotchGlance: View {
    var state: AppState
    var nav: PanelNav
    var act: NotchActions
    var body: some View {
        let live = Array((state.attentionRuns.filter(\.needsAttention) + state.runs.filter { $0.state == .running }).prefix(4)), h = state.headline
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                if h.kind == .idle { Mark(size: 30).frame(width: 36) } else { StateBadge(state: Say.state(h)) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(h.kind == .idle ? "All quiet" : h.text).font(.title).lineLimit(1)
                    Text(live.count == 1 ? Say.note(live[0], history: state.history(for: live[0].id)) : h.kind == .idle ? last : summary).font(.bodyText).foregroundStyle(Tone.soft).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if live.count == 1 { Text(Fmt.span(state.elapsed(live[0]))).font(.system(size: 13, weight: .medium, design: .rounded)).monospacedDigit().foregroundStyle(Tone.soft) }
            }
            if live.count > 1 {
                VStack(spacing: 5) {
                    ForEach(live) { r in
                        Button { act.full(r.id) } label: {
                            HStack(spacing: 10) {
                                StateGlyph(state: r.state, size: 14, activity: r.lastOutputAt)
                                Text(state.name(r)).font(.system(size: 12.5, weight: .semibold)).lineLimit(1).layoutPriority(1)
                                Text(r.state == .running ? r.title : Say.note(r, history: nil)).font(.bodyText).foregroundStyle(Tone.soft).lineLimit(1)
                                Spacer(minLength: 0)
                                Text(Fmt.span(state.elapsed(r))).font(.small).monospacedDigit().foregroundStyle(Tone.soft)
                            }
                            .padding(.horizontal, 12).frame(height: 36).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Tone.raised)).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }
            if let c = state.catchUp {
                Button { nav.showingCatchUp = true; act.full(nil) } label: {
                    HStack { Text("While you were out").font(.system(size: 12.5, weight: .semibold)); Text(Say.digest(c)).font(.bodyText).foregroundStyle(Tone.soft).lineLimit(1); Spacer(minLength: 0) }
                        .padding(.horizontal, 12).frame(height: 36).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Tone.raised)).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 18).frame(width: 390, alignment: .leading)
    }
    private var last: String {
        guard let r = state.finishedRuns.max(by: { ($0.endedAt ?? $0.updatedAt) < ($1.endedAt ?? $1.updatedAt) }) else { return "Put tug in front of a command to start" }
        return "\(state.name(r)): \(r.state.label.lowercased()) \(Fmt.ago(r.endedAt ?? r.updatedAt, now: state.now))"
    }
    private var summary: String {
        let need = state.attentionCount, going = state.runs.filter { $0.state == .running }.count
        return [need > 0 ? "\(need) waiting for you" : nil, going > 0 ? "\(going) still running" : nil].compactMap { $0 }.joined(separator: ", ")
    }
}

/// The app's wording for a run, in one place, so the notch, the panel and the menu bar never disagree.
enum Say {
    static func title(_ r: RunRecord, name: String) -> String {
        switch r.state {
        case .needsInput: return "\(name) needs you"
        case .failed: return "\(name) failed"
        case .yourTurn: return "Your turn in \(name)"
        case .succeeded: return "\(name) finished"
        case .running: return "\(name) is running"
        case .unknown: return "\(name): outcome unknown"
        case .cancelled, .ended: return "\(name): \(r.state.label.lowercased())"
        }
    }
    static func note(_ r: RunRecord, history h: RunHistory?) -> String {
        let usual = h?.typicalSeconds.map { ", usually \(Fmt.span($0))" } ?? ""
        switch r.state {
        case .needsInput: return r.inputRequest?.message ?? r.lastEvent
        case .failed: return r.errorLines.first.map { tidy($0.text) } ?? r.resultDescription
        case .yourTurn: return "\(r.provider?.displayName ?? r.toolName ?? "The agent") finished its turn"
        case .succeeded: return "\(r.title): \(Fmt.span(r.elapsed))\(usual)"
        case .running: return usual.isEmpty ? r.title : "\(r.title)\(usual)"
        default: return r.resultDescription
        }
    }
    /// A printed line without the reporter's own tick marks and timings. The record keeps the original.
    static func tidy(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: #"^[✖✗✘×❌●•]\s*"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s*\([\d.,]+ ?m?s\)$"#, with: "", options: .regularExpression)
        return t.isEmpty ? s : t
    }
    static func digest(_ c: CatchUp) -> String {
        [c.failed.isEmpty ? nil : "\(c.failed.count) failed", c.needsYou.isEmpty ? nil : "\(c.needsYou.count) waiting", c.finished.isEmpty ? nil : "\(c.finished.count) finished"].compactMap { $0 }.joined(separator: ", ")
    }
    static func state(_ h: Headline) -> RunState {
        switch h.kind {
        case .needsInput: return .needsInput
        case .failed: return .failed
        case .yourTurn: return .yourTurn
        case .unknown: return .unknown
        case .running: return .running
        case .succeeded, .idle: return .succeeded
        }
    }
}

extension AppState {
    /// The user's label for a project if there is one, else its folder name.
    func name(_ r: RunRecord) -> String { settings.projects[r.projectPath]?.label ?? r.projectName }
}
