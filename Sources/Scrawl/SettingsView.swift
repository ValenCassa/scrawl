import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings: Settings

    var body: some View {
        TabView {
            GeneralTab(settings: settings)
                .tabItem { Label("General", systemImage: "gearshape") }
            ShortcutsTab(settings: settings)
                .tabItem { Label("Shortcuts", systemImage: "keyboard") }
            ColorsTab(settings: settings)
                .tabItem { Label("Colors", systemImage: "paintpalette") }
        }
        .frame(width: 500, height: 620)
    }
}

private struct GeneralTab: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Form {
            Section {
                LabeledContent("Start / stop drawing") {
                    ShortcutRecorder(
                        shortcut: Binding(
                            get: { settings.toggleShortcut },
                            set: { if let value = $0 { settings.toggleShortcut = value } }
                        ),
                        requiresModifier: true,
                        allowsClear: false
                    )
                }
            } footer: {
                Text("Works from any app, including full-screen Keynote and PowerPoint.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Launch at login", isOn: $settings.launchAtLogin)
                if let error = settings.launchAtLoginError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                Toggle(isOn: $settings.showMenuBarIcon) {
                    Text("Show menu bar icon")
                    Text("When hidden, open Scrawl again from Spotlight or Finder to get back here.")
                }
            }

            UpdatesSection(updater: Updater.shared)

            Section("Drawing") {
                Toggle("Show toolbar when drawing starts", isOn: $settings.showToolbar)
                Toggle(isOn: $settings.returnToSelect) {
                    Text("Switch to Select after drawing a shape")
                    Text("Like Excalidraw: the new shape is selected so you can move or resize it. Pen, highlighter, laser and eraser stay active.")
                }
                Toggle(isOn: $settings.keepDrawings) {
                    Text("Keep drawings after exiting")
                    Text("Off: every session starts with a clean screen.")
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { settings.refreshLaunchAtLogin() }
    }
}

private struct UpdatesSection: View {
    @ObservedObject var updater: Updater

    var body: some View {
        Section("Updates") {
            LabeledContent("Version", value: updater.currentVersion)
            Toggle("Check for updates automatically", isOn: $updater.checksAutomatically)
            HStack {
                statusText
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if let release = updater.availableRelease {
                    Button("Update to \(release.version) and Relaunch") {
                        Task { await updater.install(release) }
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Button("Check Now") { Task { await updater.check() } }
                        .disabled(updater.status == .checking || updater.status == .installing)
                }
            }
            if let release = updater.availableRelease, !release.notes.isEmpty {
                Text(release.notes)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(8)
                    .textSelection(.enabled)
            }
        }
    }

    @ViewBuilder private var statusText: some View {
        switch updater.status {
        case .idle: Text(" ")
        case .checking: Text("Checking…")
        case .upToDate: Text("You're up to date\(checkedSuffix)")
        case .available(let release): Text("Version \(release.version) is available")
        case .installing: Text("Downloading and installing…")
        case .failed(let message): Text(message).foregroundStyle(.red)
        }
    }

    private var checkedSuffix: String {
        guard let date = updater.lastChecked else { return "" }
        return " · checked \(date.formatted(date: .omitted, time: .shortened))"
    }
}

private struct ShortcutsTab: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Form {
            ForEach(Action.Group.allCases, id: \.self) { group in
                Section(group.rawValue) {
                    ForEach(Action.allCases.filter { $0.group == group }) { action in
                        LabeledContent {
                            ShortcutRecorder(shortcut: Binding(
                                get: { settings.binding(for: action) },
                                set: { settings.setBinding($0, for: action) }
                            ))
                        } label: {
                            HStack(spacing: 8) {
                                if let index = action.colorIndex {
                                    Circle()
                                        .fill(Color(nsColor: settings.palette[index]))
                                        .overlay(Circle().strokeBorder(.primary.opacity(0.2)))
                                        .frame(width: 12, height: 12)
                                }
                                Text(action.title)
                            }
                        }
                    }
                }
            }

            Section {
                LabeledContent("Straight lines, squares, circles", value: "Hold ⇧")
                LabeledContent("Draw shapes from the center", value: "Hold ⌥")
                LabeledContent("Finish typing text", value: "Esc, ⌘↩ or click away")
            } header: {
                Text("While dragging")
            } footer: {
                HStack {
                    Text("Esc always stops drawing, whatever it's bound to.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Restore Defaults") { settings.resetBindings() }
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct ColorsTab: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Form {
            Section {
                ForEach(settings.palette.indices, id: \.self) { index in
                    ColorPicker(selection: Binding(
                        get: { Color(nsColor: settings.palette[index]) },
                        set: { settings.palette[index] = NSColor($0) }
                    ), supportsOpacity: false) {
                        HStack {
                            Text("Color \(index + 1)")
                            if let shortcut = settings.binding(for: Action.allCases.first { $0.colorIndex == index }!) {
                                Text(shortcut.displayString)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            } footer: {
                HStack {
                    Spacer()
                    Button("Restore Defaults") { settings.resetPalette() }
                }
            }
        }
        .formStyle(.grouped)
    }
}
