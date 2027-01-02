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

private func rgb(_ v: UInt32) -> Color { Color(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255) }

/// The app's dark buttons: blush on ink for the one that allows, a quiet fill for the rest.
private struct Pill: View {
    var title: String
    var prominent = false
    var enabled = true
    var body: some View {
        Text(title).font(.system(size: 13, weight: .semibold, design: .rounded)).lineLimit(1)
            .frame(maxWidth: .infinity).frame(height: 30)
            .foregroundStyle(prominent ? rgb(0x1E1738) : rgb(0xF8F1FB))
            .background(Capsule(style: .continuous).fill(prominent ? rgb(0xF8F1FB) : rgb(0x31284F)))
            .opacity(enabled ? 1 : 0.4)
            .contentShape(Capsule())
    }
}

/// What an agent is asking, and what can be done about it from here.
///
/// The buttons are links. Buttons that run an App Intent are only delivered to an app signed with an Apple team,
/// which this one isn't.
private struct AskView: View {
    var brief: Brief
    var ask: Brief.Ask
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let text = ask.text {
                // Never truncated: the app only sends a request that fits (IslandText).
                Text(text).font(.system(size: 13, design: .monospaced)).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading).privacySensitive()
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(rgb(0x1E1738)))
            } else {
                Text(ask.token != nil ? "Too long to show here. Read it all before you answer." : ask.who == nil ? brief.title : brief.detail)
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary).lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 8) {
                if let token = ask.token {
                    Link(destination: DeepLink.answerURL(token: token, allow: false)) { Pill(title: "Deny") }
                }
                if let token = ask.token, ask.text != nil {
                    // Not a link until it is armed, so an early click does nothing at all.
                    if ask.armed {
                        Link(destination: DeepLink.answerURL(token: token, allow: true)) { Pill(title: "Allow once", prominent: true) }
                    } else {
                        Pill(title: "Allow once", prominent: true, enabled: false)
                    }
                } else {
                    Link(destination: brief.url) { Pill(title: ask.token == nil ? "Open" : "Review", prominent: true) }
                }
            }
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

/// The expanded island answers an approval it can show in full; anything else is opened in the app. The banner
/// has neither the request nor buttons.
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
                // Out of date means no buttons: whatever is shown may no longer be what is waiting.
                let ask = context.isStale ? nil : b.ask
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 7) {
                        Symbol(state: b.state, size: ask == nil ? 24 : 16)
                        // Beside the camera, so the request and its buttons get the whole of the island below.
                        if let who = ask?.who { Text(who).font(.system(size: 14, weight: .semibold, design: .rounded)).lineLimit(1) }
                    }
                    .padding(.leading, 10)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Group {
                        if ask != nil { Text(b.also ?? b.short).lineLimit(1) }
                        else { Aside(brief: b, width: 70) }
                    }
                    .font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundStyle(stateColor(b.state)).padding(.trailing, 10)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    // The island's bottom corners are very round, so the last line needs room from them.
                    if let ask {
                        AskView(brief: b, ask: ask).padding(.horizontal, 10).padding(.bottom, 4)
                    } else {
                        Detail(brief: b, stale: context.isStale).padding(.horizontal, 14).padding(.bottom, 6)
                    }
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
