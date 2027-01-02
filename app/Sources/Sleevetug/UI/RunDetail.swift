import SwiftUI
import TugCore

/// One run, told in order: what it was, how it ended, what it said, and the way back.
struct RunDetailView: View {
    @Bindable var state: AppState
    var runID: String
    var compact = false
    var onBack: (() -> Void)? = nil
    var onExpand: (() -> Void)? = nil
    enum Page: String, CaseIterable { case record = "Record", log = "Log" }
    @State private var page: Page = .record
    @State private var jump: Int?
    @State private var confirmStop = false
    @State private var previewAI = false
    @Environment(\.ground) private var ground

    var body: some View {
        if let run = state.run(runID) {
            VStack(alignment: .leading, spacing: 0) {
                top(run)
                Group { if page == .record { record(run) } else { LogPane(state: state, run: run, jump: $jump, inset: compact ? Metric.pad : 24) } }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .background(ground).foregroundStyle(Tone.ink)
            .onChange(of: runID, initial: true) { _, id in page = .record; jump = nil; if state.changes[id] == nil { state.loadChanges(for: id) } }
            .confirmationDialog("Stop \(run.title)?", isPresented: $confirmStop) {
                Button("Stop run", role: .destructive) { state.stop(run.id) }
                Button("Keep running", role: .cancel) {}
            } message: { Text("Sleevetug interrupts the command and every process it started. Anything that ignores the interrupt is ended after a few seconds. The record will say you cancelled it.") }
            .sheet(isPresented: $previewAI) { AIPreview(state: state, runID: run.id, close: { previewAI = false }) }
        }
    }

    private func top(_ run: RunRecord) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 4) {
                if let onBack { Button(action: onBack) { Image(systemName: "chevron.left") }.buttonStyle(IconButtonStyle()).keyboardShortcut("[").accessibilityLabel("Back to all runs").padding(.leading, -8) }
                Text(state.settings.projects[run.projectPath]?.label ?? run.projectName).font(.system(size: 12.5, weight: .semibold))
                Text(Fmt.path(run.directory)).font(.small).foregroundStyle(Tone.soft).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                if let onExpand { Button(action: onExpand) { Image(systemName: "macwindow") }.buttonStyle(IconButtonStyle()).help("Open in window").accessibilityLabel("Open in window") }
                Menu { RunMenu(state: state, run: run, offersReturn: false) } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().frame(width: 28, height: 28).accessibilityLabel("More actions")
            }
            Text(run.kind == .agent ? run.title : run.commandLine)
                .font(.system(size: compact ? 15 : 18, weight: .semibold, design: run.kind == .agent ? .default : .monospaced)).lineLimit(compact ? 3 : 4)
                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                StateGlyph(state: run.state, size: 14, activity: run.lastOutputAt).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2.5 }
                Text(run.resultDescription).fontWeight(.medium).foregroundStyle(Tone.of(run.state)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Text(facts(run)).foregroundStyle(Tone.soft).monospacedDigit().lineLimit(1).layoutPriority(1)
            }.font(.bodyText)
            if let ask = state.answerRequest(for: run.id) { AnswerBox(state: state, ask: ask) }
            HStack(spacing: 6) {
                // Run again, Mark seen and the rest are in the … menu above. Stop stays in reach while something runs.
                Button(state.returnTitle(for: run)) { state.returnToWork(run.id) }.buttonStyle(ActionButtonStyle(prominent: state.answerRequest(for: run.id) == nil)).keyboardShortcut(.return, modifiers: .command)
                if state.canStop(run) { Button("Stop…") { confirmStop = true }.buttonStyle(ActionButtonStyle(destructive: true)).keyboardShortcut(".") }
                Spacer(minLength: 0)
                if run.kind == .command, !compact {
                    Picker("View", selection: $page) { ForEach(Page.allCases, id: \.self) { Text($0.rawValue) } }.pickerStyle(.segmented).labelsHidden().fixedSize()
                }
            }
            if compact, run.kind == .command { Picker("View", selection: $page) { ForEach(Page.allCases, id: \.self) { Text($0.rawValue) } }.pickerStyle(.segmented).labelsHidden().fixedSize() }
            if let r = state.lastReturn, !r.success { Text(r.message).font(.small).foregroundStyle(Tone.fault) }
        }
        .padding(.horizontal, compact ? Metric.pad : 24).padding(.top, compact ? 10 : 18).padding(.bottom, 14)
        .overlay(alignment: .bottom) { Rectangle().fill(Tone.rule).frame(height: 1) }
        .background { Button("") { page = .log }.keyboardShortcut("f").opacity(0).disabled(run.kind == .agent).accessibilityHidden(true) }
        .background { Button("") { state.rerun(run.id) }.keyboardShortcut("r").opacity(0).disabled(!state.canRerun(run) || run.state.isActive).accessibilityHidden(true) }
    }
    private func facts(_ r: RunRecord) -> String { "\(Fmt.clock(r.startedAt)), \(Fmt.span(state.elapsed(r)))" }

    private func record(_ run: RunRecord) -> some View {
        let events = state.events(for: run.id)
        return ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if !run.errorLines.isEmpty {
                    let pair = AnyLayout(compact ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16)) : AnyLayout(HStackLayout(alignment: .top, spacing: 20)))
                    pair {
                        original(run).frame(maxWidth: .infinity, alignment: .topLeading)
                        if state.hasAPIKey || state.explanations[run.id] != nil { interpretation(run).frame(maxWidth: .infinity, alignment: .topLeading) }
                    }
                }
                if case .ready(let c)? = state.changes[run.id] { ChangesView(state: state, changes: c) }
                if !run.relatedFiles.isEmpty { files(run) }
                if let h = state.history(for: run.id), h.outcomes.count > 1 { HistoryView(state: state, history: h, current: run.id) }
                timeline(run, events)
            }
            .padding(.horizontal, compact ? Metric.pad : 24).padding(.vertical, 18)
        }
    }
    private func heading(_ s: String) -> some View { Text(s).font(.system(size: 13, weight: .semibold, design: .rounded)).accessibilityAddTraits(.isHeader) }

    private func original(_ run: RunRecord) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            heading("What it printed")
            VStack(alignment: .leading, spacing: 0) {
                ForEach(run.errorLines.prefix(8)) { l in
                    Button { jump = l.number; page = .log } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text("\(l.number)").foregroundStyle(Tone.soft).frame(minWidth: 26, alignment: .trailing)
                            Text(l.text).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }.font(.output).padding(.vertical, 3).contentShape(Rectangle())
                    }.buttonStyle(.plain).help("Show line \(l.number) in the log")
                }
            }
            .padding(.vertical, 8).padding(.trailing, 10).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Tone.well))
        }
    }

    @ViewBuilder private func interpretation(_ run: RunRecord) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            switch state.explanations[run.id] {
            case .ready(let e):
                heading("AI interpretation")
                Text(e.text).font(.bodyText).lineSpacing(3).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                Text("Written by \(e.model) (\(e.provider)) at \(Fmt.clock(e.createdAt)). It can be wrong. The printed lines are the record.").font(.small).foregroundStyle(Tone.soft).fixedSize(horizontal: false, vertical: true)
            case .loading:
                heading("AI interpretation")
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Asking \(state.settings.ai.provider.displayName)").font(.bodyText).foregroundStyle(Tone.soft) }
            case .failed(let m):
                heading("AI interpretation")
                Text(m).font(.bodyText).foregroundStyle(Tone.fault).fixedSize(horizontal: false, vertical: true)
                Button("Try again") { previewAI = true }.buttonStyle(ActionButtonStyle())
            case nil:
                if state.hasAPIKey {
                    heading("AI interpretation")
                    Text("Send the end of this log to \(state.settings.ai.provider.displayName) for a suggested cause. You see the exact text first.").font(.bodyText).foregroundStyle(Tone.soft).fixedSize(horizontal: false, vertical: true)
                    Button("Review and explain…") { previewAI = true }.buttonStyle(ActionButtonStyle())
                }
            }
        }
    }

    private func files(_ run: RunRecord) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            heading("Files it mentioned")
            ForEach(run.relatedFiles.prefix(8)) { f in
                Button { state.openFile(f) } label: {
                    HStack(spacing: 6) {
                        Text((f.path as NSString).lastPathComponent + (f.line.map { ":\($0)" } ?? "")).font(.output).underline(color: Tone.trace)
                        Text(Fmt.path((f.path as NSString).deletingLastPathComponent)).font(.small).foregroundStyle(Tone.soft).lineLimit(1).truncationMode(.middle)
                    }.frame(height: 22).contentShape(Rectangle())
                }.buttonStyle(.plain).help("Open \(f.path)")
            }
        }
    }

    private func timeline(_ run: RunRecord, _ events: [RunEvent]) -> some View {
        let now = run.endedAt ?? state.now
        let axis = TraceAxis(span: max(1, now.timeIntervalSince(run.startedAt)))
        return VStack(alignment: .leading, spacing: 10) {
            heading("What happened")
            VStack(spacing: 4) {
                TraceStrip(run: run, axis: axis, now: now, events: events, height: 14)
                HStack { Text(Fmt.clockSeconds(run.startedAt)); Spacer(); Text(run.endedAt.map(Fmt.clockSeconds) ?? "now") }.font(.system(size: 11)).foregroundStyle(Tone.soft).monospacedDigit()
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(events.suffix(200)) { e in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(Fmt.clockSeconds(e.time)).monospacedDigit().foregroundStyle(Tone.soft).frame(width: 82, alignment: .leading)
                        Text(e.message).font(e.kind == .output || e.kind == .error ? .output : .small)
                            .foregroundStyle(e.kind == .error ? Tone.fault : e.kind == .needsInput ? Tone.request : e.kind == .output ? Tone.soft : Tone.ink)
                            .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                        Spacer(minLength: 0)
                    }.font(.small).padding(.vertical, 4)
                }
            }
        }
    }
}

struct AIPreview: View {
    var state: AppState
    var runID: String
    var close: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("This text will be sent to \(state.settings.ai.effectiveBaseURL)").font(.system(size: 14, weight: .semibold))
            Text("Values that look like secrets are replaced before you see it. Check it anyway.").font(.bodyText).foregroundStyle(Tone.soft)
            ScrollView { Text(state.explanationRequestPreview(for: runID)).font(.output).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(12) }
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Tone.well)).frame(height: 260)
            HStack { Spacer(); Button("Cancel", action: close).buttonStyle(ActionButtonStyle()).keyboardShortcut(.cancelAction); Button("Send and explain") { state.explain(runID); close() }.buttonStyle(ActionButtonStyle(prominent: true)).keyboardShortcut(.defaultAction) }
        }.padding(20).frame(width: 420).background(Tone.ground).foregroundStyle(Tone.ink)
    }
}
