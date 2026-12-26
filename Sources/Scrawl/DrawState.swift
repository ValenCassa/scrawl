import AppKit

enum Tool: String, CaseIterable, Identifiable {
    case select, pen, highlighter, line, arrow, rectangle, ellipse, text, laser, eraser

    var id: String { rawValue }

    var title: String {
        switch self {
        case .select: return "Select"
        case .pen: return "Pen"
        case .highlighter: return "Highlighter"
        case .line: return "Line"
        case .arrow: return "Arrow"
        case .rectangle: return "Rectangle"
        case .ellipse: return "Ellipse"
        case .text: return "Text"
        case .laser: return "Laser pointer"
        case .eraser: return "Eraser"
        }
    }

    var symbol: String {
        switch self {
        case .select: return "cursorarrow"
        case .pen: return "pencil.tip"
        case .highlighter: return "highlighter"
        case .line: return "line.diagonal"
        case .arrow: return "arrow.up.right"
        case .rectangle: return "rectangle"
        case .ellipse: return "circle"
        case .text: return "textformat"
        case .laser: return "cursorarrow.rays"
        case .eraser: return "eraser"
        }
    }

    var isFreehand: Bool { self == .pen || self == .highlighter || self == .laser }
}

enum Backdrop {
    case none, whiteboard, blackboard
}

@MainActor
final class DrawState: ObservableObject {
    static let widthPresets: [CGFloat] = [2, 4, 8, 14]

    private let defaults = UserDefaults.standard

    @Published var tool: Tool { didSet { defaults.set(tool.rawValue, forKey: "tool") } }
    @Published var colorIndex: Int { didSet { defaults.set(colorIndex, forKey: "colorIndex") } }
    @Published var width: CGFloat { didSet { defaults.set(Double(width), forKey: "width") } }
    @Published var filled = false
    @Published var backdrop: Backdrop = .none

    init() {
        tool = Tool(rawValue: defaults.string(forKey: "tool") ?? "") ?? .pen
        colorIndex = defaults.integer(forKey: "colorIndex")
        let storedWidth = defaults.double(forKey: "width")
        width = storedWidth > 0 ? CGFloat(storedWidth) : 4
    }

    var color: NSColor {
        let palette = Settings.shared.palette
        return palette[min(max(colorIndex, 0), palette.count - 1)]
    }

    func thinner() { width = max(1, width - (width <= 6 ? 1 : 2)) }
    func thicker() { width = min(40, width + (width < 6 ? 1 : 2)) }

    func toggleBackdrop(_ backdrop: Backdrop) {
        self.backdrop = self.backdrop == backdrop ? .none : backdrop
    }
}
