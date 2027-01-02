import SwiftUI
import TugCore
import TugLive

/// What differs between this failure and the last time the same command passed.
struct ChangesView: View {
    var state: AppState
    var changes: ChangesSincePass
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 13, weight: .semibold, design: .rounded)).accessibilityAddTraits(.isHeader)
            if let why = changes.reason { note(why) }
            else {
                if let d = changes.passDate { note("It passed \(Fmt.ago(d, now: state.now))\(changes.passSHA.map { ", on \($0.prefix(7))" } ?? "").") }
                if !changes.commits.isEmpty {
                    rows(changes.commits.prefix(8).map { (String($0.sha.prefix(7)), $0.subject) }, more: changes.commits.count - 8, extra: changes.commitsTruncated)
                }
                if !changes.files.isEmpty {
                    rows(changes.files.prefix(6).map { f in (f.added.map { "+\($0) −\(f.removed ?? 0)" } ?? "binary", f.path) }, more: changes.files.count - 6, extra: false)
                }
            }
            if !changes.uncommitted.isEmpty {
                note("Not committed when it ran: " + changes.uncommitted.prefix(4).joined(separator: ", ") + (changes.uncommitted.count > 4 ? " and \(changes.uncommitted.count - 4) more" : ""))
            }
            if let n = changes.note { note(n) }
        }
    }
    private var title: String {
        if changes.reason != nil { return "What changed" }
        if changes.commits.isEmpty { return changes.uncommitted.isEmpty ? "No commits since it last passed" : "Only uncommitted changes since it last passed" }
        return "\(Fmt.count(changes.commits.count, "commit"))\(changes.commitsTruncated ? " or more" : "") since it last passed"
    }
    private func note(_ s: String) -> some View { Text(s).font(.bodyText).foregroundStyle(Tone.soft).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) }
    private func rows(_ r: [(String, String)], more: Int, extra: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(r.enumerated()), id: \.offset) { _, x in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(x.0).foregroundStyle(Tone.signal).frame(minWidth: 58, alignment: .leading)
                    Text(x.1).lineLimit(1).truncationMode(.middle); Spacer(minLength: 0)
                }.font(.output).padding(.vertical, 4)
            }
            if more > 0 { Text("and \(more)\(extra ? "+" : "") more").font(.small).foregroundStyle(Tone.soft).padding(.vertical, 4) }
        }
        .textSelection(.enabled).padding(.horizontal, 12).padding(.vertical, 7).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Tone.well))
    }
}

/// Earlier outcomes of the same command, oldest first.
struct HistoryView: View {
    var state: AppState
    var history: RunHistory
    var current: String
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title).font(.system(size: 13, weight: .semibold, design: .rounded)).accessibilityAddTraits(.isHeader)
            HStack(spacing: 5) {
                ForEach(history.outcomes) { o in
                    StateShape(state: o.state).fill(Tone.of(o.state)).frame(width: 13, height: 13).frame(width: 21, height: 24)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(o.id == current ? Tone.rule : Tone.well))
                        .help("\(o.state.label), \(Fmt.ago(o.startedAt, now: state.now)), \(Fmt.span(o.seconds))").accessibilityLabel(o.state.label)
                }
            }
            Text(detail).font(.bodyText).foregroundStyle(Tone.soft).fixedSize(horizontal: false, vertical: true)
        }
    }
    private var title: String { history.flaky ? "Probably flaky" : "Last \(history.outcomes.count) runs" }
    private var detail: String {
        let counts = "\(Fmt.count(history.passes, "pass", "passes")), \(Fmt.count(history.failures, "failure"))"
        let usual = history.typicalSeconds.map { ". A pass usually takes \(Fmt.span($0))" } ?? ""
        return (history.flaky ? "The same code has both passed and failed. " : "") + counts + usual + "."
    }
}

/// The whole request, and the two answers it accepts.
struct AnswerBox: View {
    var state: AppState
    var ask: AnswerRequest
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(ask.message).font(.output).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            AnswerButtons(state: state, ask: ask)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Tone.raised))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Tone.request.opacity(0.5), lineWidth: 1))
    }
}

/// Deny and Allow once. Allow does nothing for a moment after it appears, because a card can arrive under a
/// pointer that was about to click something else. Neither has a key: answering takes a deliberate click.
struct AnswerButtons: View {
    var state: AppState
    var ask: AnswerRequest
    var large = false
    var done: () -> Void = {}
    @State private var armed = false
    var body: some View {
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            Button("Deny") { state.answer(ask.id, allow: false); done() }.buttonStyle(ActionButtonStyle(large: large))
            Button("Allow once") { state.answer(ask.id, allow: true); done() }.buttonStyle(ActionButtonStyle(prominent: true, large: large)).disabled(!armed)
        }
        .task(id: ask.id) {
            armed = false
            try? await Task.sleep(for: .seconds(0.8))
            if !Task.isCancelled { armed = true }
        }
    }
}

/// What happened between leaving and coming back.
struct CatchUpView: View {
    var state: AppState
    var nav: PanelNav
    @Environment(\.ground) private var ground
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Button { nav.showingCatchUp = false } label: { Image(systemName: "chevron.left") }.buttonStyle(IconButtonStyle()).keyboardShortcut("[").accessibilityLabel("Back to all runs").padding(.leading, -8)
                Spacer()
                if state.catchUp != nil { Button("Done") { state.dismissCatchUp(); nav.showingCatchUp = false }.buttonStyle(ActionButtonStyle(prominent: true)) }
            }.padding(.horizontal, Metric.pad).padding(.top, 12)
            if let c = state.catchUp {
                VStack(alignment: .leading, spacing: 3) {
                    Text("While you were out").font(.headline1).tracking(-0.2).accessibilityAddTraits(.isHeader)
                    Text("\(Fmt.clock(c.from)) to \(Fmt.clock(c.to)). \(Say.digest(c)).").font(.bodyText).foregroundStyle(Tone.soft)
                }.padding(.horizontal, Metric.pad).padding(.top, 8).padding(.bottom, 12)
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        group("Waiting for you", c.needsYou); group("Failed", c.failed); group("Finished", c.finished); group("Still running", c.running)
                    }.padding(.horizontal, Metric.pad - 8).padding(.bottom, 18)
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("You haven’t missed anything").font(.headline1)
                    Text("When you lock the screen or step away for a while, whatever finishes, fails or asks for you is listed here.").font(.bodyText).foregroundStyle(Tone.soft).fixedSize(horizontal: false, vertical: true)
                }.padding(Metric.pad)
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(ground).foregroundStyle(Tone.ink)
    }
    @ViewBuilder private func group(_ t: String, _ items: [CatchUp.Item]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(t).font(.system(size: 12.5, weight: .semibold, design: .rounded)).padding(.horizontal, 8).padding(.bottom, 4).accessibilityAddTraits(.isHeader)
                ForEach(items) { i in CatchUpRow(item: i, now: state.now) { nav.showingCatchUp = false; nav.detailID = i.id } }
            }
        }
    }
}

private struct CatchUpRow: View {
    var item: CatchUp.Item
    var now: Date
    var open: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: open) {
            HStack(spacing: 11) {
                StateBadge(state: item.state, size: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(item.project): \(item.title)").font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                    Text(item.times.map { "\(item.message), \($0) runs" } ?? item.message).font(.small).foregroundStyle(Tone.soft).lineLimit(1)
                }
                Spacer(minLength: 0)
                Text(item.waitingSeconds.map { "\(Fmt.span($0))" } ?? Fmt.clock(item.at)).font(.small).monospacedDigit().foregroundStyle(Tone.soft)
            }
            .padding(.horizontal, 8).padding(.vertical, 7).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(hover ? Tone.rule.opacity(0.4) : .clear)).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hover = $0 }
    }
}
