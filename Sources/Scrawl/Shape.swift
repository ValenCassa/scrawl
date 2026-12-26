import AppKit

struct Shape {
    enum Kind {
        case stroke([CGPoint])
        case line(CGPoint, CGPoint)
        case arrow(CGPoint, CGPoint)
        case rect(CGRect)
        case ellipse(CGRect)
        case text(String, CGPoint)
    }

    var kind: Kind
    var color: NSColor
    var width: CGFloat
    var filled = false
    var highlighter = false
    var glow = false

    var lineWidth: CGFloat {
        if highlighter { return max(width * 4, 12) }
        if glow { return max(width, 4) }
        return width
    }

    var font: NSFont { .systemFont(ofSize: max(16, 12 + width * 3.5), weight: .semibold) }

    func attributedText(_ string: String, alpha: CGFloat = 1) -> NSAttributedString {
        NSAttributedString(string: string, attributes: [
            .font: font,
            .foregroundColor: color.withAlphaComponent(alpha),
        ])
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
            return CGPath(rect: r, transform: nil)
        case .ellipse(let r):
            return CGPath(ellipseIn: r, transform: nil)
        case .text(let s, let origin):
            return CGPath(rect: CGRect(origin: origin, size: attributedText(s).size()), transform: nil)
        }
    }

    var bounds: CGRect {
        var r = path.boundingBoxOfPath
        switch kind {
        case .text:
            return r.insetBy(dx: -4, dy: -4)
        case .arrow(let a, let b):
            r = r.union(Self.arrowGeometry(a, b, lineWidth).head.boundingBoxOfPath)
        default:
            break
        }
        let pad = lineWidth / 2 + (glow ? 24 : 3)
        return r.insetBy(dx: -pad, dy: -pad)
    }

    var isMeaningful: Bool {
        switch kind {
        case .stroke(let points): return !points.isEmpty
        case .line(let a, let b), .arrow(let a, let b): return hypot(b.x - a.x, b.y - a.y) > 3
        case .rect(let r), .ellipse(let r): return r.width > 2 && r.height > 2
        case .text(let s, _): return !s.isEmpty
        }
    }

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
        case .text(let s, let origin):
            attributedText(s, alpha: alpha).draw(at: origin)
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
            return true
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
