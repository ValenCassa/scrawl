import AppKit

struct Shape {
    enum Kind {
        case stroke([CGPoint])
        case line(CGPoint, CGPoint)
        case arrow(CGPoint, CGPoint)
        case rect(CGRect)
        case ellipse(CGRect)
        /// Text with its unrotated top-left corner.
        case text(String, CGPoint)
    }

    var id = UUID()
    var kind: Kind
    var color: NSColor
    var width: CGFloat
    var filled = false
    var highlighter = false
    var glow = false
    /// Set when text is resized by hand; otherwise the size follows `width`.
    var fontSize: CGFloat?
    /// Radians around the center. Points-based kinds bake rotation into their points instead.
    var rotation: CGFloat = 0

    var lineWidth: CGFloat {
        if highlighter { return max(width * 4, 12) }
        if glow { return max(width + 3, 6) }
        return width
    }

    var font: NSFont { Fonts.excalifont(size: fontSize ?? max(20, 14 + width * 4)) }

    var isText: Bool {
        if case .text = kind { return true }
        return false
    }

    var canFill: Bool {
        switch kind {
        case .rect, .ellipse: return true
        default: return false
        }
    }

    func attributedText(_ string: String, alpha: CGFloat = 1) -> NSAttributedString {
        NSAttributedString(string: string, attributes: [
            .font: font,
            .foregroundColor: color.withAlphaComponent(alpha),
        ])
    }

    /// The unrotated box of rects, ellipses and text.
    var box: CGRect? {
        switch kind {
        case .rect(let r), .ellipse(let r): return r
        case .text(let s, let origin): return CGRect(origin: origin, size: attributedText(s).size())
        default: return nil
        }
    }

    private func rotationTransform(around c: CGPoint) -> CGAffineTransform {
        CGAffineTransform(translationX: c.x, y: c.y).rotated(by: rotation).translatedBy(x: -c.x, y: -c.y)
    }

    var path: CGPath {
        switch kind {
        case .stroke(let points):
            return Self.smoothPath(points)
        case .line(let a, let b):
            let p = CGMutablePath()
            p.move(to: a)
            p.addLine(to: b)
            return p
        case .arrow(let a, let b):
            let p = CGMutablePath()
            p.move(to: a)
            p.addLine(to: Self.arrowGeometry(a, b, lineWidth).shaftEnd)
            return p
        case .rect(let r):
            var t = rotationTransform(around: CGPoint(x: r.midX, y: r.midY))
            return CGPath(rect: r, transform: &t)
        case .ellipse(let r):
            var t = rotationTransform(around: CGPoint(x: r.midX, y: r.midY))
            return CGPath(ellipseIn: r, transform: &t)
        case .text:
            let r = box!
            var t = rotationTransform(around: CGPoint(x: r.midX, y: r.midY))
            return CGPath(rect: r, transform: &t)
        }
    }

    /// Tight geometric box, used for selection.
    var frame: CGRect {
        switch kind {
        case .arrow(let a, let b):
            return path.boundingBoxOfPath.union(Self.arrowGeometry(a, b, lineWidth).head.boundingBoxOfPath)
        default:
            return path.boundingBoxOfPath
        }
    }

    /// Everything the shape paints, used for redraw invalidation.
    var bounds: CGRect {
        if isText { return frame.insetBy(dx: -4, dy: -4) }
        let pad = lineWidth / 2 + (glow ? 24 : 3)
        return frame.insetBy(dx: -pad, dy: -pad)
    }

    var isMeaningful: Bool {
        switch kind {
        case .stroke(let points): return !points.isEmpty
        case .line(let a, let b), .arrow(let a, let b): return hypot(b.x - a.x, b.y - a.y) > 3
        case .rect(let r), .ellipse(let r): return r.width > 2 && r.height > 2
        case .text(let s, _): return !s.isEmpty
        }
    }

    // MARK: Transforms

    /// Moves and scales (no rotation or skew).
    func applying(_ t: CGAffineTransform) -> Shape {
        var s = self
        switch kind {
        case .stroke(let points):
            s.kind = .stroke(points.map { $0.applying(t) })
        case .line(let a, let b):
            s.kind = .line(a.applying(t), b.applying(t))
        case .arrow(let a, let b):
            s.kind = .arrow(a.applying(t), b.applying(t))
        case .rect, .ellipse:
            let r = box!
            let center = CGPoint(x: r.midX, y: r.midY).applying(t)
            let size = CGSize(width: r.width * abs(t.a), height: r.height * abs(t.d))
            let moved = CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
            if case .rect = kind { s.kind = .rect(moved) } else { s.kind = .ellipse(moved) }
        case .text(let string, _):
            let r = box!
            let center = CGPoint(x: r.midX, y: r.midY).applying(t)
            if abs(abs(t.d) - 1) > 0.0001 { s.fontSize = max(8, font.pointSize * abs(t.d)) }
            let size = s.attributedText(string).size()
            s.kind = .text(string, CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2))
        }
        return s
    }

    /// Replaces the unrotated box of a rect, ellipse or text, keeping its rotation.
    func withBox(_ r: CGRect) -> Shape {
        var s = self
        switch kind {
        case .rect: s.kind = .rect(r)
        case .ellipse: s.kind = .ellipse(r)
        case .text(let string, _):
            if let old = box, old.height > 0 { s.fontSize = max(8, font.pointSize * r.height / old.height) }
            let size = s.attributedText(string).size()
            s.kind = .text(string, CGPoint(x: r.midX - size.width / 2, y: r.midY - size.height / 2))
        default: break
        }
        return s
    }

    func rotated(by angle: CGFloat, around pivot: CGPoint) -> Shape {
        let t = CGAffineTransform(translationX: pivot.x, y: pivot.y).rotated(by: angle).translatedBy(x: -pivot.x, y: -pivot.y)
        var s = self
        switch kind {
        case .stroke(let points):
            s.kind = .stroke(points.map { $0.applying(t) })
        case .line(let a, let b):
            s.kind = .line(a.applying(t), b.applying(t))
        case .arrow(let a, let b):
            s.kind = .arrow(a.applying(t), b.applying(t))
        case .rect, .ellipse, .text:
            let r = box!
            let center = CGPoint(x: r.midX, y: r.midY).applying(t)
            let moved = r.offsetBy(dx: center.x - r.midX, dy: center.y - r.midY)
            switch kind {
            case .rect: s.kind = .rect(moved)
            case .ellipse: s.kind = .ellipse(moved)
            case .text(let string, _): s.kind = .text(string, moved.origin)
            default: break
            }
            s.rotation += angle
        }
        return s
    }

    // MARK: Rendering

    func draw(in ctx: CGContext, alpha: CGFloat = 1) {
        let paint = color.withAlphaComponent((highlighter ? 0.4 : 1) * alpha).cgColor
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.setLineWidth(lineWidth)
        ctx.setStrokeColor(paint)
        ctx.setFillColor(paint)
        if glow {
            ctx.setShadow(offset: .zero, blur: 16, color: color.withAlphaComponent(alpha).cgColor)
        }

        switch kind {
        case .text(let s, _):
            let r = box!
            ctx.concatenate(rotationTransform(around: CGPoint(x: r.midX, y: r.midY)))
            attributedText(s, alpha: alpha).draw(at: r.origin)
        case .arrow(let a, let b):
            let g = Self.arrowGeometry(a, b, lineWidth)
            ctx.move(to: a)
            ctx.addLine(to: g.shaftEnd)
            ctx.strokePath()
            ctx.setLineWidth(max(1, lineWidth / 2))
            ctx.addPath(g.head)
            ctx.drawPath(using: .fillStroke)
        case .rect, .ellipse:
            ctx.addPath(path)
            ctx.drawPath(using: filled ? .fillStroke : .stroke)
        case .stroke, .line:
            ctx.addPath(path)
            ctx.strokePath()
        }

        if glow {
            ctx.setShadow(offset: .zero, blur: 0, color: nil)
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.9 * alpha).cgColor)
            ctx.setLineWidth(max(1.5, lineWidth * 0.35))
            ctx.addPath(path)
            ctx.strokePath()
        }
    }

    func hit(_ point: CGPoint, radius: CGFloat) -> Bool {
        guard bounds.insetBy(dx: -radius, dy: -radius).contains(point) else { return false }
        switch kind {
        case .text:
            return path.contains(point) || radius > 0
        case .arrow(let a, let b) where Self.arrowGeometry(a, b, lineWidth).head.contains(point):
            return true
        default:
            break
        }
        if filled, path.contains(point) { return true }
        let outline = path.copy(strokingWithWidth: lineWidth + radius * 2, lineCap: .round, lineJoin: .round, miterLimit: 10)
        return outline.contains(point)
    }

    /// Quadratic curves through the midpoints of consecutive samples, so pen strokes don't look jagged.
    static func smoothPath(_ points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        guard let first = points.first else { return path }
        path.move(to: first)
        guard points.count > 2 else {
            let end = points.count == 2 ? points[1] : CGPoint(x: first.x + 0.01, y: first.y)
            path.addLine(to: end)
            return path
        }
        for i in 1..<(points.count - 1) {
            let mid = CGPoint(x: (points[i].x + points[i + 1].x) / 2, y: (points[i].y + points[i + 1].y) / 2)
            path.addQuadCurve(to: mid, control: points[i])
        }
        path.addLine(to: points[points.count - 1])
        return path
    }

    static func arrowGeometry(_ a: CGPoint, _ b: CGPoint, _ lineWidth: CGFloat) -> (shaftEnd: CGPoint, head: CGPath) {
        let dx = b.x - a.x, dy = b.y - a.y
        let length = max(hypot(dx, dy), 0.001)
        let ux = dx / length, uy = dy / length
        let headLength = min(max(lineWidth * 3.5, 14), length)
        let halfWidth = headLength * 0.6
        let base = CGPoint(x: b.x - ux * headLength, y: b.y - uy * headLength)
        let head = CGMutablePath()
        head.move(to: b)
        head.addLine(to: CGPoint(x: base.x - uy * halfWidth, y: base.y + ux * halfWidth))
        head.addLine(to: CGPoint(x: base.x + uy * halfWidth, y: base.y - ux * halfWidth))
        head.closeSubpath()
        let shaftEnd = CGPoint(x: b.x - ux * headLength * 0.6, y: b.y - uy * headLength * 0.6)
        return (shaftEnd, head)
    }
}
