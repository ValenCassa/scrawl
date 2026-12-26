import AppKit
import SwiftUI

/// Floating toolbar. It never becomes key, so the keyboard stays with the canvas.
final class ToolbarPanel: NSPanel {
    /// Transparent margin around the bar for its shadow; the system window shadow adds a visible rim.
    static let shadowMargin: CGFloat = 16
    private let hover = ToolbarHover()

    init(state: DrawState, settings: Settings, controller: OverlayController) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none

        let view = ToolbarView(
            state: state,
            settings: settings,
            perform: { [weak controller] action in controller?.perform(action) }
        )
        let host = FirstClickHostingView(rootView: view.environmentObject(hover))
        host.onHover = { [hover] location in hover.location = location }
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)
        contentView = host
        setContentSize(size)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func orderOut(_ sender: Any?) {
        hover.location = nil
        super.orderOut(sender)
    }
}

/// Hover tracking done by hand: the app is never active, so SwiftUI's own hover can't be relied on.
private final class ToolbarHover: ObservableObject {
    @Published var location: CGPoint?
    var frames: [String: CGRect] = [:]

    var hoveredID: String? {
        guard let location else { return nil }
        return frames.first { $0.value.contains(location) }?.key
    }
}

private let toolbarSpace = "toolbar"

/// Concentric corners: the bar radius is the item radius plus the padding around the items.
private enum Metrics {
    static let barPadding: CGFloat = 5
    static let itemRadius: CGFloat = 9
    static let barRadius: CGFloat = itemRadius + barPadding
}

private struct HoverFramesKey: PreferenceKey {
    static var defaultValue: [String: CGRect] { [:] }
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

private extension View {
    /// Registers this view's frame so the toolbar knows when the mouse is over it.
    func hoverTarget(_ id: String) -> some View {
        background(GeometryReader { geo in
            Color.clear.preference(key: HoverFramesKey.self, value: [id: geo.frame(in: .named(toolbarSpace))])
        })
    }
}

/// The app is never active, so cursor rects and SwiftUI hover don't apply; drive both from an always-on tracking area.
private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    var onHover: ((CGPoint?) -> Void)?
    private var trackingArea: NSTrackingArea?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect],
            owner: self
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        track(event)
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        track(event)
    }

    override func mouseDragged(with event: NSEvent) {
        super.mouseDragged(with: event)
        track(event)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onHover?(nil)
    }

    override func cursorUpdate(with event: NSEvent) {
        track(event)
    }

    private func track(_ event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let overHandle = hitTest(point).map { $0 is DragHandleView } ?? false
        (overHandle ? NSCursor.openHand : NSCursor.arrow).set()
        // SwiftUI's coordinate space has its origin at the top left.
        onHover?(CGPoint(x: point.x, y: isFlipped ? point.y : bounds.height - point.y))
    }
}

private final class DragHandleView: NSView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        NSCursor.closedHand.set()
        window?.performDrag(with: event)
        NSCursor.openHand.set()
    }
}

private struct ToolbarView: View {
    @ObservedObject var state: DrawState
    @ObservedObject var settings: Settings
    @EnvironmentObject var hover: ToolbarHover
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
                IconButton(id: tool.rawValue, symbol: tool.symbol, selected: state.tool == tool) { state.tool = tool }
                    .help(label(tool.title, Action(rawValue: tool.rawValue)))
            }

            Separator()

            ForEach(settings.palette.indices, id: \.self) { index in
                ColorSwatch(id: "color\(index)", color: settings.palette[index], selected: state.colorIndex == index) {
                    state.colorIndex = index
                }
            }

            Separator()

            ForEach(DrawState.widthPresets, id: \.self) { width in
                WidthButton(id: "width\(width)", width: width, selected: state.width == width) { state.width = width }
            }

            IconButton(id: "fill", symbol: state.filled ? "square.fill" : "square", selected: state.filled) { perform(.toggleFill) }
                .help(label("Fill shapes", .toggleFill))

            Separator()

            IconButton(id: "whiteboard", symbol: "rectangle.inset.filled", selected: state.backdrop == .whiteboard) { perform(.whiteboard) }
                .help(label("Whiteboard", .whiteboard))
            IconButton(id: "blackboard", symbol: "rectangle.fill", selected: state.backdrop == .blackboard) { perform(.blackboard) }
                .help(label("Blackboard", .blackboard))

            Separator()

            IconButton(id: "undo", symbol: "arrow.uturn.backward", selected: false) { perform(.undo) }
                .help(label("Undo", .undo))
            IconButton(id: "clear", symbol: "trash", selected: false) { perform(.clear) }
                .help(label("Clear", .clear))
            IconButton(id: "close", symbol: "xmark", selected: false, hoverFill: Color(red: 1, green: 0.27, blue: 0.23)) { perform(.exit) }
                .help(label("Stop drawing", .exit))
        }
        .padding(Metrics.barPadding)
        .background(
            RoundedRectangle(cornerRadius: Metrics.barRadius, style: .continuous)
                .fill(Color(white: 0.08).opacity(0.9))
                .shadow(color: .black.opacity(0.3), radius: 10, y: 4)
        )
        // Room for the shadow inside the transparent panel.
        .padding(ToolbarPanel.shadowMargin)
        .coordinateSpace(name: toolbarSpace)
        .onPreferenceChange(HoverFramesKey.self) { frames in hover.frames = frames }
        .environment(\.colorScheme, .dark)
        .fixedSize()
    }

    private func label(_ title: String, _ action: Action?) -> String {
        guard let action, let shortcut = settings.binding(for: action) else { return title }
        return "\(title)  \(shortcut.displayString)"
    }
}

/// Plain button that reports whether it's pressed.
private struct PressableStyle<Label: View>: ButtonStyle {
    let label: (_ pressed: Bool) -> Label

    func makeBody(configuration: Configuration) -> some View {
        label(configuration.isPressed)
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

private struct IconButton: View {
    @EnvironmentObject var hover: ToolbarHover
    let id: String
    let symbol: String
    let selected: Bool
    var hoverFill: Color? = nil
    let action: () -> Void

    var body: some View {
        let hovered = hover.hoveredID == id
        Button(action: action) { EmptyView() }
            .buttonStyle(PressableStyle { pressed in
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(selected ? Color.black : Color.white.opacity(hovered || pressed ? 1 : 0.85))
                    .frame(width: 30, height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: Metrics.itemRadius, style: .continuous)
                            .fill(background(hovered: hovered, pressed: pressed))
                    )
                    .contentShape(Rectangle())
            })
            .hoverTarget(id)
            .animation(.easeOut(duration: 0.12), value: hovered)
    }

    private func background(hovered: Bool, pressed: Bool) -> Color {
        if selected { return .white.opacity(pressed ? 0.85 : 1) }
        if let hoverFill, hovered || pressed { return hoverFill.opacity(pressed ? 1 : 0.9) }
        if pressed { return .white.opacity(0.22) }
        return .white.opacity(hovered ? 0.13 : 0)
    }
}

private struct ColorSwatch: View {
    @EnvironmentObject var hover: ToolbarHover
    let id: String
    let color: NSColor
    let selected: Bool
    let action: () -> Void

    var body: some View {
        let hovered = hover.hoveredID == id
        Button(action: action) { EmptyView() }
            .buttonStyle(PressableStyle { _ in
                Circle()
                    .fill(Color(nsColor: color))
                    .frame(width: 16, height: 16)
                    .overlay(
                        Circle().strokeBorder(
                            .white.opacity(selected ? 1 : hovered ? 0.7 : 0.25),
                            lineWidth: selected ? 2 : 1
                        )
                    )
                    .scaleEffect(hovered && !selected ? 1.18 : 1)
                    .frame(width: 24, height: 30)
                    .contentShape(Rectangle())
            })
            .hoverTarget(id)
            .animation(.spring(response: 0.2, dampingFraction: 0.7), value: hovered)
    }
}

private struct WidthButton: View {
    @EnvironmentObject var hover: ToolbarHover
    let id: String
    let width: CGFloat
    let selected: Bool
    let action: () -> Void

    var body: some View {
        let hovered = hover.hoveredID == id
        Button(action: action) { EmptyView() }
            .buttonStyle(PressableStyle { pressed in
                Circle()
                    .fill(.white)
                    .frame(width: min(width + 3, 16), height: min(width + 3, 16))
                    .frame(width: 26, height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: Metrics.itemRadius, style: .continuous)
                            .fill(.white.opacity(selected ? 0.22 : pressed ? 0.2 : hovered ? 0.13 : 0))
                    )
                    .contentShape(Rectangle())
            })
            .hoverTarget(id)
            .animation(.easeOut(duration: 0.12), value: hovered)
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
    func makeNSView(context: Context) -> DragHandleView { DragHandleView() }
    func updateNSView(_ nsView: DragHandleView, context: Context) {}
}
