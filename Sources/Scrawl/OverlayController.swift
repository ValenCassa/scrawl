import AppKit
import Carbon.HIToolbox

/// A transparent full-screen panel. Non-activating, so the app you're presenting stays frontmost.
final class OverlayWindow: NSPanel {
    let canvas: CanvasView

    init(screen: NSScreen, state: DrawState) {
        canvas = CanvasView(frame: NSRect(origin: .zero, size: screen.frame.size), state: state)
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        ignoresMouseEvents = false
        acceptsMouseMovedEvents = true
        isFloatingPanel = true
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        contentView = canvas
        setFrame(screen.frame, display: false)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    // Let the overlay cover the menu bar too.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

@MainActor
final class OverlayController {
    private let state: DrawState
    private let settings: Settings
    private var windows: [CGDirectDisplayID: OverlayWindow] = [:]
    private var toolbar: ToolbarPanel?
    private var screenObserver: NSObjectProtocol?

    weak var activeCanvas: CanvasView?
    private(set) var isActive = false
    var onActiveChange: ((Bool) -> Void)?

    init(state: DrawState, settings: Settings) {
        self.state = state
        self.settings = settings
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isActive else { return }
                self.layoutWindows()
            }
        }
    }

    func toggle() {
        isActive ? exit() : enter()
    }

    func enter() {
        guard !isActive else { return }
        isActive = true
        layoutWindows()
        let screen = Self.screenUnderMouse()
        for window in windows.values { window.orderFrontRegardless() }
        if let id = screen.displayID, let window = windows[id] {
            window.makeKeyAndOrderFront(nil)
            window.makeFirstResponder(window.canvas)
            activeCanvas = window.canvas
        }
        if settings.showToolbar { showToolbar(on: screen) }
        activeCanvas?.refreshCursor()
        onActiveChange?(true)
    }

    func exit() {
        guard isActive else { return }
        isActive = false
        for window in windows.values {
            window.canvas.commitText()
            window.orderOut(nil)
        }
        toolbar?.orderOut(nil)
        if !settings.keepDrawings {
            windows.values.forEach { $0.close() }
            windows.removeAll()
            state.backdrop = .none
        }
        NSCursor.arrow.set()
        onActiveChange?(false)
    }

    func toggleToolbar() {
        if let toolbar, toolbar.isVisible {
            toolbar.orderOut(nil)
        } else {
            showToolbar(on: activeCanvas?.window?.screen ?? Self.screenUnderMouse())
        }
    }

    /// Returns true when the key was bound to something.
    func handleKey(_ event: NSEvent) -> Bool {
        if let action = settings.action(for: Shortcut(event: event)) {
            perform(action)
            return true
        }
        // Escape always gets you out, even if it was rebound or unbound.
        if event.keyCode == UInt16(kVK_Escape) {
            exit()
            return true
        }
        return false
    }

    func perform(_ action: Action) {
        if let tool = action.tool {
            state.tool = tool
            return
        }
        if let index = action.colorIndex {
            state.colorIndex = index
            return
        }
        switch action {
        case .thinner: state.thinner()
        case .thicker: state.thicker()
        case .toggleFill: state.filled.toggle()
        case .whiteboard: state.toggleBackdrop(.whiteboard)
        case .blackboard: state.toggleBackdrop(.blackboard)
        case .undo: activeCanvas?.undo()
        case .redo: activeCanvas?.redo()
        case .clear: activeCanvas?.clear()
        case .toggleToolbar: toggleToolbar()
        case .exit: exit()
        default: break
        }
    }

    private func showToolbar(on screen: NSScreen) {
        let panel = toolbar ?? ToolbarPanel(state: state, settings: settings, controller: self)
        toolbar = panel
        let size = panel.frame.size
        let visible = screen.visibleFrame
        panel.setFrameOrigin(NSPoint(x: visible.midX - size.width / 2, y: visible.maxY - size.height - 16))
        panel.orderFrontRegardless()
    }

    private func layoutWindows() {
        let screens = NSScreen.screens
        let ids = Set(screens.compactMap(\.displayID))
        for (id, window) in windows where !ids.contains(id) {
            window.close()
            windows[id] = nil
        }
        for screen in screens {
            guard let id = screen.displayID else { continue }
            if let window = windows[id] {
                window.setFrame(screen.frame, display: true)
            } else {
                let window = OverlayWindow(screen: screen, state: state)
                window.canvas.controller = self
                windows[id] = window
                if isActive { window.orderFrontRegardless() }
            }
        }
    }

    private static func screenUnderMouse() -> NSScreen {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }
}
