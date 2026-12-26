import AppKit
import Combine

final class CanvasView: NSView, NSTextFieldDelegate {
    weak var controller: OverlayController?
    private let state: DrawState

    private var shapes: [Shape] = []
    private var undoStack: [[Shape]] = []
    private var redoStack: [[Shape]] = []

    private var current: Shape?
    private var points: [CGPoint] = []
    private var start: CGPoint = .zero

    private var lastErasePoint: CGPoint?
    private var erasedAny = false

    private struct Laser {
        var shape: Shape
        var ended: CFTimeInterval
    }
    private var lasers: [Laser] = []
    private var laserTimer: Timer?
    private static let laserHold: CFTimeInterval = 0.9
    private static let laserFade: CFTimeInterval = 0.5

    private var textField: NSTextField?
    private var pendingText: Shape?

    private var trackingArea: NSTrackingArea?
    private var drawnBackdrop: Backdrop
    private var stateObserver: AnyCancellable?

    init(frame: NSRect, state: DrawState) {
        self.state = state
        drawnBackdrop = state.backdrop
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        stateObserver = state.objectWillChange.sink { [weak self] in
            DispatchQueue.main.async { self?.stateDidChange() }
        }
    }

    required init?(coder: NSCoder) { fatalError("not supported") }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        backdropColor.setFill()
        dirtyRect.fill(using: .copy)

        for shape in shapes where shape.bounds.intersects(dirtyRect) {
            shape.draw(in: ctx)
        }
        current?.draw(in: ctx)

        let now = CACurrentMediaTime()
        for laser in lasers where laser.shape.bounds.intersects(dirtyRect) {
            laser.shape.draw(in: ctx, alpha: laserAlpha(laser, now: now))
        }
    }

    private var backdropColor: NSColor {
        switch state.backdrop {
        // Not fully transparent, so clicks land on the overlay instead of the app below.
        case .none: return NSColor(white: 0, alpha: 1.0 / 255.0)
        case .whiteboard: return .white
        case .blackboard: return NSColor(srgbRed: 0.11, green: 0.11, blue: 0.12, alpha: 1)
        }
    }

    private func stateDidChange() {
        if state.backdrop != drawnBackdrop {
            drawnBackdrop = state.backdrop
            needsDisplay = true
        }
        if controller?.activeCanvas === self { refreshCursor() }
    }

    // MARK: Cursor

    func refreshCursor() {
        cursor.set()
    }

    private var eraserRadius: CGFloat { max(8, state.width * 2) }

    private var cursor: NSCursor {
        switch state.tool {
        case .text: return .iBeam
        case .line, .arrow, .rectangle, .ellipse: return .crosshair
        case .eraser: return Cursors.ring(diameter: eraserRadius * 2)
        case .highlighter: return Cursors.dot(color: state.color.withAlphaComponent(0.5), diameter: max(state.width * 4, 12))
        case .pen, .laser: return Cursors.dot(color: state.color, diameter: state.width + 2)
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect, .cursorUpdate],
            owner: self
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func cursorUpdate(with event: NSEvent) { refreshCursor() }
    override func mouseMoved(with event: NSEvent) { refreshCursor() }

    override func mouseEntered(with event: NSEvent) {
        guard controller?.isActive == true else { return }
        controller?.activeCanvas = self
        if textField == nil {
            window?.makeKey()
            window?.makeFirstResponder(self)
        }
        refreshCursor()
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        controller?.activeCanvas = self

        if textField != nil {
            commitText()
            return
        }
        window?.makeKey()
        window?.makeFirstResponder(self)

        start = p
        points = [p]
        switch state.tool {
        case .text:
            beginText(at: p)
        case .eraser:
            pushUndo()
            erasedAny = false
            lastErasePoint = p
            erase(at: p)
        default:
            current = buildShape(to: p, flags: event.modifierFlags)
            invalidate(current)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        refreshCursor()
        switch state.tool {
        case .text:
            return
        case .eraser:
            erase(from: lastErasePoint ?? p, to: p)
            lastErasePoint = p
        case let tool where tool.isFreehand:
            if let last = points.last, hypot(p.x - last.x, p.y - last.y) < 1 { return }
            points.append(p)
            current = buildShape(to: p, flags: event.modifierFlags)
            invalidateStrokeTail()
        default:
            let old = current
            current = buildShape(to: p, flags: event.modifierFlags)
            invalidate(old)
            invalidate(current)
        }
    }

    override func mouseUp(with event: NSEvent) {
        switch state.tool {
        case .text:
            break
        case .eraser:
            if !erasedAny { _ = undoStack.popLast() }
            lastErasePoint = nil
        case .laser:
            if let shape = current {
                lasers.append(Laser(shape: shape, ended: CACurrentMediaTime()))
                startLaserTimer()
            }
            current = nil
        default:
            if let shape = current {
                if shape.isMeaningful {
                    pushUndo()
                    shapes.append(shape)
                }
                invalidate(shape)
            }
            current = nil
        }
    }

    private func buildShape(to p: CGPoint, flags: NSEvent.ModifierFlags) -> Shape? {
        var shape = Shape(kind: .stroke(points), color: state.color, width: state.width)
        switch state.tool {
        case .pen:
            break
        case .highlighter:
            shape.highlighter = true
        case .laser:
            shape.glow = true
        case .line, .arrow:
            let end = flags.contains(.shift) ? snapAngle(from: start, to: p) : p
            shape.kind = state.tool == .line ? .line(start, end) : .arrow(start, end)
        case .rectangle, .ellipse:
            let r = shapeRect(to: p, square: flags.contains(.shift), fromCenter: flags.contains(.option))
            shape.kind = state.tool == .rectangle ? .rect(r) : .ellipse(r)
            shape.filled = state.filled
        case .text, .eraser:
            return nil
        }
        return shape
    }

    private func snapAngle(from a: CGPoint, to b: CGPoint) -> CGPoint {
        let dx = b.x - a.x, dy = b.y - a.y
        let step = CGFloat.pi / 4
        let angle = (atan2(dy, dx) / step).rounded() * step
        let length = hypot(dx, dy)
        return CGPoint(x: a.x + cos(angle) * length, y: a.y + sin(angle) * length)
    }

    private func shapeRect(to p: CGPoint, square: Bool, fromCenter: Bool) -> CGRect {
        var dx = p.x - start.x, dy = p.y - start.y
        if square {
            let side = max(abs(dx), abs(dy))
            dx = dx < 0 ? -side : side
            dy = dy < 0 ? -side : side
        }
        if fromCenter {
            return CGRect(x: start.x - abs(dx), y: start.y - abs(dy), width: abs(dx) * 2, height: abs(dy) * 2)
        }
        return CGRect(x: min(start.x, start.x + dx), y: min(start.y, start.y + dy), width: abs(dx), height: abs(dy))
    }

    private func invalidate(_ shape: Shape?) {
        if let shape { setNeedsDisplay(shape.bounds) }
    }

    private func invalidateStrokeTail() {
        guard let shape = current, let first = points.last else { return }
        var r = CGRect(origin: first, size: .zero)
        for p in points.suffix(4) { r = r.union(CGRect(origin: p, size: .zero)) }
        let pad = shape.lineWidth / 2 + (shape.glow ? 24 : 4)
        setNeedsDisplay(r.insetBy(dx: -pad, dy: -pad))
    }

    // MARK: Eraser

    private func erase(from a: CGPoint, to b: CGPoint) {
        let step = max(eraserRadius / 2, 2)
        let steps = max(1, Int(hypot(b.x - a.x, b.y - a.y) / step))
        for i in 0...steps {
            let t = CGFloat(i) / CGFloat(steps)
            erase(at: CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
        }
    }

    private func erase(at p: CGPoint) {
        let radius = eraserRadius
        shapes.removeAll { shape in
            guard shape.hit(p, radius: radius) else { return false }
            setNeedsDisplay(shape.bounds)
            erasedAny = true
            return true
        }
    }

    // MARK: Laser

    private func laserAlpha(_ laser: Laser, now: CFTimeInterval) -> CGFloat {
        let t = (now - laser.ended - Self.laserHold) / Self.laserFade
        return CGFloat(min(max(1 - t, 0), 1))
    }

    private func startLaserTimer() {
        guard laserTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tickLasers() }
        }
        RunLoop.main.add(timer, forMode: .common)
        laserTimer = timer
    }

    private func tickLasers() {
        let now = CACurrentMediaTime()
        for laser in lasers where now - laser.ended > Self.laserHold {
            setNeedsDisplay(laser.shape.bounds)
        }
        lasers.removeAll { now - $0.ended > Self.laserHold + Self.laserFade }
        if lasers.isEmpty {
            laserTimer?.invalidate()
            laserTimer = nil
        }
    }

    // MARK: Text

    private func beginText(at p: CGPoint) {
        let proto = Shape(kind: .text("", p), color: state.color, width: state.width)
        let font = proto.font
        let field = NSTextField(string: "")
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = font
        field.textColor = state.color
        field.delegate = self
        field.usesSingleLineMode = true
        field.cell?.wraps = false
        field.cell?.isScrollable = true
        let height = ceil(font.ascender - font.descender + font.leading) + 4
        field.frame = NSRect(x: p.x - 2, y: p.y - height / 2, width: 80, height: height)
        addSubview(field)
        textField = field
        pendingText = proto
        window?.makeFirstResponder(field)
        (field.currentEditor() as? NSTextView)?.insertionPointColor = state.color
    }

    func controlTextDidChange(_ notification: Notification) {
        guard let field = textField, let font = field.font else { return }
        let width = (field.stringValue as NSString).size(withAttributes: [.font: font]).width
        field.frame.size.width = max(80, ceil(width) + 24)
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        commitText()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.cancelOperation(_:)) || selector == #selector(NSResponder.insertNewline(_:)) {
            commitText()
            return true
        }
        return false
    }

    func commitText() {
        guard let field = textField, var shape = pendingText else { return }
        textField = nil
        pendingText = nil
        let text = field.stringValue
        let origin = CGPoint(x: field.frame.minX + 2, y: field.frame.minY + 2)
        field.removeFromSuperview()
        window?.makeFirstResponder(self)
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        shape.kind = .text(text, origin)
        pushUndo()
        shapes.append(shape)
        invalidate(shape)
    }

    // MARK: History

    private func pushUndo() {
        undoStack.append(shapes)
        if undoStack.count > 200 { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    func undo() {
        commitText()
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(shapes)
        shapes = previous
        needsDisplay = true
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(shapes)
        shapes = next
        needsDisplay = true
    }

    func clear() {
        commitText()
        guard !shapes.isEmpty else { return }
        pushUndo()
        shapes.removeAll()
        needsDisplay = true
    }

    // MARK: Keyboard

    override func keyDown(with event: NSEvent) {
        if controller?.handleKey(event) != true {
            super.keyDown(with: event)
        }
    }

    // Without a main menu, ⌘-shortcuts arrive here first.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self else { return super.performKeyEquivalent(with: event) }
        return controller?.handleKey(event) == true || super.performKeyEquivalent(with: event)
    }
}
