import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI
import TugCore

/// Keys on other things: a Stream Deck, a tablet, a phone, a macro pad.
struct DeckSettingsView: View {
    @Bindable var state: AppState
    var body: some View {
        Section {
            Toggle("Deck", isOn: $state.settings.deck.enabled)
            if state.settings.deck.enabled {
                if let e = state.deck.error { Text(e).foregroundStyle(Tone.fault) }
                else if state.deck.running {
                    LabeledContent(state.deck.clients == 0 ? "Ready. Nothing is connected yet" : "\(Fmt.count(state.deck.clients, "device")) connected") {
                        if let u = state.deck.url { Button("Open on this Mac") { NSWorkspace.shared.open(u) } }
                    }
                } else { Text("Starting").foregroundStyle(.secondary) }
            }
        } footer: { Footnote("Every run gets a key that shows its state. The Stream Deck plugin finds this Mac by itself. Only saved commands you mark “On deck” can be started from a key.") }
        if state.settings.deck.enabled {
            Section {
                Toggle("Phones and tablets on this network", isOn: $state.settings.deck.lan)
                if state.deck.lan, let u = state.deck.pairingURL {
                    HStack(alignment: .center, spacing: 18) {
                        if let q = QR.image(u.absoluteString) {
                            Image(nsImage: q).interpolation(.none).resizable().frame(width: 132, height: 132).padding(8)
                                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white)).accessibilityLabel("Pairing code")
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Scan this with the other device’s camera.").fixedSize(horizontal: false, vertical: true)
                            Button("Copy link") { copy(u.absoluteString) }
                            Button("Unpair every device") { state.revokeDeckPairing() }
                        }
                    }.padding(.vertical, 6)
                }
            } footer: { Footnote("Uses plain HTTP on your own network, with a private code. Leave it off on networks you don’t trust.") }
        }
    }
}

enum QR {
    static func image(_ s: String) -> NSImage? {
        let f = CIFilter.qrCodeGenerator(); f.message = Data(s.utf8); f.correctionLevel = "M"
        guard let o = f.outputImage, let c = CIContext().createCGImage(o, from: o.extent) else { return nil }
        return NSImage(cgImage: c, size: o.extent.size)
    }
}

struct ShortcutSettingsView: View {
    @Bindable var state: AppState
    var body: some View {
        Section {
            ForEach(HotkeyAction.allCases) { a in
                LabeledContent {
                    HStack(spacing: 8) {
                        ShortcutField(hotkey: state.settings.hotkeys[a]) { state.setHotkey(a, $0) }
                        if state.settings.hotkeys[a] != nil { Button("Clear") { state.setHotkey(a, nil) } }
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(a.title)
                        if let p = state.hotkeyProblems[a] { Text(p).font(.callout).foregroundStyle(Tone.fault) }
                    }
                }
            }
        } footer: { Footnote("They work in any app. F13 to F20 work on their own, so a macro pad, a foot pedal or a Stream Deck hotkey can use them without getting in the way of anything.") }
    }
}

/// Click, then press the keys.
struct ShortcutField: View {
    var hotkey: Hotkey?
    var set: (Hotkey?) -> Void
    @State private var monitor: Any?
    var body: some View {
        Button { monitor == nil ? listen() : stop() } label: {
            Text(monitor != nil ? "Press the keys" : hotkey?.display ?? "Record").frame(minWidth: 96)
        }
        .onDisappear(perform: stop)
    }
    private func listen() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            if e.keyCode == 53 { stop(); return nil }
            var m: UInt32 = 0
            if e.modifierFlags.contains(.command) { m |= Hotkey.command }
            if e.modifierFlags.contains(.shift) { m |= Hotkey.shift }
            if e.modifierFlags.contains(.option) { m |= Hotkey.option }
            if e.modifierFlags.contains(.control) { m |= Hotkey.control }
            let k = Hotkey(keyCode: UInt32(e.keyCode), modifiers: m)
            guard k.isValid else { NSSound.beep(); return nil }
            set(k); stop(); return nil
        }
    }
    private func stop() { if let m = monitor { NSEvent.removeMonitor(m); monitor = nil } }
}
