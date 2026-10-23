import SwiftUI
import BeaconCore

/// One clock shared by every run on screen. The right edge is always "now".
struct TraceAxis: Equatable {
    var span: TimeInterval
    static let steps: [TimeInterval] = [120, 300, 900, 1800, 3600, 7200, 14400, 28800, 86400]
    init(span: TimeInterval) { self.span = span }
    init(runs: [RunRecord], now: Date) {
        let relevant = runs.filter { $0.state.isActive || $0.needsAttention || now.timeIntervalSince($0.endedAt ?? $0.updatedAt) < 900 }
        let oldest = relevant.map { now.timeIntervalSince($0.startedAt) }.max() ?? 0
        span = Self.steps.first { $0 >= oldest * 1.04 } ?? 86400
    }
    var label: String { span < 3600 ? "\(Int(span / 60)) min ago" : "\(Int(span / 3600)) h ago" }
    func x(_ d: Date, _ now: Date, _ w: CGFloat) -> CGFloat { w * (1 - CGFloat(now.timeIntervalSince(d) / span)) }
}

/// A run drawn against the shared clock: when it started, when it stopped, and how long it has been waiting for you.
struct TraceStrip: View {
    var run: RunRecord
    var axis: TraceAxis
    var now: Date
    var events: [RunEvent] = []
    var height: CGFloat = 8
    var body: some View {
        Canvas { c, s in
            let mid = s.height / 2, end = run.endedAt ?? now
            var base = Path(); base.move(to: CGPoint(x: 0, y: mid)); base.addLine(to: CGPoint(x: s.width, y: mid))
            c.stroke(base, with: .color(Tone.rule), lineWidth: 1)
            let x0 = max(0, axis.x(run.startedAt, now, s.width)), x1 = min(s.width, axis.x(end, now, s.width))
            guard x1 > 0 else { return }
            let waiting = run.state == .needsInput || run.state == .yourTurn
            let xw = waiting ? max(x0, axis.x(run.stateChangedAt, now, s.width)) : x1
            let tone: Color = run.state == .running ? Tone.signal : Tone.trace
            func bar(_ a: CGFloat, _ b: CGFloat) -> Path { Path(roundedRect: CGRect(x: a, y: mid - 1.75, width: max(3, b - a), height: 3.5), cornerRadius: 1.75) }
            c.fill(bar(x0, xw), with: .color(tone))
            if waiting { // hatched: time passing without work
                var hatch = Path(); var x = xw + 3
                while x < x1 { hatch.move(to: CGPoint(x: x, y: mid + 3)); hatch.addLine(to: CGPoint(x: x + 2.5, y: mid - 3)); x += 4.5 }
                c.stroke(hatch, with: .color(run.state == .needsInput ? Tone.request : Tone.trace), lineWidth: 1.3)
            }
            for e in events where e.kind != .output && e.kind != .started {
                let x = axis.x(e.time, now, s.width); guard x >= 0, x <= s.width else { continue }
                c.fill(Path(CGRect(x: x - 0.5, y: 0, width: 1, height: s.height)), with: .color(e.kind == .error ? Tone.fault : e.kind == .needsInput ? Tone.request : Tone.soft))
            }
            if run.state == .failed { c.fill(Path(roundedRect: CGRect(x: x1 - 3, y: mid - 4, width: 3, height: 8), cornerRadius: 1), with: .color(Tone.fault)) }
        }
        .frame(height: height).accessibilityHidden(true)
    }
}

struct TraceScale: View {
    var axis: TraceAxis
    var body: some View {
        HStack { Text(axis.label); Spacer(); Text("now") }
            .font(.system(size: 11)).foregroundStyle(Tone.soft).monospacedDigit().accessibilityHidden(true)
    }
}
