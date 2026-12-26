import AppKit

@MainActor
enum Assets {
    /// Finds a resource in the app bundle, or in the repo's Resources folder under `swift run`.
    nonisolated static func url(_ name: String, _ ext: String) -> URL? {
        if let bundled = Bundle.main.url(forResource: name, withExtension: ext) { return bundled }
        let repo = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return ["Resources", "Resources/Art", "Resources/Fonts"]
            .map { repo.appendingPathComponent("\($0)/\(name).\(ext)") }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }

    private static let scribble = url("scribble", "png").flatMap(NSImage.init(contentsOf:))

    /// The scribble on its own when idle; a filled pill with the scribble cut out while drawing.
    static func menuBarIcon(active: Bool) -> NSImage? {
        guard let scribble else {
            let name = active ? "pencil.tip.crop.circle.fill" : "pencil.tip.crop.circle"
            return NSImage(systemSymbolName: name, accessibilityDescription: "Scrawl")
        }
        let height: CGFloat = active ? 10 : 12
        let mark = NSSize(width: height * scribble.size.width / scribble.size.height, height: height)
        let size = active ? NSSize(width: mark.width + 10, height: 18) : mark

        let image = NSImage(size: size, flipped: false) { rect in
            let markRect = NSRect(
                x: rect.midX - mark.width / 2, y: rect.midY - mark.height / 2,
                width: mark.width, height: mark.height
            )
            if active {
                NSColor.black.setFill()
                NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5).fill()
                scribble.draw(in: markRect, from: .zero, operation: .destinationOut, fraction: 1)
            } else {
                scribble.draw(in: markRect)
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Scrawl"
        return image
    }
}
