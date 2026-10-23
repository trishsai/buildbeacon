import AppKit
import SwiftUI
import BeaconCore

struct LogPane: View {
    var state: AppState
    var run: RunRecord
    @Binding var jump: Int?
    var inset: CGFloat = 14
    @State private var query = ""
    @State private var index = 0
    @State private var count = 0
    @State private var text = ""
    @FocusState private var focus: Bool
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(Tone.soft).font(.system(size: 12))
                TextField("Search log", text: $query, prompt: Text("Search log")).textFieldStyle(.plain).font(.bodyText).focused($focus).onSubmit { step(1) }
                    .onKeyPress(.escape) { guard !query.isEmpty else { return .ignored }; query = ""; return .handled }
                if !query.isEmpty {
                    Text(count == 0 ? "No matches" : "\(index + 1) of \(count)").font(.small).monospacedDigit().foregroundStyle(Tone.soft)
                    Button { step(-1) } label: { Image(systemName: "chevron.up") }.buttonStyle(IconButtonStyle()).accessibilityLabel("Previous match").disabled(count == 0)
                    Button { step(1) } label: { Image(systemName: "chevron.down") }.buttonStyle(IconButtonStyle()).accessibilityLabel("Next match").disabled(count == 0)
                }
                Button("Open full log") { state.openLog(run.id) }.buttonStyle(ActionButtonStyle())
            }.padding(.horizontal, inset).frame(height: 42)
            if text.isEmpty {
                Text(run.state.isActive ? "No output yet." : "This run printed nothing.").font(.bodyText).foregroundStyle(Tone.soft).frame(maxWidth: .infinity, maxHeight: .infinity).background(Tone.well)
            } else {
                LogText(text: text, query: query, index: index, errors: Set(run.errorLines.map(\.text)), jumpText: jump.flatMap { n in run.errorLines.first { $0.number == n }?.text }, inset: inset - 5, count: $count)
            }
        }
        .onAppear { reload(); focus = jump == nil }
        .onChange(of: run.updatedAt) { _, _ in reload() }.onChange(of: run.id) { _, _ in reload() }
        .onChange(of: state.now) { _, _ in if run.state.isActive { reload() } }
        .onChange(of: query) { _, _ in index = 0; jump = nil }
    }
    private func reload() { let t = state.outputTail(for: run.id, maxBytes: 262_144); if t != text { text = t } }
    private func step(_ d: Int) { guard count > 0 else { return }; index = (index + d + count) % count }
}

/// NSTextView for real selection, large logs and stable scrolling.
struct LogText: NSViewRepresentable {
    var text: String, query: String, index: Int, errors: Set<String>, jumpText: String?, inset: CGFloat
    @Binding var count: Int
    final class Box { var text = "", query = "", index = -1, jump: String?; var ranges: [NSRange] = [] }
    func makeCoordinator() -> Box { Box() }
    func makeNSView(context: Context) -> NSScrollView {
        let s = NSTextView.scrollableTextView(), t = s.documentView as! NSTextView
        t.isEditable = false; t.isRichText = false; t.drawsBackground = true; t.backgroundColor = Tone.nsWell; t.textContainerInset = NSSize(width: inset, height: 10)
        t.setAccessibilityLabel("Log output"); s.drawsBackground = false
        return s
    }
    func updateNSView(_ s: NSScrollView, context: Context) {
        let t = s.documentView as! NSTextView, b = context.coordinator, storage = t.textStorage!
        let atEnd = s.contentView.bounds.maxY >= t.frame.height - 40
        let changed = b.text != text
        if changed {
            let first = b.text.isEmpty
            let p = NSMutableParagraphStyle(); p.lineSpacing = 2.5; p.lineBreakMode = .byCharWrapping
            let a = NSMutableAttributedString(string: text, attributes: [.font: NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular), .foregroundColor: Tone.nsInk, .paragraphStyle: p])
            let ns = text as NSString
            ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: .byLines) { l, r, _, _ in
                if let l, errors.contains(l) { a.addAttributes([.foregroundColor: Tone.nsFault, .font: NSFont.monospacedSystemFont(ofSize: 11.5, weight: .semibold)], range: r) }
            }
            storage.setAttributedString(a); b.text = text
            if first || atEnd { DispatchQueue.main.async { if jumpText == nil && query.isEmpty { t.scrollToEndOfDocument(nil) } } }
        }
        if changed || b.query != query {
            b.ranges = []; let ns = text as NSString
            storage.removeAttribute(.backgroundColor, range: NSRange(location: 0, length: ns.length))
            if !query.isEmpty {
                var from = NSRange(location: 0, length: ns.length)
                while b.ranges.count < 5000 {
                    let r = ns.range(of: query, options: .caseInsensitive, range: from); if r.location == NSNotFound { break }
                    b.ranges.append(r); from = NSRange(location: NSMaxRange(r), length: ns.length - NSMaxRange(r))
                }
                for r in b.ranges { storage.addAttribute(.backgroundColor, value: Tone.nsSignal.withAlphaComponent(0.25), range: r) }
            }
            b.query = query; b.index = -1; let c = b.ranges.count
            DispatchQueue.main.async { if count != c { count = c } }
        }
        if b.index != index, b.ranges.indices.contains(index) {
            if b.ranges.indices.contains(b.index) { storage.addAttribute(.backgroundColor, value: Tone.nsSignal.withAlphaComponent(0.25), range: b.ranges[b.index]) }
            storage.addAttribute(.backgroundColor, value: Tone.nsSignal.withAlphaComponent(0.6), range: b.ranges[index])
            t.scrollRangeToVisible(b.ranges[index]); b.index = index
        }
        if let j = jumpText, b.jump != j {
            b.jump = j; let r = (text as NSString).range(of: j, options: .backwards)
            if r.location != NSNotFound { DispatchQueue.main.async { t.scrollRangeToVisible(r); t.showFindIndicator(for: r) } }
        }
    }
}
