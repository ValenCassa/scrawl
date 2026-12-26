import Carbon.HIToolbox
import Foundation

/// Global shortcut via Carbon's RegisterEventHotKey, which needs no Accessibility permission.
final class HotKeyCenter {
    nonisolated(unsafe) static let shared = HotKeyCenter()

    var onPress: (@MainActor () -> Void)?

    private var shortcut: Shortcut?
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private var pauseCount = 0

    func update(_ shortcut: Shortcut) {
        self.shortcut = shortcut
        reregister()
    }

    /// Recording a new shortcut must not trigger the current one.
    func pause() {
        pauseCount += 1
        unregister()
    }

    func resume() {
        pauseCount = max(0, pauseCount - 1)
        reregister()
    }

    private func reregister() {
        unregister()
        guard pauseCount == 0, let shortcut else { return }
        installHandlerIfNeeded()
        let id = EventHotKeyID(signature: OSType(0x5343_524C), id: 1)
        let status = RegisterEventHotKey(
            UInt32(shortcut.keyCode), shortcut.carbonModifiers, id,
            GetApplicationEventTarget(), 0, &hotKeyRef
        )
        if status != noErr {
            NSLog("Scrawl: could not register \(shortcut.displayString) (status \(status)). It may be taken by another app.")
        }
    }

    private func unregister() {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        hotKeyRef = nil
    }

    private func installHandlerIfNeeded() {
        guard handlerRef == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            MainActor.assumeIsolated { HotKeyCenter.shared.onPress?() }
            return noErr
        }, 1, &spec, nil, &handlerRef)
    }
}
