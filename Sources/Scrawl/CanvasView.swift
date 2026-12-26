import AppKit
import Combine

/// ↩ adds a line like Excalidraw; ⌘↩ finishes (as do Esc and clicking away).
private final class CanvasTextView: NSTextView {
    var onCommit: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        let isReturn = event.keyCode == 36 || event.keyCode == 76
        if isReturn, event.modifierFlags.contains(.command) {
            onCommit?()
            return
        }
        super.keyDown(with: event)
    }
}

final class CanvasView: NSView, NSTextViewDelegate {
    weak var controller: OverlayController?
    private let state: DrawState

    private var shapes: [Shape] = []
    private var undoStack: [[Shape]] = []
    private var redoStack: [[Shape]] = []

    // Drawing
    private var current: Shape?
    private var points: [CGPoint] = []
    private var start: CGPoint = .zero

    // Eraser
    private var lastErasePoint: CGPoint?
    private var erasedAny = false

    // Selection
    private enum Handle: CaseIterable { case topLeft, topRight, bottomLeft, bottomRight }
    private enum Grab { case handle(Handle), rotate }
    /// The selection box. It follows a single rotated shape; otherwise it's axis-aligned.
    private struct OrientedBox {
        var rect: CGRect
        var angle: CGFloat = 0
        var center: CGPoint { CGPoint(x: rect.midX, y: rect.midY) }
        private var rotation: CGAffineTransform {
            CGAffineTransform(translationX: center.x, y: center.y).rotated(by: angle).translatedBy(x: -center.x, y: -center.y)
        }
        func toWorld(_ p: CGPoint) -> CGPoint { angle == 0 ? p : p.applying(rotation) }
        func toLocal(_ p: CGPoint) -> CGPoint { angle == 0 ? p : p.applying(rotation.inverted()) }
        func contains(_ p: CGPoint) -> Bool { rect.contains(toLocal(p)) }
    }
    private enum SelectionDrag {
        case move(originals: [UUID: Shape])
        case resize(Handle, box: OrientedBox, originals: [UUID: Shape])
        case rotate(center: CGPoint, originals: [UUID: Shape])
        case marquee(base: Set<UUID>)
    }
    private var selection: Set<UUID> = []
    private var selectionDrag: SelectionDrag?
    private var marquee: CGRect?
    private var preDragShapes: [Shape] = []
    private var dragModified = false

    private static let accent = NSColor(srgbRed: 0x69 / 255.0, green: 0x65 / 255.0, blue: 0xDB / 255.0, alpha: 1)
    private static let selectionPadding: CGFloat = 8
    private static let rotationHandleOffset: CGFloat = 28
    private static let grabRadius: CGFloat = 9

    // Laser
    private struct Laser {
        var shape: Shape
        var ended: CFTimeInterval
    }
    private var lasers: [Laser] = []
    private var laserTimer: Timer?
    private static let laserHold: CFTimeInterval = 0.9
    private static let laserFade: CFTimeInterval = 0.5

    // Text
    private var textView: NSTextView?
    private var pendingText: Shape?
    private var editingExistingText = false

    private struct Style: Equatable {
        var colorIndex: Int
        var width: CGFloat
        var filled: Bool
    }
    private var lastStyle: Style
    private var trackingArea: NSTrackingArea?
    private var drawnBackdrop: Backdrop
    private var stateObserver: AnyCancellable?

    init(frame: NSRect, state: DrawState) {
        self.state = state
        drawnBackdrop = state.backdrop
        lastStyle = Style(colorIndex: state.colorIndex, width: state.width, filled: state.filled)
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

        drawSelection(in: ctx)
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
        if state.tool != .select, !selection.isEmpty {
            selection.removeAll()
            needsDisplay = true
        }
        let style = Style(colorIndex: state.colorIndex, width: state.width, filled: state.filled)
        if style != lastStyle, !selection.isEmpty, controller?.activeCanvas === self {
            applyStyleToSelection(changedFrom: lastStyle)
        }
        lastStyle = style
        restyleEditingText()
        if controller?.activeCanvas === self { refreshCursor() }
    }

    // MARK: Cursor

    func refreshCursor() {
        guard let window else { return }
        // The toolbar (or anything else above us) owns the cursor while the mouse is over it.
        let topmost = NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0)
        guard topmost == window.windowNumber, textView.map({ !$0.frame.contains(mouseLocation) }) ?? true else { return }
        cursor(at: mouseLocation).set()
    }

    private var mouseLocation: CGPoint {
        guard let window else { return .zero }
        return convert(window.mouseLocationOutsideOfEventStream, from: nil)
    }

    private var eraserRadius: CGFloat { max(8, state.width * 2) }

    private func cursor(at p: CGPoint) -> NSCursor {
        switch state.tool {
        case .select: return selectCursor(at: p)
        case .text: return .iBeam
        case .line, .arrow, .rectangle, .ellipse: return .crosshair
        case .eraser: return Cursors.ring(diameter: eraserRadius * 2)
        case .highlighter: return Cursors.dot(color: state.color.withAlphaComponent(0.5), diameter: max(state.width * 4, 12))
        case .pen, .laser: return Cursors.dot(color: state.color, diameter: state.width + 2)
        }
    }

    private func selectCursor(at p: CGPoint) -> NSCursor {
        if case .move = selectionDrag { return .closedHand }
        switch grab(at: p) {
        case .rotate:
            return .crosshair
        case .handle(let handle):
            if #available(macOS 15.0, *) {
                let position: NSCursor.FrameResizePosition
                switch handle {
                case .topLeft: position = .topLeft
                case .topRight: position = .topRight
                case .bottomLeft: position = .bottomLeft
                case .bottomRight: position = .bottomRight
                }
                return .frameResize(position: position, directions: .all)
            }
            return .crosshair
        case nil:
            if let box = selectionBox, box.contains(p) { return .openHand }
            return topShape(at: p) != nil ? .openHand : .arrow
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
        if textView == nil {
            window?.makeKey()
            window?.makeFirstResponder(self)
        }
        refreshCursor()
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        controller?.activeCanvas = self

        // Clicking away finishes the current text; with the text tool it also starts the next one.
        if textView != nil {
            commitText()
            if state.tool != .text { return }
        }
        window?.makeKey()
        window?.makeFirstResponder(self)

        start = p
        points = [p]
        switch state.tool {
        case .select:
            selectMouseDown(at: p, event: event)
        case .text:
            // One click on existing text selects it (double-click edits); elsewhere it starts new text.
            if let hit = shapes.last(where: { $0.isText && $0.hit(p, radius: 0) }) {
                state.tool = .select
                selection = [hit.id]
                beginSelectionDrag()
                selectionDrag = .move(originals: selectedOriginals)
                needsDisplay = true
            } else {
                beginText(at: p, editing: nil)
            }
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
        switch state.tool {
        case .select:
            selectMouseDragged(to: p, flags: event.modifierFlags)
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
        refreshCursor()
    }

    override func mouseUp(with event: NSEvent) {
        switch state.tool {
        case .select:
            selectMouseUp()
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
                    if !state.tool.isFreehand { selectAfterDrawing(shape) }
                }
                invalidate(shape)
            }
            current = nil
        }
        refreshCursor()
    }

    /// Excalidraw-style: after a shape, hand back the Select tool with that shape selected.
    private func selectAfterDrawing(_ shape: Shape) {
        guard Settings.shared.returnToSelect else { return }
        state.tool = .select
        selection = [shape.id]
        needsDisplay = true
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
        case .select, .text, .eraser:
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

    // MARK: Selection

    var hasSelection: Bool { !selection.isEmpty }

    private var selectedShapes: [Shape] { shapes.filter { selection.contains($0.id) } }

    private var selectedOriginals: [UUID: Shape] {
        Dictionary(uniqueKeysWithValues: selectedShapes.map { ($0.id, $0) })
    }

    private var selectionBox: OrientedBox? {
        let pad = Self.selectionPadding
        let selected = selectedShapes
        guard let first = selected.first else { return nil }
        if selected.count == 1, first.rotation != 0, let box = first.box {
            return OrientedBox(rect: box.insetBy(dx: -pad, dy: -pad), angle: first.rotation)
        }
        let union = selected.dropFirst().reduce(first.frame) { $0.union($1.frame) }
        return OrientedBox(rect: union.insetBy(dx: -pad, dy: -pad))
    }

    /// Outlines win over interiors, so a shape sitting inside a big box stays clickable.
    private func topShape(at p: CGPoint) -> Shape? {
        shapes.last { $0.hit(p, radius: 6) } ?? shapes.last { $0.canFill && $0.path.contains(p) }
    }

    private func localCorner(_ handle: Handle, of rect: CGRect) -> CGPoint {
        switch handle {
        case .topLeft: return CGPoint(x: rect.minX, y: rect.minY)
        case .topRight: return CGPoint(x: rect.maxX, y: rect.minY)
        case .bottomLeft: return CGPoint(x: rect.minX, y: rect.maxY)
        case .bottomRight: return CGPoint(x: rect.maxX, y: rect.maxY)
        }
    }

    private func corner(_ handle: Handle, of box: OrientedBox) -> CGPoint {
        box.toWorld(localCorner(handle, of: box.rect))
    }

    private func opposite(_ handle: Handle) -> Handle {
        switch handle {
        case .topLeft: return .bottomRight
        case .topRight: return .bottomLeft
        case .bottomLeft: return .topRight
        case .bottomRight: return .topLeft
        }
    }

    private func localRotationHandle(of rect: CGRect) -> CGPoint {
        CGPoint(x: rect.midX, y: rect.minY - Self.rotationHandleOffset)
    }

    private func rotationHandle(of box: OrientedBox) -> CGPoint {
        box.toWorld(localRotationHandle(of: box.rect))
    }

    private func grab(at p: CGPoint) -> Grab? {
        guard state.tool == .select, let box = selectionBox else { return nil }
        func near(_ q: CGPoint) -> Bool { hypot(p.x - q.x, p.y - q.y) <= Self.grabRadius }
        if near(rotationHandle(of: box)) { return .rotate }
        for handle in Handle.allCases where near(corner(handle, of: box)) { return .handle(handle) }
        return nil
    }

    private func selectMouseDown(at p: CGPoint, event: NSEvent) {
        let shift = event.modifierFlags.contains(.shift)
        let hit = topShape(at: p)
        defer { needsDisplay = true }

        // Double-click edits text, or starts new text on empty canvas.
        if event.clickCount >= 2 {
            if let hit, hit.isText {
                selection.removeAll()
                startText(at: p)
                return
            }
            if hit == nil {
                selection.removeAll()
                beginText(at: p, editing: nil)
                return
            }
        }

        if !shift, let grab = grab(at: p), let box = selectionBox {
            beginSelectionDrag()
            switch grab {
            case .handle(let handle):
                selectionDrag = .resize(handle, box: box, originals: selectedOriginals)
            case .rotate:
                selectionDrag = .rotate(center: box.center, originals: selectedOriginals)
            }
            return
        }

        if let hit {
            if shift {
                if selection.contains(hit.id) { selection.remove(hit.id) } else { selection.insert(hit.id) }
            } else if !selection.contains(hit.id) {
                selection = [hit.id]
            }
            if selection.contains(hit.id) {
                beginSelectionDrag()
                selectionDrag = .move(originals: selectedOriginals)
            }
        } else if !shift, let box = selectionBox, box.contains(p) {
            // Dragging anywhere inside the selection box moves it, like Excalidraw.
            beginSelectionDrag()
            selectionDrag = .move(originals: selectedOriginals)
        } else {
            let base = shift ? selection : []
            selection = base
            selectionDrag = .marquee(base: base)
            marquee = CGRect(origin: p, size: .zero)
        }
    }

    private func beginSelectionDrag() {
        preDragShapes = shapes
        dragModified = false
    }

    private func selectMouseDragged(to p: CGPoint, flags: NSEvent.ModifierFlags) {
        guard let drag = selectionDrag else { return }
        let shift = flags.contains(.shift)
        switch drag {
        case .move(let originals):
            var dx = p.x - start.x, dy = p.y - start.y
            if shift {
                if abs(dx) > abs(dy) { dy = 0 } else { dx = 0 }
            }
            replace(originals) { $0.applying(CGAffineTransform(translationX: dx, y: dy)) }
        case .resize(let handle, let box, let originals):
            let uniform = shift || originals.values.allSatisfy(\.isText)
            // Scale in the box's own (possibly rotated) frame.
            let t = resizeTransform(handle: handle, rect: box.rect, to: box.toLocal(p), uniform: uniform)
            if box.angle == 0 {
                replace(originals) { $0.applying(t) }
            } else {
                replace(originals) { shape in
                    guard let r = shape.box else { return shape.applying(t) }
                    let scaled = r.applying(t).standardized
                    let center = box.toWorld(CGPoint(x: scaled.midX, y: scaled.midY))
                    return shape.withBox(scaled.offsetBy(dx: center.x - scaled.midX, dy: center.y - scaled.midY))
                }
            }
        case .rotate(let center, let originals):
            var angle = atan2(p.y - center.y, p.x - center.x) - atan2(start.y - center.y, start.x - center.x)
            if shift {
                let step = CGFloat.pi / 12
                angle = (angle / step).rounded() * step
            }
            replace(originals) { $0.rotated(by: angle, around: center) }
        case .marquee(let base):
            let r = CGRect(x: min(start.x, p.x), y: min(start.y, p.y), width: abs(p.x - start.x), height: abs(p.y - start.y))
            marquee = r
            selection = base.union(shapes.filter { r.contains($0.frame) }.map(\.id))
        }
        needsDisplay = true
    }

    private func selectMouseUp() {
        if dragModified { recordHistory(from: preDragShapes) }
        selectionDrag = nil
        marquee = nil
        dragModified = false
        needsDisplay = true
    }

    private func replace(_ originals: [UUID: Shape], with transform: (Shape) -> Shape) {
        for i in shapes.indices {
            if let original = originals[shapes[i].id] { shapes[i] = transform(original) }
        }
        dragModified = true
    }

    private func resizeTransform(handle: Handle, rect: CGRect, to p: CGPoint, uniform: Bool) -> CGAffineTransform {
        let grabbed = localCorner(handle, of: rect)
        let anchor = localCorner(opposite(handle), of: rect)
        var sx = (p.x - anchor.x) / (grabbed.x - anchor.x)
        var sy = (p.y - anchor.y) / (grabbed.y - anchor.y)
        if uniform {
            let s = max(abs(sx), abs(sy))
            sx = sx < 0 ? -s : s
            sy = sy < 0 ? -s : s
        }
        func clamp(_ v: CGFloat) -> CGFloat { abs(v) < 0.05 ? (v < 0 ? -0.05 : 0.05) : v }
        return CGAffineTransform(translationX: anchor.x, y: anchor.y)
            .scaledBy(x: clamp(sx), y: clamp(sy))
            .translatedBy(x: -anchor.x, y: -anchor.y)
    }

    private func drawSelection(in ctx: CGContext) {
        let accent = Self.accent.cgColor
        ctx.saveGState()
        defer { ctx.restoreGState() }

        if let m = marquee {
            ctx.setFillColor(Self.accent.withAlphaComponent(0.08).cgColor)
            ctx.fill(m)
            ctx.setStrokeColor(accent)
            ctx.setLineWidth(1)
            ctx.stroke(m)
        }

        guard state.tool == .select, let box = selectionBox else { return }
        ctx.setStrokeColor(accent)
        ctx.setLineWidth(1)

        let selected = selectedShapes
        if selected.count > 1 {
            ctx.setLineDash(phase: 0, lengths: [4, 3])
            for shape in selected { ctx.stroke(shape.frame.insetBy(dx: -4, dy: -4)) }
            ctx.setLineDash(phase: 0, lengths: [])
        }

        // Draw in the box's own frame so a rotated shape gets a rotated box.
        let c = box.center
        ctx.concatenate(CGAffineTransform(translationX: c.x, y: c.y).rotated(by: box.angle).translatedBy(x: -c.x, y: -c.y))
        ctx.stroke(box.rect)

        // Hide handles while dragging so they don't jitter around under the cursor.
        if case .move = selectionDrag { return }

        ctx.setFillColor(NSColor.white.cgColor)
        ctx.setLineWidth(1.5)
        let r = localRotationHandle(of: box.rect)
        let circle = CGRect(x: r.x - 5, y: r.y - 5, width: 10, height: 10)
        ctx.fillEllipse(in: circle)
        ctx.strokeEllipse(in: circle)

        for handle in Handle.allCases {
            let c = localCorner(handle, of: box.rect)
            let square = CGPath(roundedRect: CGRect(x: c.x - 5, y: c.y - 5, width: 10, height: 10), cornerWidth: 3, cornerHeight: 3, transform: nil)
            ctx.addPath(square)
            ctx.drawPath(using: .fillStroke)
        }
    }

    private func applyStyleToSelection(changedFrom old: Style) {
        pushUndo()
        for i in shapes.indices where selection.contains(shapes[i].id) {
            if state.colorIndex != old.colorIndex { shapes[i].color = state.color }
            if state.width != old.width {
                shapes[i].width = state.width
                shapes[i].fontSize = nil
            }
            if state.filled != old.filled, shapes[i].canFill { shapes[i].filled = state.filled }
        }
        needsDisplay = true
    }

    func clearSelection() {
        guard hasSelection else { return }
        selection.removeAll()
        needsDisplay = true
    }

    func selectAll() {
        selection = Set(shapes.map(\.id))
        needsDisplay = true
    }

    func deleteSelection() {
        guard hasSelection else { return }
        pushUndo()
        shapes.removeAll { selection.contains($0.id) }
        selection.removeAll()
        needsDisplay = true
    }

    func duplicateSelection() {
        guard hasSelection else { return }
        pushUndo()
        let copies = selectedShapes.map { shape -> Shape in
            var copy = shape.applying(CGAffineTransform(translationX: 16, y: 16))
            copy.id = UUID()
            return copy
        }
        shapes.append(contentsOf: copies)
        selection = Set(copies.map(\.id))
        needsDisplay = true
    }

    func nudgeSelection(dx: CGFloat, dy: CGFloat) {
        guard hasSelection else { return }
        pushUndo()
        let t = CGAffineTransform(translationX: dx, y: dy)
        for i in shapes.indices where selection.contains(shapes[i].id) {
            shapes[i] = shapes[i].applying(t)
        }
        needsDisplay = true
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

    /// Clicking an existing text edits it, otherwise starts a new one.
    private func startText(at p: CGPoint) {
        if let index = shapes.lastIndex(where: { $0.isText && $0.hit(p, radius: 0) }) {
            let existing = shapes[index]
            pushUndo()
            shapes.remove(at: index)
            invalidate(existing)
            beginText(at: p, editing: existing)
        } else {
            beginText(at: p, editing: nil)
        }
    }

    private func beginText(at p: CGPoint, editing existing: Shape?) {
        let shape = existing ?? Shape(kind: .text("", p), color: state.color, width: state.width)
        let font = shape.font
        let lineHeight = NSLayoutManager().defaultLineHeight(for: font)
        var origin = CGPoint(x: p.x, y: p.y - lineHeight / 2)
        var initial = ""
        if let existing, case .text(let s, let o) = existing.kind {
            origin = o
            initial = s
        }

        let view = CanvasTextView(frame: NSRect(origin: origin, size: NSSize(width: 2, height: lineHeight)))
        view.onCommit = { [weak self] in self?.commitText() }
        view.drawsBackground = false
        view.isRichText = false
        view.importsGraphics = false
        view.allowsUndo = true
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isContinuousSpellCheckingEnabled = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = false
        view.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        view.isHorizontallyResizable = true
        view.isVerticallyResizable = true
        view.minSize = NSSize(width: 2, height: lineHeight)
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        view.delegate = self
        applyTextStyle(to: view, shape: shape)
        view.string = initial

        addSubview(view)
        textView = view
        pendingText = shape
        editingExistingText = existing != nil
        window?.makeKey()
        window?.makeFirstResponder(view)
        view.sizeToFit()
        view.setSelectedRange(NSRange(location: (initial as NSString).length, length: 0))
    }

    private func applyTextStyle(to view: NSTextView, shape: Shape) {
        view.font = shape.font
        view.textColor = shape.color
        view.insertionPointColor = shape.color
        view.typingAttributes = [.font: shape.font, .foregroundColor: shape.color]
        view.minSize.height = NSLayoutManager().defaultLineHeight(for: shape.font)
        view.sizeToFit()
    }

    /// Color and size changes apply to the text being typed.
    private func restyleEditingText() {
        guard let view = textView, var shape = pendingText else { return }
        guard shape.color != state.color || shape.width != state.width else { return }
        shape.color = state.color
        if shape.width != state.width {
            shape.width = state.width
            shape.fontSize = nil
        }
        pendingText = shape
        applyTextStyle(to: view, shape: shape)
    }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.cancelOperation(_:)):
            commitText()
            return true
        default:
            return false
        }
    }

    func textDidEndEditing(_ notification: Notification) {
        commitText()
    }

    func commitText() {
        guard let view = textView, var shape = pendingText else { return }
        textView = nil
        pendingText = nil
        let text = view.string
        let origin = view.frame.origin
        view.removeFromSuperview()
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window else { return }
            if window.firstResponder === window { window.makeFirstResponder(self) }
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            // An emptied existing text is a deletion; its undo entry was pushed when editing began.
            return
        }
        shape.kind = .text(text, origin)
        if !editingExistingText { pushUndo() }
        shapes.append(shape)
        if state.tool == .select {
            selection = [shape.id]
        } else if state.tool == .text {
            selectAfterDrawing(shape)
        }
        needsDisplay = true
    }

    // MARK: History

    private func pushUndo() {
        recordHistory(from: shapes)
    }

    private func recordHistory(from snapshot: [Shape]) {
        undoStack.append(snapshot)
        if undoStack.count > 200 { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    private func pruneSelection() {
        let ids = Set(shapes.map(\.id))
        selection.formIntersection(ids)
    }

    func undo() {
        commitText()
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(shapes)
        shapes = previous
        pruneSelection()
        needsDisplay = true
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(shapes)
        shapes = next
        pruneSelection()
        needsDisplay = true
    }

    func clear() {
        commitText()
        guard !shapes.isEmpty else { return }
        pushUndo()
        shapes.removeAll()
        selection.removeAll()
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
