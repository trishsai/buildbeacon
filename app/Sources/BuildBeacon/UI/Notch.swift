import AppKit
import SwiftUI
import BeaconCore

/// A live indicator that wraps the notch, or hangs from the menu bar where there is none.
/// It carries the same single fact and the same action as the menu bar item.
struct NotchView: View {
    var state: AppState
    var notch: CGFloat      // 0 when the display has none
    var height: CGFloat
    var open: () -> Void
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var hover = false
    var body: some View {
        let run = state.headline.runID.flatMap { state.run($0) } ?? state.activeRuns.first
        VStack(spacing: 0) {
            if let run {
                Button(action: open) {
                    HStack(spacing: 0) {
                        HStack(spacing: 7) {
                            StateGlyph(state: run.state, size: 11, activity: run.lastOutputAt)
                            Text(state.settings.projects[run.projectPath]?.label ?? run.projectName).lineLimit(1)
                        }.frame(width: side, alignment: notch > 0 ? .trailing : .leading).padding(.trailing, notch > 0 ? 10 : 0)
                        Color.clear.frame(width: notch, height: 1)
                        Text(right(run)).monospacedDigit().lineLimit(1).foregroundStyle(run.state == .running ? Tone.soft : Tone.of(run.state)).frame(width: side, alignment: notch > 0 ? .leading : .trailing).padding(.leading, notch > 0 ? 10 : 0)
                    }
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(Tone.ink)
                    .padding(.horizontal, 14).frame(height: height)
                    .background(UnevenRoundedRectangle(bottomLeadingRadius: 12, bottomTrailingRadius: 12, style: .continuous).fill(.black))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).onHover { hover = $0 }.help(run.title)
                .accessibilityLabel("\(run.projectName): \(run.resultDescription). Open BuildBeacon")
                .transition(still ? .opacity : .move(edge: .top))
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .top).environment(\.colorScheme, .dark)
        .animation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.28), value: run?.id)
        .animation(.easeOut(duration: 0.2), value: run?.state)
    }
    private var side: CGFloat { notch > 0 ? 104 : 116 }
    private func right(_ r: RunRecord) -> String {
        r.state == .running ? (state.activeRuns.count > 1 ? "\(state.activeRuns.count) running" : Fmt.span(state.elapsed(r))) : r.state.label
    }
}
