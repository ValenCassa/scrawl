import AppKit

@MainActor
enum Cursors {
    private static var cache: [String: NSCursor] = [:]

    /// A filled dot the size of the brush.
    static func dot(color: NSColor, diameter: CGFloat) -> NSCursor {
        let d = min(max(diameter, 4), 64).rounded()
        return cached("dot-\(color.hexString)-\(color.alphaComponent)-\(d)") {
            circleCursor(diameter: d) { inner in
                color.setFill()
                inner.fill()
            }
        }
    }

    /// An empty ring, for the eraser.
    static func ring(diameter: CGFloat) -> NSCursor {
        let d = min(max(diameter, 8), 96).rounded()
        return cached("ring-\(d)") {
            circleCursor(diameter: d) { inner in
                NSColor.white.withAlphaComponent(0.15).setFill()
                inner.fill()
            }
        }
    }

    private static func cached(_ key: String, make: () -> NSCursor) -> NSCursor {
        if let cursor = cache[key] { return cursor }
        let cursor = make()
        cache[key] = cursor
        return cursor
    }

    private static func circleCursor(diameter: CGFloat, fill: @escaping (NSBezierPath) -> Void) -> NSCursor {
        let size = diameter + 6
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let outer = NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1))
            NSColor.black.withAlphaComponent(0.45).setStroke()
            outer.lineWidth = 1
            outer.stroke()
            let inner = NSBezierPath(ovalIn: rect.insetBy(dx: 2.5, dy: 2.5))
            fill(inner)
            NSColor.white.setStroke()
            inner.lineWidth = 1.5
            inner.stroke()
            return true
        }
        return NSCursor(image: image, hotSpot: NSPoint(x: size / 2, y: size / 2))
    }
}
