import AppKit
import Observation
import SwiftUI
import TugCore
import TugLive

extension ScreenShape {
    static func of(_ s: NSScreen) -> ScreenShape {
        of(frame: s.frame, safeTop: s.safeAreaInsets.top, left: s.auxiliaryTopLeftArea, right: s.auxiliaryTopRightArea, menuBar: s.frame.maxY - s.visibleFrame.maxY)
    }
}

@Observable @MainActor final class NotchModel {
    /// Always one black shape: on a notch it grows out of the notch, on a Dynamic Island out of the island.
    enum Mode: Equatable {
        case rest               // nothing of ours to see
        case lip                // something is going on, said in a glyph and two words
        case card(String)       // one run has something to say
        case glance             // the pointer is resting on it
        case full               // the whole panel
        var open: Bool { self != .rest && self != .lip }
    }
    var mode: Mode = .rest
    var space = ScreenShape(cutout: .notch, width: 180, height: 32, midX: 0, top: 0)
    /// Height available to the full panel, below the camera.
    var room: CGFloat = 480
    /// What the content below the camera measures.
    var content = CGSize.zero

    var island: Bool { space.cutout == .island }
    var flare: CGFloat { island ? 0 : mode.open ? 14 : mode == .lip ? 6 : 0 }
    var radius: CGFloat {
        if island { return mode.open ? (mode == .full ? 30 : 28) : space.pill / 2 }
        return mode == .full ? 26 : mode.open ? 24 : 10
    }
    var size: CGSize {
        switch mode {
        case .rest: return CGSize(width: space.width, height: island ? space.pill : space.cutout == .notch ? space.height : 0)
        // Beside an island, not below it.
        case .lip where island: return CGSize(width: max(space.width, content.width), height: space.pill)
        default: return CGSize(width: max(space.width, content.width), height: space.band + content.height)
        }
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

/// A notch's outline, or, under a Dynamic Island, a floating one that is round on every side.
struct SurfaceShape: Shape {
    var radius: CGFloat, flare: CGFloat, floating: Bool
    var animatableData: AnimatablePair<CGFloat, CGFloat> { get { .init(radius, flare) } set { radius = newValue.first; flare = newValue.second } }
    func path(in b: CGRect) -> Path {
        floating ? Path(roundedRect: b, cornerRadius: max(0, min(radius, b.height / 2, b.width / 2)), style: .continuous)
            : NotchShape(radius: radius, flare: flare).path(in: b)
    }
}

/// One surface that changes shape. On a notch everything sits below the camera. Under an island the open shapes
/// do too, which leaves the top of the shape to the island and to whatever macOS is showing in it.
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
            .opacity(model.mode != .rest || model.space.cutout == .notch ? 1 : 0)
            .padding(.top, model.space.drop)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .animation(grow, value: size)
            .animation(still ? nil : Motion.settle, value: model.flare)
            .environment(\.ground, .black).environment(\.colorScheme, .dark).foregroundStyle(Tone.ink)
    }
    private var shape: SurfaceShape { SurfaceShape(radius: model.radius, flare: model.flare, floating: model.island) }
    private func body(_ shape: SurfaceShape) -> some View {
        shape.fill(.black)
            // The same faint line macOS puts round the island, so it reads on a black desktop.
            .overlay { if model.island { shape.stroke(.white.opacity(0.12), lineWidth: 1) } }
            .shadow(color: .black.opacity(model.mode.open ? 0.32 : 0), radius: 12, y: 6)
            .contentShape(shape).onTapGesture { act.press() }
            .accessibilityHidden(true)
    }
    private func words(_ shape: SurfaceShape, _ width: CGFloat, _ height: CGFloat) -> some View {
        ZStack(alignment: .top) {
            content.fixedSize(horizontal: true, vertical: true)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { act.measured($0) }
        }
        .padding(.top, model.island && model.mode == .lip ? 0 : model.space.band)
        .frame(width: width, height: height, alignment: .top)
        .clipShape(shape)
    }

    private var swap: AnyTransition {
        still ? .opacity : .asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.92, anchor: .top)).animation(.easeOut(duration: 0.24).delay(0.06)), removal: .opacity.animation(.easeOut(duration: 0.09)))
    }
    @ViewBuilder private var content: some View {
        switch model.mode {
        case .rest: Color.clear.frame(width: model.space.width, height: 0)
        case .lip: NotchLip(state: state, space: model.space).transition(.opacity)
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

/// The compact state: one symbol and the words for it. Under a notch, or either side of an island the way
/// macOS lays out a compact Live Activity. With an island this only stands in when there is no Live Activity.
struct NotchLip: View {
    var state: AppState
    var space: ScreenShape
    private let flank: CGFloat = 84
    var body: some View {
        if let b = state.brief() {
            Group {
                if space.cutout == .island {
                    HStack(spacing: 0) {
                        sign(b).frame(width: flank)
                        Color.clear.frame(width: space.width)
                        words(b).frame(width: flank)
                    }
                    .frame(height: space.pill)
                } else {
                    HStack(spacing: 8) { sign(b); words(b) }.padding(.horizontal, 18).frame(minWidth: space.width).frame(height: 24)
                }
            }
            .animation(Motion.quick, value: b.short)
            .accessibilityElement(children: .ignore).accessibilityLabel(b.title)
        }
    }
    @ViewBuilder private func sign(_ b: Brief) -> some View {
        if b.state == .running {
            Mark(size: 18)
        } else {
            StateShape(state: b.state).fill(Tone.of(b.state)).frame(width: 12, height: 12)
        }
    }
    private func words(_ b: Brief) -> some View {
        Text(b.since.map { Fmt.span(state.now.timeIntervalSince($0)) } ?? b.short)
            .font(.system(size: 12, weight: .semibold, design: .rounded)).monospacedDigit().lineLimit(1)
            .foregroundStyle(b.state == .running ? Tone.ink : Tone.of(b.state))
    }
}

/// One run speaking up: what happened, the one thing you would most likely do, and the rest behind "…".
struct NotchCard: View {
    var state: AppState
    var nav: PanelNav
    var runID: String
    var act: NotchActions
    var body: some View {
        if let run = state.run(runID) {
            let ask = run.state == .needsInput ? state.answerRequest(for: run.id) : nil
            let compare = run.state == .failed && state.history(for: run.id)?.lastPass != nil
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    StateBadge(state: run.state)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Say.title(run, name: state.name(run))).font(.title).lineLimit(1)
                        Text(ask == nil ? Say.note(run, history: state.history(for: run.id)) : "\(run.provider?.displayName ?? "Agent") is waiting for an answer")
                            .font(.bodyText).foregroundStyle(Tone.soft).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
                    MoreMenu {
                        if ask != nil { Button("Answer in the terminal") { state.returnToWork(run.id); act.close() } }
                        else if compare || !run.needsAttention { Button(state.returnTitle(for: run)) { state.returnToWork(run.id); act.close() } }
                        Button("Show details") { act.full(run.id) }
                        if run.needsAttention && ask == nil { Button("Mark seen") { state.acknowledge(run.id); act.close() } }
                    }
                }
                if let ask {
                    Text(ask.message).font(.output).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 12).padding(.vertical, 9).frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Tone.raised))
                    AnswerButtons(state: state, ask: ask, large: true, done: act.close)
                } else if run.needsAttention {
                    HStack {
                        Spacer(minLength: 0)
                        if compare { Button("What changed?") { act.full(run.id) }.buttonStyle(ActionButtonStyle(prominent: true, large: true)) }
                        else { Button(state.returnTitle(for: run)) { state.returnToWork(run.id); act.close() }.buttonStyle(ActionButtonStyle(prominent: true, large: true)) }
                    }
                }
            }
            .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 16).frame(width: 400, alignment: .leading)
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
    func brief(attentionFor: TimeInterval? = nil) -> Brief? { Brief.of(runs, now: now, attentionFor: attentionFor, name: { name($0) }) }
    /// The user's label for a project if there is one, else its folder name.
    func name(_ r: RunRecord) -> String { settings.projects[r.projectPath]?.label ?? r.projectName }
}
