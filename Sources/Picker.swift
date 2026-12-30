import AppKit
import Carbon.HIToolbox

/// Dims the screen to choose what to capture. For a screenshot that is a still picture of it.
/// For a screenshot the last area is there to resize, move or capture again. Dragging beside it captures a new one, and Space picks a window.
/// For a recording: drag an area, click a window, or press Return for the whole display.
@MainActor final class Picker {
    /// An area counts from its display's top left corner, in points.
    enum Choice { case area(NSScreen, CGRect), window(CGWindowID) }
    private var panels: [NSPanel] = []
    private var views: [PickView] = []
    private var done: ((Choice?) -> Void)?

    /// `last` counts from the main display's top left corner.
    func choose(recording: Bool, last: CGRect? = nil, on frozen: [CGDirectDisplayID: CGImage] = [:]) async -> Choice? {
        await withCheckedContinuation { c in
            done = { c.resume(returning: $0) }
            for screen in NSScreen.screens {
                let p = KeyPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
                p.level = .screenSaver
                p.isOpaque = false
                p.backgroundColor = .clear
                p.hasShadow = false
                p.animationBehavior = .none
                p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
                let v = PickView(screen, recording: recording)
                v.windows = Self.windows(on: screen)
                // Not shown if the display it was on is gone.
                if let last, CGRect(origin: screen.topLeft, size: screen.frame.size).contains(last) { v.area = last.offsetBy(dx: -screen.topLeft.x, dy: -screen.topLeft.y) }
                v.finish = { [weak self] in self?.close($0) }
                v.key = { [weak self, weak v] in if let v { self?.key($0, v) } }
                if let image = frozen[screen.id] {
                    let still = NSView(frame: v.frame)
                    still.wantsLayer = true
                    still.layer?.contents = image
                    still.addSubview(v)
                    p.contentView = still
                } else {
                    p.contentView = v
                }
                p.setFrame(screen.frame, display: true)
                p.orderFrontRegardless()
                panels.append(p)
                views.append(v)
            }
            let here = views.first { $0.screen.frame.contains(NSEvent.mouseLocation) } ?? views.first
            here?.window?.makeKey()
            here?.window?.makeFirstResponder(here)
        }
    }

    /// Forgets the area that is shown, so a new one can start anywhere.
    func startOver() { views.forEach { $0.clear() } }

    private func key(_ code: Int, _ v: PickView) {
        switch code {
        case kVK_Escape: close(nil)
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if v.recording { return close(.area(v.screen, v.bounds)) }
            // The area can be on another display than the pointer.
            if !v.picking, let v = views.first(where: { $0.area != nil }), let area = v.area { close(.area(v.screen, area)) }
        case kVK_Space where !v.recording:
            views.forEach {
                $0.windows = Self.windows(on: $0.screen)
                $0.picking.toggle()
            }
        default: break
        }
    }

    private func close(_ choice: Choice?) {
        panels.forEach { $0.orderOut(nil) }
        // Off the screen now, not at the next redraw, so nothing of ours is in the picture.
        CATransaction.flush()
        (panels, views) = ([], [])
        NSCursor.arrow.set()
        done?(choice)
        done = nil
    }

    /// Normal windows, front to back, in points from the display's top left corner.
    private static func windows(on screen: NSScreen) -> [(id: CGWindowID, frame: CGRect)] {
        let origin = screen.topLeft
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        return list.compactMap { w in
            guard w[kCGWindowLayer] as? Int == 0, (w[kCGWindowAlpha] as? Double ?? 1) > 0, let id = w[kCGWindowNumber] as? CGWindowID, let b = w[kCGWindowBounds] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b) else { return nil }
            let inside = r.offsetBy(dx: -origin.x, dy: -origin.y).intersection(CGRect(origin: .zero, size: screen.frame.size))
            return inside.width > 40 && inside.height > 40 ? (id, inside) : nil
        }
    }
}

extension NSScreen {
    /// Where this display starts in the top-left based coordinates the capture tools use.
    var topLeft: CGPoint { CGPoint(x: frame.minX, y: (NSScreen.screens.first?.frame.maxY ?? 0) - frame.maxY) }
    var id: CGDirectDisplayID { (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? CGMainDisplayID() }
}

private final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

private final class PickView: NSView {
    /// What the mouse button took hold of.
    enum Grip: Equatable { case new, move, edge(left: Bool, right: Bool, top: Bool, bottom: Bool) }

    let screen: NSScreen
    let recording: Bool
    var windows: [(id: CGWindowID, frame: CGRect)] = []
    var area: CGRect? { didSet { needsDisplay = true } }
    /// Clicking picks a window. For a recording that is always possible, for a screenshot after Space.
    var picking: Bool { didSet { hover = nil; needsDisplay = true } }
    var finish: ((Picker.Choice?) -> Void)?
    var key: ((Int) -> Void)?
    private var hover: (id: CGWindowID, frame: CGRect)? { didSet { if hover?.id != oldValue?.id { needsDisplay = true } } }
    private var grip: Grip?
    private var from = CGPoint.zero
    private var at = CGPoint.zero
    private var before: CGRect?
    private var dragging = false
    private var sliding = false

    init(_ screen: NSScreen, recording: Bool) {
        (self.screen, self.recording, picking) = (screen, recording, recording)
        super.init(frame: CGRect(origin: .zero, size: screen.frame.size))
    }
    required init?(coder: NSCoder) { nil }

    func clear() {
        guard grip == nil else { return }
        area = nil
        picking = recording
        NSCursor.crosshair.set()
    }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .cursorUpdate], owner: self))
    }
    override func cursorUpdate(with e: NSEvent) { cursor(point(e)) }

    // MARK: Mouse

    private func point(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }
    private func window(at p: CGPoint) -> (id: CGWindowID, frame: CGRect)? { windows.first { $0.frame.contains(p) } }

    override func mouseMoved(with e: NSEvent) {
        if picking { hover = window(at: point(e)) }
        cursor(point(e))
    }
    override func mouseEntered(with e: NSEvent) { window?.makeKey(); window?.makeFirstResponder(self) }
    override func mouseExited(with e: NSEvent) { if grip == nil { hover = nil } }

    /// Edges can be taken from both sides. The inside part shrinks with the area, so the middle of a small one can still be moved.
    private func grip(at p: CGPoint) -> Grip {
        guard !picking, let a = area, a.insetBy(dx: -8, dy: -8).contains(p) else { return .new }
        func near(_ d: CGFloat, _ length: CGFloat, _ reach: CGFloat) -> Bool { d < min(reach, length / 3) }
        var (l, r) = (near(p.x - a.minX, a.width, 8), near(a.maxX - p.x, a.width, 8))
        var (t, b) = (near(p.y - a.minY, a.height, 8), near(a.maxY - p.y, a.height, 8))
        guard l || r || t || b else { return .move }
        // Corners are easier to hit than their eight points.
        if t || b { (l, r) = (near(p.x - a.minX, a.width, 20), near(a.maxX - p.x, a.width, 20)) }
        else { (t, b) = (near(p.y - a.minY, a.height, 20), near(a.maxY - p.y, a.height, 20)) }
        return .edge(left: l, right: r, top: t, bottom: b)
    }

    private func cursor(_ p: CGPoint) {
        guard !picking else { return (recording ? NSCursor.crosshair : .pointingHand).set() }
        switch grip ?? grip(at: p) {
        case .new: NSCursor.crosshair.set()
        case .move: (grip == nil ? NSCursor.openHand : .closedHand).set()
        case .edge(let l, let r, let t, let b):
            let place: NSCursor.FrameResizePosition = t ? (l ? .topLeft : r ? .topRight : .top) : b ? (l ? .bottomLeft : r ? .bottomRight : .bottom) : l ? .left : .right
            NSCursor.frameResize(position: place, directions: .all).set()
        }
    }

    override func mouseDown(with e: NSEvent) {
        (from, at, before, dragging) = (point(e), point(e), area, false)
        grip = grip(at: from)
        if picking { hover = window(at: from) }
        cursor(from)
    }

    override func mouseDragged(with e: NSEvent) {
        guard let grip else { return }
        let p = point(e)
        defer { at = p }
        // A window for a screenshot is clicked, not dragged.
        if picking, !recording { return }
        if !dragging, hypot(p.x - from.x, p.y - from.y) < (grip == .new ? 5 : 1) { return }
        dragging = true
        if sliding { from = CGPoint(x: from.x + p.x - at.x, y: from.y + p.y - at.y) }
        let (dx, dy) = (p.x - from.x, p.y - from.y)
        switch grip {
        case .new: area = box(from, p)
        case .move:
            guard let a = before else { return }
            area = CGRect(x: min(max(a.minX + dx, 0), bounds.width - a.width).rounded(), y: min(max(a.minY + dy, 0), bounds.height - a.height).rounded(), width: a.width, height: a.height)
        case .edge(let l, let r, let t, let b):
            guard let a = before else { return }
            // An edge can be pulled past the opposite one.
            area = box(CGPoint(x: a.minX + (l ? dx : 0), y: a.minY + (t ? dy : 0)), CGPoint(x: a.maxX + (r ? dx : 0), y: a.maxY + (b ? dy : 0)))
        }
        cursor(p)
    }

    /// Whole points inside the display. With halves macOS adds a pixel, and the size shown would be wrong.
    private func box(_ p: CGPoint, _ q: CGPoint) -> CGRect {
        func span(_ a: CGFloat, _ b: CGFloat, _ limit: CGFloat) -> (CGFloat, CGFloat) {
            let low = min(max(min(a, b), 0), limit - 1).rounded(.down), high = min(max(max(a, b), 0), limit).rounded()
            return (low, max(high - low, 1))
        }
        let (x, w) = span(p.x, q.x, bounds.width), (y, h) = span(p.y, q.y, bounds.height)
        return CGRect(x: x, y: y, width: w, height: h)
    }

    override func mouseUp(with e: NSEvent) {
        guard let grip else { return }
        let dragged = dragging
        (self.grip, dragging, sliding) = (nil, false, false)
        needsDisplay = true
        cursor(point(e))
        if !dragged {
            if recording { return finish?(.area(screen, hover?.frame ?? bounds)) ?? () }
            if picking { return hover.map { finish?(.window($0.id)) } ?? () }
            if e.clickCount == 2, grip != .new, let area { finish?(.area(screen, area)) }
            return
        }
        guard grip == .new, let a = area else { return }
        // Too small to be meant.
        let least: CGFloat = recording ? 16 : 5
        if a.width < least || a.height < least { area = before } else { finish?(.area(screen, a)) }
    }
    override func rightMouseDown(with e: NSEvent) { finish?(nil) }

    override func keyDown(with e: NSEvent) {
        let code = Int(e.keyCode)
        if grip == nil || code == kVK_Escape { return e.isARepeat ? () : key?(code) ?? () }
        // As in macOS: Space held during a drag moves the new area.
        if code == kVK_Space, grip == .new, dragging { sliding = true }
    }
    override func keyUp(with e: NSEvent) { if Int(e.keyCode) == kVK_Space { sliding = false } }

    // MARK: Drawing

    override func draw(_ dirty: CGRect) {
        NSColor.black.withAlphaComponent(0.32).setFill()
        bounds.fill()
        guard let shown = picking && !dragging ? hover?.frame : area else {
            let text = recording ? "Drag an area, click a window, or press Return for the whole screen" : picking ? "Click a window, or press Space to drag an area" : "Drag an area, or press Space to pick a window"
            return label(text, CGPoint(x: bounds.midX, y: bounds.midY))
        }
        // Not fully clear: a fully clear pixel would let clicks through to the window behind.
        NSColor.black.withAlphaComponent(0.01).setFill()
        shown.fill(using: .copy)
        NSColor.white.setStroke()
        let line = NSBezierPath(rect: shown.insetBy(dx: -0.5, dy: -0.5))
        line.lineWidth = 1
        line.stroke()
        let resting = !picking && grip == nil
        if !picking, grip != .new { handles(shown) }
        let scale = window?.backingScaleFactor ?? 2
        let size = "\(Int(shown.width * scale)) × \(Int(shown.height * scale))"
        label(resting ? "\(size)   Return to capture   ⌘⇧4 for a new area" : size, CGPoint(x: shown.midX, y: shown.maxY + 36 < bounds.maxY ? shown.maxY + 24 : shown.minY > 36 ? shown.minY - 24 : shown.maxY - 28))
    }

    private func handles(_ a: CGRect) {
        for (x, y) in [(0, 0), (0.5, 0), (1, 0), (0, 0.5), (1, 0.5), (0, 1), (0.5, 1), (1, 1)] {
            // No room for the middle ones on a small area.
            if (x == 0.5 && a.width < 48) || (y == 0.5 && a.height < 48) { continue }
            let c = CGPoint(x: min(max(a.minX + a.width * x, 5), bounds.width - 5), y: min(max(a.minY + a.height * y, 5), bounds.height - 5))
            let dot = NSBezierPath(ovalIn: CGRect(x: c.x - 4.5, y: c.y - 4.5, width: 9, height: 9))
            NSColor.white.setFill()
            dot.fill()
            NSColor.black.withAlphaComponent(0.5).setStroke()
            dot.lineWidth = 1
            dot.stroke()
        }
    }

    private func label(_ text: String, _ at: CGPoint) {
        let s = NSAttributedString(string: text, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.white])
        let size = s.size()
        let (w, h) = (size.width + 18, size.height + 8)
        let box = CGRect(x: min(max(at.x - w / 2, 6), bounds.width - w - 6), y: at.y - h / 2, width: w, height: h)
        NSColor.black.withAlphaComponent(0.75).setFill()
        NSBezierPath(roundedRect: box, xRadius: 6, yRadius: 6).fill()
        s.draw(at: CGPoint(x: box.minX + 9, y: box.minY + 4))
    }
}
