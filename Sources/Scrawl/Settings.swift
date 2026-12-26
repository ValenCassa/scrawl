import AppKit
import ServiceManagement

@MainActor
final class Settings: ObservableObject {
    static let shared = Settings()

    static let defaultPalette: [NSColor] = [
        "#FF3B30", "#FF9500", "#FFCC00", "#34C759", "#0A84FF", "#BF5AF2", "#FFFFFF", "#111111",
    ].compactMap(NSColor.init(hex:))

    private let defaults = UserDefaults.standard

    @Published var toggleShortcut: Shortcut {
        didSet {
            store(toggleShortcut, forKey: "toggleShortcut")
            HotKeyCenter.shared.update(toggleShortcut)
        }
    }

    @Published private(set) var bindings: [Action: Shortcut] {
        didSet { storeBindings() }
    }

    @Published var palette: [NSColor] {
        didSet { defaults.set(palette.map(\.hexString), forKey: "palette") }
    }

    @Published var showToolbar: Bool {
        didSet { defaults.set(showToolbar, forKey: "showToolbar") }
    }

    @Published var keepDrawings: Bool {
        didSet { defaults.set(keepDrawings, forKey: "keepDrawings") }
    }

    @Published var returnToSelect: Bool {
        didSet { defaults.set(returnToSelect, forKey: "returnToSelect") }
    }

    @Published var showMenuBarIcon: Bool {
        didSet { defaults.set(showMenuBarIcon, forKey: "showMenuBarIcon") }
    }

    @Published var launchAtLogin: Bool {
        didSet { applyLaunchAtLogin() }
    }

    @Published var launchAtLoginError: String?

    private var syncingLaunchAtLogin = false

    private init() {
        toggleShortcut = Self.load(Shortcut.self, forKey: "toggleShortcut", from: defaults) ?? .defaultToggle
        bindings = Self.loadBindings(from: defaults) ?? Action.defaults
        let storedPalette = defaults.stringArray(forKey: "palette")?.compactMap(NSColor.init(hex:)) ?? []
        palette = storedPalette.count == Self.defaultPalette.count ? storedPalette : Self.defaultPalette
        showToolbar = defaults.object(forKey: "showToolbar") as? Bool ?? true
        keepDrawings = defaults.bool(forKey: "keepDrawings")
        returnToSelect = defaults.object(forKey: "returnToSelect") as? Bool ?? true
        showMenuBarIcon = defaults.object(forKey: "showMenuBarIcon") as? Bool ?? true
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func binding(for action: Action) -> Shortcut? { bindings[action] }

    func action(for shortcut: Shortcut) -> Action? {
        bindings.first { $0.value == shortcut }?.key
    }

    /// Assigning a key that another action uses moves it here, leaving the other one unbound.
    func setBinding(_ shortcut: Shortcut?, for action: Action) {
        var updated = bindings
        if let shortcut {
            for (other, existing) in updated where other != action && existing == shortcut {
                updated[other] = nil
            }
        }
        updated[action] = shortcut
        bindings = updated
    }

    func resetBindings() { bindings = Action.defaults }
    func resetPalette() { palette = Self.defaultPalette }

    func refreshLaunchAtLogin() {
        syncingLaunchAtLogin = true
        launchAtLogin = SMAppService.mainApp.status == .enabled
        syncingLaunchAtLogin = false
    }

    private func applyLaunchAtLogin() {
        guard !syncingLaunchAtLogin else { return }
        do {
            if launchAtLogin {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLoginError = nil
        } catch {
            launchAtLoginError = error.localizedDescription
            refreshLaunchAtLogin()
        }
    }

    private func store<T: Encodable>(_ value: T, forKey key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }

    private static func load<T: Decodable>(_ type: T.Type, forKey key: String, from defaults: UserDefaults) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func storeBindings() {
        let raw = Dictionary(uniqueKeysWithValues: bindings.map { ($0.key.rawValue, $0.value) })
        store(raw, forKey: "bindings")
        // Unbound actions are remembered so they don't come back as defaults.
        let unbound = Action.allCases.filter { bindings[$0] == nil }.map(\.rawValue)
        defaults.set(unbound, forKey: "unboundActions")
    }

    private static func loadBindings(from defaults: UserDefaults) -> [Action: Shortcut]? {
        guard let raw = load([String: Shortcut].self, forKey: "bindings", from: defaults) else { return nil }
        let unbound = Set(defaults.stringArray(forKey: "unboundActions") ?? [])
        var result: [Action: Shortcut] = [:]
        for action in Action.allCases {
            if let shortcut = raw[action.rawValue] {
                result[action] = shortcut
            } else if !unbound.contains(action.rawValue), let fallback = Action.defaults[action],
                      !raw.values.contains(fallback) {
                result[action] = fallback
            }
        }
        return result
    }
}

extension NSColor {
    convenience init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let value = UInt32(s, radix: 16) else { return nil }
        self.init(
            srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: 1
        )
    }

    var hexString: String {
        let c = usingColorSpace(.sRGB) ?? self
        func byte(_ v: CGFloat) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(c.redComponent), byte(c.greenComponent), byte(c.blueComponent))
    }
}
