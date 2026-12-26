import AppKit
import SwiftUI

/// Floating toolbar. It never becomes key, so the keyboard stays with the canvas.
final class ToolbarPanel: NSPanel {
    init(state: DrawState, settings: Settings, controller: OverlayController) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isFloatingPanel = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none

        let view = ToolbarView(
            state: state,
            settings: settings,
            perform: { [weak controller] action in controller?.perform(action) }
        )
        let host = FirstClickHostingView(rootView: view)
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)
        contentView = host
        setContentSize(size)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct ToolbarView: View {
    @ObservedObject var state: DrawState
    @ObservedObject var settings: Settings
    let perform: (Action) -> Void

    var body: some View {
        HStack(spacing: 2) {
            DragHandle()
                .frame(width: 16, height: 30)
                .overlay(
                    Image(systemName: "ellipsis")
                        .rotationEffect(.degrees(90))
                        .foregroundStyle(.white.opacity(0.4))
                        .allowsHitTesting(false)
                )

            ForEach(Tool.allCases) { tool in
                IconButton(symbol: tool.symbol, selected: state.tool == tool) { state.tool = tool }
                    .help(label(tool.title, Action(rawValue: tool.rawValue)))
            }

            Separator()

            ForEach(settings.palette.indices, id: \.self) { index in
                Button { state.colorIndex = index } label: {
                    Circle()
                        .fill(Color(nsColor: settings.palette[index]))
                        .frame(width: 16, height: 16)
                        .overlay(
                            Circle().strokeBorder(
                                .white.opacity(state.colorIndex == index ? 1 : 0.25),
                                lineWidth: state.colorIndex == index ? 2 : 1
                            )
                        )
                        .frame(width: 24, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            Separator()

            ForEach(DrawState.widthPresets, id: \.self) { width in
                Button { state.width = width } label: {
                    Circle()
                        .fill(.white)
                        .frame(width: min(width + 3, 16), height: min(width + 3, 16))
                        .frame(width: 26, height: 30)
                        .background(
                            RoundedRectangle(cornerRadius: 7)
                                .fill(.white.opacity(state.width == width ? 0.2 : 0))
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            IconButton(symbol: state.filled ? "square.fill" : "square", selected: state.filled) { perform(.toggleFill) }
                .help(label("Fill shapes", .toggleFill))

            Separator()

            IconButton(symbol: "rectangle.inset.filled", selected: state.backdrop == .whiteboard) { perform(.whiteboard) }
                .help(label("Whiteboard", .whiteboard))
            IconButton(symbol: "rectangle.fill", selected: state.backdrop == .blackboard) { perform(.blackboard) }
                .help(label("Blackboard", .blackboard))

            Separator()

            IconButton(symbol: "arrow.uturn.backward", selected: false) { perform(.undo) }
                .help(label("Undo", .undo))
            IconButton(symbol: "trash", selected: false) { perform(.clear) }
                .help(label("Clear", .clear))
            IconButton(symbol: "xmark", selected: false) { perform(.exit) }
                .help(label("Stop drawing", .exit))
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(white: 0.08).opacity(0.88))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(.white.opacity(0.12))
        )
        .environment(\.colorScheme, .dark)
        .fixedSize()
    }

    private func label(_ title: String, _ action: Action?) -> String {
        guard let action, let shortcut = settings.binding(for: action) else { return title }
        return "\(title)  \(shortcut.displayString)"
    }
}

private struct IconButton: View {
    let symbol: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(selected ? Color.black : Color.white)
                .frame(width: 30, height: 30)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(selected ? Color.white : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct Separator: View {
    var body: some View {
        Rectangle()
            .fill(.white.opacity(0.15))
            .frame(width: 1, height: 20)
            .padding(.horizontal, 4)
    }
}

private struct DragHandle: NSViewRepresentable {
    final class HandleView: NSView {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    }

    func makeNSView(context: Context) -> HandleView { HandleView() }
    func updateNSView(_ nsView: HandleView, context: Context) {}
}
