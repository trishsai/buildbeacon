import Carbon.HIToolbox
import TugCore

/// Global shortcuts through Carbon's hot key API, which needs no permission.
/// Macro pads and decks (QMK/VIA, Loupedeck, TourBox, Logitech…) trigger them by sending the same keys.
@MainActor final class HotkeyCenter {
    var onPress: (HotkeyAction) -> Void = { _ in }
    private var refs: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    private static let signature: OSType = 0x7475_676B   // 'tugk'

    /// Registers what is set, and says which could not be.
    func apply(_ settings: HotkeySettings) -> [HotkeyAction: String] {
        refs.forEach { UnregisterEventHotKey($0) }
        refs = []
        var problems: [HotkeyAction: String] = [:]
        var taken: Set<Hotkey> = []
        for (index, action) in HotkeyAction.allCases.enumerated() {
            guard let key = settings[action] else { continue }
            guard key.isValid else { problems[action] = "Add ⌘, ⌥ or ⌃, or use F13–F20"; continue }
            guard taken.insert(key).inserted else { problems[action] = "\(key.display) is already used above"; continue }
            install()
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(key.keyCode, key.modifiers, EventHotKeyID(signature: Self.signature, id: UInt32(index)),
                                             GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref { refs.append(ref) }
            else { problems[action] = "macOS would not register \(key.display) (error \(status))" }
        }
        return problems
    }

    private func install() {
        guard handler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, info in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard let info, Int(id.id) < HotkeyAction.allCases.count else { return OSStatus(eventNotHandledErr) }
            let action = HotkeyAction.allCases[Int(id.id)]
            MainActor.assumeIsolated { Unmanaged<HotkeyCenter>.fromOpaque(info).takeUnretainedValue().onPress(action) }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
}
