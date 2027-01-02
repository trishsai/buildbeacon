import SwiftUI
import WidgetKit
import TugCore
import TugLive
#if os(macOS) && compiler(>=6.4) && canImport(ActivityKit, _version: 313)
import ActivityKit

private func stateColor(_ s: RunState) -> Color {
    let v = StateColor.dark(s)
    return Color(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255)
}

/// The state's own silhouette, so colour is never the only signal. A running job wears the mark instead of a dot.
private struct Symbol: View {
    var state: RunState
    var size: CGFloat
    var body: some View {
        Group {
            if state == .running {
                let r = CGRect(x: 0, y: 0, width: size, height: size)
                ZStack {
                    MarkShape.stem(r).stroke(stateColor(.running), style: .init(lineWidth: size * 0.16, lineCap: .round, lineJoin: .round))
                    MarkShape.bar(r).stroke(Color(red: 1, green: 0.56, blue: 0.72), style: .init(lineWidth: size * 0.14, lineCap: .round, lineJoin: .round))
                }
            } else {
                StateShape(state: state).fill(stateColor(state))
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel("Sleevetug: \(state.label)")
    }
}

/// A clock while one job runs; otherwise the two or three words.
private struct Aside: View {
    var brief: Brief
    var width: CGFloat
    var body: some View {
        if let since = brief.since {
            Text(timerInterval: since...since.addingTimeInterval(8 * 3600), countsDown: false)
                .monospacedDigit().multilineTextAlignment(.trailing).frame(maxWidth: width, alignment: .trailing)
                .accessibilityLabel("Running time")
        } else {
            Text(brief.short).lineLimit(1)
        }
    }
}

private struct Detail: View {
    var brief: Brief
    var stale: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(brief.title).font(.system(size: 15, weight: .semibold, design: .rounded)).lineLimit(1)
            Text(stale ? "Not updating. Open Sleevetug." : brief.detail).font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
            if let also = brief.also { Text(also).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary).lineLimit(1) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// What macOS shows where there is no island: the menu bar's expanded view and the banner.
private struct Banner: View {
    var brief: Brief
    var stale: Bool
    var body: some View {
        HStack(spacing: 12) {
            Symbol(state: brief.state, size: 28)
            Detail(brief: brief, stale: stale)
            if brief.since != nil { Aside(brief: brief, width: 70).font(.system(size: 13, weight: .medium, design: .rounded)) }
        }
        .padding(14).foregroundStyle(.white)
    }
}

/// No buttons: an approval is answered in the app, where the whole request can be read first.
@available(macOS 27.3, *)
private struct RunsLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TugAttributes.self) { context in
            Banner(brief: context.state, stale: context.isStale)
                .activityBackgroundTint(.black)
                .widgetURL(context.state.url)
        } dynamicIsland: { context in
            let b = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Symbol(state: b.state, size: 24).padding(.leading, 10)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Aside(brief: b, width: 70).font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundStyle(stateColor(b.state)).padding(.trailing, 10)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    // The island's bottom corners are very round, so the last line needs room from them.
                    Detail(brief: b, stale: context.isStale).padding(.horizontal, 14).padding(.bottom, 6)
                }
            } compactLeading: {
                Symbol(state: b.state, size: 15)
            } compactTrailing: {
                Aside(brief: b, width: 46).font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundStyle(stateColor(b.state))
            } minimal: {
                Symbol(state: b.state, size: 15)
            }
            .widgetURL(b.url)
            .keylineTint(stateColor(b.state))
        }
    }
}

@main struct SleevetugLiveBundle: WidgetBundle {
    var body: some Widget {
        if #available(macOS 27.3, *) { RunsLiveActivity() }
    }
}
#else
// Built with an SDK that has no ActivityKit for macOS: build-app.sh leaves this out of the app.
@main enum SleevetugLiveStub { static func main() {} }
#endif
