import Carbon.HIToolbox
import Foundation

enum SelectionShortcut: String, CaseIterable, Identifiable {
    case standard, controlOption, commandOption, off

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: return "⌥⇧T"
        case .controlOption: return "⌃⌥T"
        case .commandOption: return "⌥⌘T"
        case .off: return "关闭"
        }
    }

    fileprivate var modifiers: UInt32 {
        switch self {
        case .standard: return UInt32(optionKey | shiftKey)
        case .controlOption: return UInt32(controlKey | optionKey)
        case .commandOption: return UInt32(optionKey | cmdKey)
        case .off: return 0
        }
    }
}

final class SelectionHotKey {
    private static let hotKeyID = EventHotKeyID(signature: 0x4654524E, id: 1)
    private var handler: EventHandlerRef?
    private var registration: EventHotKeyRef?
    private(set) var activeShortcut = SelectionShortcut.off
    private let action: () -> Void

    init(action: @escaping () -> Void) {
        self.action = action
    }

    func register(_ shortcut: SelectionShortcut) -> Bool {
        if shortcut == activeShortcut { return true }
        if let registration { UnregisterEventHotKey(registration) }
        registration = nil
        activeShortcut = .off
        guard shortcut != .off else { return true }

        if handler == nil {
            var eventSpec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
                guard let event, let context else { return OSStatus(eventNotHandledErr) }
                var id = EventHotKeyID()
                let status = GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                    nil, MemoryLayout<EventHotKeyID>.size, nil, &id
                )
                guard status == noErr, id.signature == SelectionHotKey.hotKeyID.signature,
                      id.id == SelectionHotKey.hotKeyID.id else { return OSStatus(eventNotHandledErr) }
                let owner = Unmanaged<SelectionHotKey>.fromOpaque(context).takeUnretainedValue()
                DispatchQueue.main.async { [weak owner] in owner?.action() }
                return noErr
            }, 1, &eventSpec, Unmanaged.passUnretained(self).toOpaque(), &handler)
            guard status == noErr else { return false }
        }

        let status = RegisterEventHotKey(
            UInt32(kVK_ANSI_T), shortcut.modifiers, Self.hotKeyID, GetApplicationEventTarget(), 0, &registration
        )
        guard status == noErr else { return false }
        activeShortcut = shortcut
        return true
    }

    deinit {
        if let registration { UnregisterEventHotKey(registration) }
        if let handler { RemoveEventHandler(handler) }
    }
}
