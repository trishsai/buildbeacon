import SwiftUI
import BeaconCore

/// The menu bar surface: one sentence, then the runs, then the few things you can do.
struct PanelView: View {
    @Bindable var state: AppState
    @Bindable var nav: PanelNav
    @Environment(\.accessibilityReduceMotion) private var still
    @FocusState private var focused: Bool

    var body: some View {
        ZStack(alignment: .top) {
            if let id = nav.detailID, state.run(id) != nil {
                RunDetailView(state: state, runID: id, compact: true, onBack: { nav.detailID = nil }, onExpand: { nav.openWindow(id) })
                    .transition(still ? .opacity : .move(edge: .trailing).combined(with: .opacity))
            } else {
                list.transition(still ? .opacity : .move(edge: .leading).combined(with: .opacity))
            }
        }
        .animation(.timingCurve(0.23, 1, 0.32, 1, duration: still ? 0.12 : 0.24), value: nav.detailID)
        .frame(width: Metric.panelWidth).frame(maxHeight: .infinity, alignment: .top)
        .background(Tone.ground).foregroundStyle(Tone.ink)
    }

    private var order: [String] { state.projects.flatMap { $0.runs.map(\.id) } }

    private var list: some View {
        VStack(spacing: 0) {
            header
            if nav.composing { Composer(state: state, done: { id in nav.composing = false; if let id { nav.selected = id } }).padding(.horizontal, Metric.pad).padding(.bottom, 14) }
            if state.runs.isEmpty { empty } else { runs }
            footer
        }
        .focusable().focused($focused).focusEffectDisabled()
        .onAppear { focused = true }
        .onKeyPress(.downArrow) { move(1) }
        .onKeyPress(.upArrow) { move(-1) }
        .onKeyPress(.return) { guard !nav.composing, let s = nav.selected else { return .ignored }; nav.detailID = s; return .handled }
    }

    private func move(_ d: Int) -> KeyPress.Result {
        guard !nav.composing, !order.isEmpty else { return .ignored }
        let i = nav.selected.flatMap { order.firstIndex(of: $0) }
        nav.selected = order[max(0, min(order.count - 1, (i ?? (d > 0 ? -1 : order.count)) + d))]
        return .handled
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            StateGlyph(state: headState, size: 14).opacity(state.headline.kind == .idle ? 0 : 1).frame(width: state.headline.kind == .idle ? 0 : 16).padding(.top, 6)
            VStack(alignment: .leading, spacing: 3) {
                Text(state.headline.text).font(.headline1).tracking(-0.3).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                if let d = state.headline.detail, !d.isEmpty { Text(d).font(.bodyText).foregroundStyle(Tone.soft).lineLimit(2) }
            }
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if state.attentionCount > 1 {
                Button("Mark all seen") { state.acknowledgeAll() }.buttonStyle(ActionButtonStyle())
            }
        }
        .padding(.horizontal, Metric.pad).padding(.top, 16).padding(.bottom, 14)
    }
    private var headState: RunState {
        switch state.headline.kind {
        case .needsInput: return .needsInput
        case .failed: return .failed
        case .yourTurn: return .yourTurn
        case .unknown: return .unknown
        case .running: return .running
        default: return .succeeded
        }
    }

    private var runs: some View {
        let axis = TraceAxis(runs: state.runs, now: state.now)
        return ScrollViewReader { p in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    TraceScale(axis: axis).padding(.leading, Metric.pad + Metric.gutter).padding(.trailing, Metric.pad).padding(.top, 9)
                    ForEach(state.projects) { g in
                        ProjectHeader(state: state, group: g).padding(.top, g.id == state.projects.first?.id ? 4 : 14)
                        ForEach(nav.expanded.contains(g.id) ? g.runs : Array(g.runs.prefix(4))) { r in
                            RunRow(state: state, run: r, axis: axis, selected: nav.selected == r.id) { nav.selected = r.id; nav.detailID = r.id }
                                .id(r.id).transition(still ? .opacity : .opacity.combined(with: .offset(y: -8)))
                        }
                        if g.runs.count > 4 {
                            Button(nav.expanded.contains(g.id) ? "Show fewer" : "Show \(g.runs.count - 4) earlier runs") {
                                if nav.expanded.contains(g.id) { nav.expanded.remove(g.id) } else { nav.expanded.insert(g.id) }
                            }.buttonStyle(.plain).font(.small).foregroundStyle(Tone.soft).padding(.leading, Metric.pad + Metric.gutter).frame(height: 28)
                        }
                    }
                }
                .padding(.bottom, 10)
                .animation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.26), value: state.projects.flatMap { $0.runs.map { $0.id + $0.state.rawValue } })
            }
            .onChange(of: nav.selected) { _, s in if let s { p.scrollTo(s) } }
        }
        .overlay(alignment: .top) { Rectangle().fill(Tone.rule).frame(height: 1) }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Nothing has run yet.").font(.system(size: 13, weight: .semibold))
            Text("Start a command here, or put beacon run in front of one in any terminal.").font(.bodyText).foregroundStyle(Tone.soft).fixedSize(horizontal: false, vertical: true)
            CopyLine(text: "beacon run -- npm test")
            if !nav.composing { Button("Start a command") { nav.composing = true }.buttonStyle(ActionButtonStyle(prominent: true)) }
        }
        .padding(Metric.pad).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .top) { Rectangle().fill(Tone.rule).frame(height: 1) }
    }

    private var footer: some View {
        VStack(spacing: 0) {
            if let e = state.lastError {
                HStack(alignment: .firstTextBaseline) {
                    Text(e).font(.small).foregroundStyle(Tone.fault).fixedSize(horizontal: false, vertical: true); Spacer()
                    Button("Dismiss") { state.clearError() }.buttonStyle(.plain).font(.small)
                }.padding(.horizontal, Metric.pad).padding(.vertical, 8)
            }
            HStack(spacing: 6) {
                Button { nav.composing.toggle() } label: { Label(nav.composing ? "Close" : "Run a command", systemImage: nav.composing ? "xmark" : "plus") }
                    .buttonStyle(ActionButtonStyle()).keyboardShortcut("n")
                if !state.savedCommands.isEmpty {
                    Menu("Saved") { ForEach(state.savedCommands) { c in Button(c.name) { nav.selected = state.startSaved(c) } } }
                        .menuStyle(.borderlessButton).fixedSize().font(.system(size: 12, weight: .medium)).padding(.horizontal, 6)
                }
                Spacer()
                Button { nav.openWindow(nav.selected) } label: { Image(systemName: "macwindow") }.buttonStyle(IconButtonStyle()).help("Open run records").accessibilityLabel("Open run records").keyboardShortcut("o")
                Menu {
                    Button("Settings…") { nav.openSettings() }.keyboardShortcut(",")
                    Button("Setup guide") { nav.openWelcome() }
                    Divider()
                    Button("Quit BuildBeacon") { NSApp.terminate(nil) }.keyboardShortcut("q")
                } label: { Image(systemName: "gearshape") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().frame(width: 28, height: 28).accessibilityLabel("Settings and more")
            }
            .padding(.horizontal, 10).frame(height: 44)
        }
        .background(Tone.ground).overlay(alignment: .top) { Rectangle().fill(Tone.rule).frame(height: 1) }
    }
}

struct ProjectHeader: View {
    var state: AppState
    var group: ProjectGroup
    var body: some View {
        HStack(spacing: 6) {
            Text(group.name).font(.system(size: 12.5, weight: .semibold)).lineLimit(1).layoutPriority(1)
            Text(Fmt.path(group.path)).font(.small).foregroundStyle(Tone.soft).lineLimit(1).truncationMode(.middle)
            if group.muted { Image(systemName: "bell.slash").font(.system(size: 10)).foregroundStyle(Tone.soft).accessibilityLabel("Notifications muted") }
            Spacer(minLength: 0)
        }
        .frame(height: 28).padding(.horizontal, Metric.pad)
        .contentShape(Rectangle())
        .contextMenu {
            Button(group.muted ? "Unmute notifications" : "Mute notifications") { state.setProjectMuted(group.path, !group.muted) }
            Button("Show in Finder") { NSWorkspace.shared.open(URL(fileURLWithPath: group.path)) }
        }
        .accessibilityAddTraits(.isHeader)
    }
}

struct RunRow: View {
    var state: AppState
    var run: RunRecord
    var axis: TraceAxis
    var selected: Bool
    var open: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            StateGlyph(state: run.state, size: 12, activity: run.lastOutputAt ?? run.lastEventAt).frame(width: Metric.gutter, alignment: .leading).padding(.top, 2)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(run.title).font(run.label == nil && run.kind == .command ? .command : .system(size: 12.5, weight: .medium)).lineLimit(1).truncationMode(run.kind == .agent ? .tail : .middle)
                    Spacer(minLength: 0)
                    Text(Fmt.span(state.elapsed(run))).font(.small).monospacedDigit().foregroundStyle(Tone.soft)
                }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(run.state.label).fontWeight(.medium).foregroundStyle(Tone.of(run.state)).layoutPriority(1)
                    Text(line).foregroundStyle(Tone.soft).lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 0)
                    if !run.state.isActive { Text(Fmt.ago(run.endedAt ?? run.updatedAt, now: state.now)).foregroundStyle(Tone.soft).layoutPriority(1) }
                }.font(.small)
                if showsTrace { TraceStrip(run: run, axis: axis, now: state.now).padding(.top, 2) }
                if run.needsAttention {
                    HStack(spacing: 6) {
                        Button(state.returnTitle(for: run)) { state.returnToWork(run.id) }.buttonStyle(ActionButtonStyle(prominent: true))
                        Button("Mark seen") { state.acknowledge(run.id) }.buttonStyle(ActionButtonStyle())
                    }.padding(.top, 4)
                }
            }
        }
        .padding(.horizontal, Metric.pad).padding(.vertical, 8)
        .background(selected ? Tone.rule.opacity(0.55) : hover ? Tone.rule.opacity(0.28) : .clear)
        .overlay(alignment: .leading) { if selected { Rectangle().fill(Tone.ink).frame(width: 2) } }
        .contentShape(Rectangle()).onTapGesture(perform: open).onHover { hover = $0 }
        .contextMenu { RunMenu(state: state, run: run) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(run.projectName), \(run.title), \(run.resultDescription)")
        .accessibilityAction(named: "Open record", open)
    }
    private var showsTrace: Bool { run.state.isActive || run.needsAttention || state.now.timeIntervalSince(run.endedAt ?? run.updatedAt) < axis.span }
    private var line: String {
        switch run.state {
        case .failed: return run.errorLines.first?.text.trimmingCharacters(in: .whitespaces) ?? run.resultDescription
        case .running: return run.lastEvent
        case .needsInput: return "\(run.inputRequest?.message ?? "") for \(Fmt.span(state.now.timeIntervalSince(run.stateChangedAt)))"
        case .yourTurn: return "Turn finished \(Fmt.ago(run.stateChangedAt, now: state.now))"
        case .cancelled: return run.cancelledBy.map { "by \($0)" } ?? ""
        default: return run.resultDescription
        }
    }
}

struct RunMenu: View {
    var state: AppState
    var run: RunRecord
    var body: some View {
        Button(state.returnTitle(for: run)) { state.returnToWork(run.id) }
        if state.canRerun(run) { Button("Run again") { state.rerun(run.id) } }
        Button("Copy command") { copy(run.commandLine) }
        if let r = state.resumeCommand(for: run) { Button("Copy resume command") { copy(r) } }
        Divider()
        Button("Show folder in Finder") { state.openDirectory(run.id) }
        if run.kind == .command { Button("Open full log") { state.openLog(run.id) } }
        if run.needsAttention { Button("Mark seen") { state.acknowledge(run.id) } }
        if !run.state.isActive { Divider(); Button("Delete record", role: .destructive) { state.delete(run.id) } }
    }
}

func copy(_ s: String) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(s, forType: .string) }

struct CopyLine: View {
    var text: String
    @State private var done = false
    var body: some View {
        HStack {
            Text(text).font(.command).textSelection(.enabled).lineLimit(2)
            Spacer(minLength: 8)
            Button(done ? "Copied" : "Copy") { copy(text); done = true; DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { done = false } }.buttonStyle(ActionButtonStyle())
        }
        .padding(.leading, 12).padding(.trailing, 6).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Tone.well))
    }
}

struct Composer: View {
    var state: AppState
    var done: (String?) -> Void
    @AppStorage("composer.directory") private var directory = NSHomeDirectory()
    @State private var command = ""
    @State private var keep = false
    @FocusState private var focus: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Command", text: $command, prompt: Text("npm run build")).textFieldStyle(.plain).font(.command).focused($focus).onSubmit(start)
                .padding(.horizontal, 12).frame(height: 34).background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Tone.well))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(focus ? Tone.signal : .clear, lineWidth: 1.5))
            HStack(spacing: 8) {
                FolderPicker(path: $directory)
                Spacer(minLength: 0)
                Toggle("Save", isOn: $keep).toggleStyle(.checkbox).font(.small).help("Keep this command in the Saved menu")
                Button("Run", action: start).buttonStyle(ActionButtonStyle(prominent: true)).disabled(command.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onAppear { focus = true }.onExitCommand { done(nil) }
    }
    private func start() {
        let c = command.trimmingCharacters(in: .whitespaces); guard !c.isEmpty else { return }
        if let id = state.startCommand(c, directory: directory) {
            if keep { state.save(SavedCommand(name: c, command: c, directory: directory)) }
            done(id)
        }
    }
}

struct FolderPicker: View {
    @Binding var path: String
    var body: some View {
        Button {
            let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.directoryURL = URL(fileURLWithPath: path); p.prompt = "Use this folder"
            NSApp.activate(ignoringOtherApps: true)
            if p.runModal() == .OK, let u = p.url { path = u.path }
        } label: { Label(Fmt.path(path), systemImage: "folder").lineLimit(1).truncationMode(.middle) }
            .buttonStyle(ActionButtonStyle()).frame(maxWidth: 260, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            .help("Folder the command runs in").accessibilityLabel("Folder: \(path)")
    }
}
