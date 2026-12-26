import AppKit
import SwiftUI

/// Only one recorder listens at a time.
@MainActor
private enum ActiveRecorder {
    static var stop: (() -> Void)?
}

struct ShortcutRecorder: View {
    @Binding var shortcut: Shortcut?
    /// Global shortcuts need ⌘, ⌥ or ⌃ (or a function key) so they don't swallow normal typing.
    var requiresModifier = false
    var allowsClear = true

    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 4) {
            Button(action: { recording ? stop() : start() }) {
                Text(title)
                    .monospacedDigit()
                    .foregroundStyle(recording || shortcut == nil ? .secondary : .primary)
                    .frame(minWidth: 92)
            }
            .controlSize(.regular)

            if allowsClear {
                Button { shortcut = nil } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .opacity(shortcut == nil || recording ? 0 : 1)
                .disabled(shortcut == nil || recording)
                .help("Remove shortcut")
            }
        }
        .onDisappear { stop() }
    }

    private var title: String {
        if recording { return "Press keys…" }
        return shortcut?.displayString ?? "None"
    }

    private func start() {
        ActiveRecorder.stop?()
        recording = true
        HotKeyCenter.shared.pause()
        let binding = $shortcut
        let requiresModifier = requiresModifier
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let candidate = Shortcut(event: event)
            if requiresModifier, !candidate.hasCommandLikeModifier, !Shortcut.isFunctionKey(event.keyCode) {
                if event.keyCode == 53 { stop() } else { NSSound.beep() }
                return nil
            }
            binding.wrappedValue = candidate
            stop()
            return nil
        }
        ActiveRecorder.stop = { stop() }
    }

    private func stop() {
        guard recording || monitor != nil else { return }
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        ActiveRecorder.stop = nil
        HotKeyCenter.shared.resume()
    }
}
