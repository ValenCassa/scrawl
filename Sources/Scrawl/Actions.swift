import Carbon.HIToolbox

/// Everything you can bind to a key while drawing.
enum Action: String, CaseIterable, Identifiable {
    case select, pen, highlighter, line, arrow, rectangle, ellipse, text, laser, eraser
    case color1, color2, color3, color4, color5, color6, color7, color8
    case thinner, thicker, toggleFill, whiteboard, blackboard
    case deleteSelection, duplicate, selectAll
    case undo, redo, clear, toggleToolbar, exit

    enum Group: String, CaseIterable {
        case tools = "Tools"
        case colors = "Colors"
        case canvas = "Canvas"
    }

    var id: String { rawValue }

    var tool: Tool? { Tool(rawValue: rawValue) }

    var colorIndex: Int? {
        guard rawValue.hasPrefix("color"), let n = Int(rawValue.dropFirst(5)) else { return nil }
        return n - 1
    }

    var group: Group {
        if tool != nil { return .tools }
        if colorIndex != nil { return .colors }
        return .canvas
    }

    var title: String {
        if let tool { return tool.title }
        if let colorIndex { return "Color \(colorIndex + 1)" }
        switch self {
        case .thinner: return "Thinner stroke"
        case .thicker: return "Thicker stroke"
        case .toggleFill: return "Fill shapes on/off"
        case .whiteboard: return "Whiteboard background"
        case .blackboard: return "Blackboard background"
        case .deleteSelection: return "Delete selection"
        case .duplicate: return "Duplicate selection"
        case .selectAll: return "Select all"
        case .undo: return "Undo"
        case .redo: return "Redo"
        case .clear: return "Clear everything"
        case .toggleToolbar: return "Show/hide toolbar"
        case .exit: return "Stop drawing"
        default: return rawValue
        }
    }

    static let defaults: [Action: Shortcut] = [
        .select: Shortcut(kVK_ANSI_V),
        .pen: Shortcut(kVK_ANSI_P),
        .highlighter: Shortcut(kVK_ANSI_H),
        .line: Shortcut(kVK_ANSI_L),
        .arrow: Shortcut(kVK_ANSI_A),
        .rectangle: Shortcut(kVK_ANSI_R),
        .ellipse: Shortcut(kVK_ANSI_O),
        .text: Shortcut(kVK_ANSI_T),
        .laser: Shortcut(kVK_ANSI_X),
        .eraser: Shortcut(kVK_ANSI_E),
        .color1: Shortcut(kVK_ANSI_1),
        .color2: Shortcut(kVK_ANSI_2),
        .color3: Shortcut(kVK_ANSI_3),
        .color4: Shortcut(kVK_ANSI_4),
        .color5: Shortcut(kVK_ANSI_5),
        .color6: Shortcut(kVK_ANSI_6),
        .color7: Shortcut(kVK_ANSI_7),
        .color8: Shortcut(kVK_ANSI_8),
        .thinner: Shortcut(kVK_ANSI_LeftBracket),
        .thicker: Shortcut(kVK_ANSI_RightBracket),
        .toggleFill: Shortcut(kVK_ANSI_F),
        .whiteboard: Shortcut(kVK_ANSI_W),
        .blackboard: Shortcut(kVK_ANSI_B),
        .undo: Shortcut(kVK_ANSI_Z, .command),
        .redo: Shortcut(kVK_ANSI_Z, [.command, .shift]),
        .deleteSelection: Shortcut(kVK_Delete),
        .duplicate: Shortcut(kVK_ANSI_D, .command),
        .selectAll: Shortcut(kVK_ANSI_A, .command),
        .clear: Shortcut(kVK_Delete, .command),
        .toggleToolbar: Shortcut(kVK_Tab),
        .exit: Shortcut(kVK_Escape),
    ]
}
