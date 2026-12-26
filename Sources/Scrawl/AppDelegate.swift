import AppKit
import Combine
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let settings = Settings.shared
    private let state = DrawState()
    private lazy var overlay = OverlayController(state: state, settings: settings)

    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var cancellables: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSEvent.isMouseCoalescingEnabled = false
        Fonts.registerBundled()

        HotKeyCenter.shared.onPress = { [weak self] in self?.overlay.toggle() }
        HotKeyCenter.shared.update(settings.toggleShortcut)

        setUpStatusItem()
        overlay.onActiveChange = { [weak self] active in self?.updateStatusIcon(active: active) }

        settings.$showMenuBarIcon
            .sink { [weak self] visible in self?.statusItem?.isVisible = visible }
            .store(in: &cancellables)

        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: "hasLaunchedBefore") {
            defaults.set(true, forKey: "hasLaunchedBefore")
            openSettings()
        }

        Updater.shared.start()
    }

    // Opening the app again (Finder, Spotlight) shows settings, which matters when the menu bar icon is hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return false
    }

    /// scrawl://toggle, start, stop, settings, update (handy for Stream Deck, Raycast, Shortcuts).
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == "scrawl" {
            switch url.host {
            case "toggle": overlay.toggle()
            case "start": overlay.enter()
            case "stop": overlay.exit()
            case "settings": openSettings()
            case "update":
                Task {
                    if case .available(let release) = await Updater.shared.check() {
                        await Updater.shared.install(release)
                    }
                }
            default: break
            }
        }
    }

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
        updateStatusIcon(active: false)
    }

    private func updateStatusIcon(active: Bool) {
        statusItem?.button?.image = Assets.menuBarIcon(active: active)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        if let release = Updater.shared.availableRelease {
            let update = NSMenuItem(title: "Update to \(release.version)…", action: #selector(installUpdate), keyEquivalent: "")
            update.target = self
            update.image = NSImage(systemSymbolName: "arrow.down.circle.fill", accessibilityDescription: nil)
            menu.addItem(update)
            menu.addItem(.separator())
        }

        let toggle = NSMenuItem(
            title: overlay.isActive ? "Stop Drawing" : "Start Drawing",
            action: #selector(toggleDrawing),
            keyEquivalent: settings.toggleShortcut.menuKeyEquivalent ?? ""
        )
        toggle.keyEquivalentModifierMask = settings.toggleShortcut.flags
        toggle.target = self
        menu.addItem(toggle)

        menu.addItem(.separator())

        let prefs = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        prefs.target = self
        menu.addItem(prefs)

        let check = NSMenuItem(title: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: "")
        check.target = self
        menu.addItem(check)

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "Quit Scrawl", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    @objc private func checkForUpdates() {
        Task {
            let status = await Updater.shared.check()
            switch status {
            case .available(let release):
                confirmUpdate(release)
            case .upToDate:
                showAlert("You're up to date", "Scrawl \(Updater.shared.currentVersion) is the latest version.")
            case .failed(let message):
                showAlert("Couldn't check for updates", message)
            default:
                break
            }
        }
    }

    @objc private func installUpdate() {
        guard let release = Updater.shared.availableRelease else { return }
        confirmUpdate(release)
    }

    private func confirmUpdate(_ release: Updater.Release) {
        let alert = NSAlert()
        alert.messageText = "Scrawl \(release.version) is available"
        let notes = release.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        alert.informativeText = "You have \(Updater.shared.currentVersion). Scrawl will quit, update and reopen."
            + (notes.isEmpty ? "" : "\n\n" + String(notes.prefix(600)))
        alert.addButton(withTitle: "Update and Relaunch")
        alert.addButton(withTitle: "Later")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            Task { await Updater.shared.install(release) }
        }
    }

    private func showAlert(_ title: String, _ message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    @objc private func toggleDrawing() {
        // Let the menu finish closing before taking over the screen.
        DispatchQueue.main.async { self.overlay.toggle() }
    }

    @objc private func openSettings() {
        if overlay.isActive { overlay.exit() }
        if settingsWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(settings: settings)))
            window.title = "Scrawl Settings"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.setContentSize(NSSize(width: 500, height: 620))
            window.center()
            settingsWindow = window
        }
        // Menu bar apps can't reliably come to the front, so act like a regular app while settings is open.
        NSApp.setActivationPolicy(.regular)
        if NSApp.mainMenu == nil { NSApp.mainMenu = Self.makeMainMenu() }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
        settingsWindow?.orderFrontRegardless()
    }

    private static func makeMainMenu() -> NSMenu {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Hide Scrawl", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Scrawl", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowItem.submenu = windowMenu
        main.addItem(windowItem)

        return main
    }
}

extension AppDelegate: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        guard (notification.object as? NSWindow) === settingsWindow else { return }
        NSApp.setActivationPolicy(.accessory)
    }
}
