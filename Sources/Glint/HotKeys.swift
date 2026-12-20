import AppKit
import Carbon.HIToolbox

final class HotKeyCenter {
    enum Action: UInt32, CaseIterable {
        case region = 1
        case screen = 2
        case pinClipboard = 3
    }

    private static let signature: OSType = 0x474C4E54 // GLNT
    private var references: [EventHotKeyRef?] = []
    private var handler: EventHandlerRef?
    var onAction: ((Action) -> Void)?
    private(set) var registrationErrors: [Action: OSStatus] = [:]

    func registerDefaults() {
        installHandlerIfNeeded()
        let bindings: [(Action, UInt32, UInt32)] = [
            (.region, UInt32(kVK_ANSI_S), UInt32(optionKey | shiftKey)),
            (.screen, UInt32(kVK_ANSI_F), UInt32(optionKey | shiftKey)),
            (.pinClipboard, UInt32(kVK_ANSI_V), UInt32(cmdKey | shiftKey)),
        ]
        for (action, keyCode, modifiers) in bindings {
            var reference: EventHotKeyRef?
            let id = EventHotKeyID(signature: Self.signature, id: action.rawValue)
            let status = RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &reference)
            if status == noErr {
                references.append(reference)
            } else {
                registrationErrors[action] = status
            }
        }
    }

    func unregister() {
        for reference in references {
            if let reference { UnregisterEventHotKey(reference) }
        }
        references.removeAll()
        if let handler {
            RemoveEventHandler(handler)
            self.handler = nil
        }
    }

    private func installHandlerIfNeeded() {
        guard handler == nil else { return }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let userData = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData -> OSStatus in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            guard status == noErr, hotKeyID.signature == HotKeyCenter.signature,
                  let action = Action(rawValue: hotKeyID.id) else {
                return OSStatus(eventNotHandledErr)
            }
            let center = Unmanaged<HotKeyCenter>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async { center.onAction?(action) }
            return noErr
        }, 1, &eventType, userData, &handler)
    }
}
