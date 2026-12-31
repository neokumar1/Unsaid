import AppKit
import SwiftUI
import UnsaidCore
import UnsaidPress

/// The page with its marks. It scrolls, zooms, and lets you click, draw, move and resize bars.
struct PageView: NSViewRepresentable {
    let desk: Desk
    // Read here, so SwiftUI updates the page when one of them changes.
    let image: CGImage?, markup: Markup, selection: Mark.ID?, page: Int, jumps: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(desk: Desk) {
        self.desk = desk
        (image, markup, selection, page, jumps) = (desk.image, desk.markup, desk.selection, desk.page, desk.jumps)
    }

    func makeNSView(context: Context) -> PageScroller { PageScroller(desk: desk) }

    func updateNSView(_ view: PageScroller, context: Context) {
        view.sheet.reduceMotion = reduceMotion
        view.show(image, page: page)
        view.sheet.show(markup, page: page, selection: selection)
        if view.jumps != jumps { view.jumps = jumps; view.reveal(selection) }
    }
}

final class PageScroller: NSScrollView {
    let sheet: Sheet
    var jumps = 0
    private var shown: (page: Int, size: CGSize)?
    /// Whether the page follows the window's size. It stops when someone zooms.
    private var fits = true

    init(desk: Desk) {
        sheet = Sheet(desk: desk)
        super.init(frame: .zero)
        contentView = Middle()
        documentView = sheet
        hasVerticalScroller = true
        hasHorizontalScroller = true
        allowsMagnification = true
        minMagnification = 0.05
        maxMagnification = 8
        drawsBackground = true
        backgroundColor = Theme.desk
        automaticallyAdjustsContentInsets = false
        contentInsets = NSEdgeInsets(top: 28, left: 0, bottom: 28, right: 0)
        scrollerInsets = NSEdgeInsets(top: -28, left: 0, bottom: -28, right: 0)
        NotificationCenter.default.addObserver(self, selector: #selector(zoomed), name: NSScrollView.didEndLiveMagnifyNotification, object: self)
    }

    required init?(coder: NSCoder) { nil }

    @objc private func zoomed() { fits = false; sheet.rescale() }

    func show(_ image: CGImage?, page: Int) {
        guard sheet.image !== image else { return }
        sheet.image = image
        guard let image else { return }
        let size = CGSize(width: image.width, height: image.height)
        if shown?.page != page || shown?.size != size { fits = shown?.size != size || fits; shown = (page, size); fit() }
    }

    override func layout() {
        super.layout()
        fit()
    }

    private func fit() {
        guard fits, let image = sheet.image, contentSize.width > 60 else { return }
        let room = CGSize(width: contentSize.width - 64, height: contentSize.height - 56)
        // A letter is easier to read at the width of the window than as a whole.
        let whole = min(room.width / Double(image.width), room.height / Double(image.height)), wide = room.width / Double(image.width)
        let scale = image.height > image.width ? min(wide, whole * 1.7) : whole
        let new = min(maxMagnification, max(minMagnification, min(scale, 1.2)))
        guard abs(new - magnification) > 0.0005 else { return }
        magnification = new
        sheet.rescale()
        contentView.setBoundsOrigin(contentView.constrainBoundsRect(CGRect(origin: CGPoint(x: 0, y: -100_000), size: contentView.bounds.size)).origin)
        reflectScrolledClipView(contentView)
    }

    func zoom(by factor: Double) {
        fits = false
        animator().magnification = min(maxMagnification, max(minMagnification, magnification * factor))
        sheet.rescale()
    }

    func zoomToFit() { fits = true; fit() }

    func reveal(_ id: Mark.ID?) {
        guard let id, let frame = sheet.frame(of: id), !visible.contains(frame) else { return }
        let size = contentView.bounds.size
        let place = contentView.constrainBoundsRect(CGRect(origin: CGPoint(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2), size: size)).origin
        if sheet.reduceMotion { contentView.setBoundsOrigin(place) } else {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.3
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1)
                contentView.animator().setBoundsOrigin(place)
            }
        }
        reflectScrolledClipView(contentView)
    }

    private var visible: CGRect { contentView.bounds.insetBy(dx: 20, dy: 20) }

    /// Keeps a page that's smaller than the window in the middle.
    private final class Middle: NSClipView {
        override func constrainBoundsRect(_ proposed: NSRect) -> NSRect {
            var bounds = super.constrainBoundsRect(proposed)
            guard let page = documentView?.frame else { return bounds }
            if bounds.width > page.width { bounds.origin.x = (page.width - bounds.width) / 2 }
            if bounds.height > page.height { bounds.origin.y = (page.height - bounds.height) / 2 }
            return bounds
        }
    }
}

/// The page itself. One point is one pixel of the page's picture.
final class Sheet: NSView {
    private let desk: Desk
    var reduceMotion = false
    var image: CGImage? {
        didSet {
            // Some room around it, so bars at the edge can be reached.
            setFrameSize(image.map { NSSize(width: $0.width, height: $0.height) } ?? .zero)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            paper.contents = image
            paper.frame = bounds
            CATransaction.commit()
            bars.values.flatMap { $0 }.forEach { $0.layer.removeFromSuperlayer() }
            bars = [:]
        }
    }

    private let paper = CALayer(), outline = CAShapeLayer(), draft = CALayer()
    private var bars: [Mark.ID: [Bar]] = [:]
    private var markup = Markup(), page = 0, selection: Mark.ID?
    private var labels: [Mark.ID: String] = [:]
    private var marks: [Mark] = []

    init(desk: Desk) {
        self.desk = desk
        super.init(frame: .zero)
        wantsLayer = true
        paper.shadowOpacity = 0.22
        paper.shadowRadius = 14
        paper.shadowOffset = CGSize(width: 0, height: 4)
        paper.zPosition = -1
        outline.fillColor = nil
        outline.zPosition = 2
        draft.zPosition = 3
        draft.isHidden = true
        draft.backgroundColor = NSColor.black.cgColor
        [paper, outline, draft].forEach { layer?.addSublayer($0) }
        layer?.masksToBounds = false
        clipsToBounds = false
        setAccessibilityElement(false)
        setAccessibilityRole(.group)
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { false }

    // MARK: Showing marks

    func show(_ markup: Markup, page: Int, selection: Mark.ID?) {
        let isNewPage = page != self.page
        (self.markup, self.page, self.selection) = (markup, page, selection)
        marks = markup.outcome.filter { $0.page == page }
        labels = markup.labels
        guard let image else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for id in bars.keys where !marks.contains(where: { $0.id == id }) {
            bars[id]?.forEach { $0.layer.removeFromSuperlayer() }
            bars[id] = nil
        }
        for mark in marks {
            var layers = bars[mark.id] ?? []
            while layers.count > mark.boxes.count { layers.removeLast().layer.removeFromSuperlayer() }
            for (index, box) in mark.boxes.enumerated() {
                // As in the copy: ink over yellow, and a large bar over what lies under it. A yellow one hides nothing.
                defer { layers[index].layer.zPosition = mark.isHidden ? 1 + mark.area / 2 : 0.5 - mark.area / 2 }
                let isNew = index >= layers.count
                if isNew {
                    let bar = Bar()
                    layer?.addSublayer(bar.layer)
                    layers.append(bar)
                }
                layers[index].show(mark, box: index, frame: pixels(box), of: image, look: markup.look(of: mark), label: labels[mark.id],
                                   animated: !isNew && !isNewPage && !reduceMotion, delay: Double(index) * 0.06)
            }
            bars[mark.id] = layers
        }
        CATransaction.commit()
        rescale()
        updateAccessibility()
        window?.invalidateCursorRects(for: self)
    }

    /// Lines keep their thickness at every zoom.
    func rescale() {
        let scale = max(0.01, enclosingScrollView?.magnification ?? 1)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        bars.values.flatMap { $0 }.forEach { $0.edge = 1 / scale }
        guard let frame = selection.flatMap(frame(of:)) else { outline.path = nil; CATransaction.commit(); return }
        let path = CGMutablePath()
        path.addRect(frame.insetBy(dx: -3 / scale, dy: -3 / scale))
        outline.path = path
        outline.lineWidth = 2 / scale
        outline.strokeColor = NSColor.controlAccentColor.cgColor
        CATransaction.commit()
    }

    func frame(of id: Mark.ID) -> CGRect? { marks.first { $0.id == id }.map { pixels($0.frame) } }

    private func pixels(_ box: CGRect) -> CGRect { CGRect(x: box.minX * bounds.width, y: box.minY * bounds.height, width: box.width * bounds.width, height: box.height * bounds.height) }
    private func share(_ box: CGRect) -> CGRect { CGRect(x: box.minX / bounds.width, y: box.minY / bounds.height, width: box.width / bounds.width, height: box.height / bounds.height) }

    // MARK: Mouse

    private enum Drag { case draw(CGPoint), press(Mark.ID, CGPoint), move(Mark, CGPoint), resize(Mark, CGRect, x: Int, y: Int) }
    private var drag: Drag?

    private func mark(at point: CGPoint) -> Mark? {
        let here = marks.filter { $0.boxes.contains { pixels($0).contains(point) } }
        // A small mark on a big one stays within reach, but not one that's hidden below a bar.
        return here.filter { mark in !here.contains { $0.isHidden && $0.covers(mark) && !mark.covers($0) } }.min { $0.area < $1.area }
    }

    /// The edges of the selected mark, a few points wide on screen.
    private func edge(at point: CGPoint) -> (mark: Mark, x: Int, y: Int)? {
        guard let selection, let mark = marks.first(where: { $0.id == selection }), mark.boxes.count == 1 else { return nil }
        let frame = pixels(mark.frame), reach = 6 / max(0.01, enclosingScrollView?.magnification ?? 1)
        guard frame.insetBy(dx: -reach, dy: -reach).contains(point) else { return nil }
        let x = abs(point.x - frame.minX) < reach ? -1 : abs(point.x - frame.maxX) < reach ? 1 : 0
        let y = abs(point.y - frame.minY) < reach ? -1 : abs(point.y - frame.maxY) < reach ? 1 : 0
        return x == 0 && y == 0 ? nil : (mark, x, y)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard image != nil else { return }
        let point = convert(event.locationInWindow, from: nil)
        if let edge = edge(at: point) { drag = .resize(edge.mark, pixels(edge.mark.frame), x: edge.x, y: edge.y) }
        else if let mark = mark(at: point) { drag = .press(mark.id, point) }
        else if event.clickCount == 2 { desk.hideWord(at: CGPoint(x: point.x / bounds.width, y: point.y / bounds.height)); drag = nil }
        else { drag = .draw(point) }
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil), scale = enclosingScrollView?.magnification ?? 1
        autoscroll(with: event)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        switch drag {
        case .press(let id, let start) where hypot(point.x - start.x, point.y - start.y) * scale > 4:
            if let mark = marks.first(where: { $0.id == id }) { drag = .move(mark, start); desk.selection = id }
        case .move(let mark, let start):
            let shifted = moved(mark, by: CGPoint(x: point.x - start.x, y: point.y - start.y))
            for (bar, box) in zip(bars[mark.id] ?? [], shifted) { bar.layer.frame = pixels(box) }
        case .resize(_, let frame, let x, let y): place(resized(frame, to: point, x, y))
        case .draw(let start) where hypot(point.x - start.x, point.y - start.y) * scale > 4:
            place(CGRect(x: min(start.x, point.x), y: min(start.y, point.y), width: abs(point.x - start.x), height: abs(point.y - start.y)).intersection(bounds))
        default: break
        }
    }

    override func mouseUp(with event: NSEvent) {
        defer { drag = nil; draft.isHidden = true }
        let point = convert(event.locationInWindow, from: nil)
        switch drag {
        case .press(let id, _):
            desk.selection = id
            desk.toggle(id)
        case .move(let mark, let start): desk.move(mark.id, to: moved(mark, by: CGPoint(x: point.x - start.x, y: point.y - start.y)))
        case .resize(let mark, let frame, let x, let y): desk.move(mark.id, to: [share(resized(frame, to: point, x, y))])
        case .draw:
            if draft.isHidden || draft.frame.width < 3 || draft.frame.height < 3 { desk.selection = nil } else { desk.draw(share(draft.frame)) }
        case nil: break
        }
    }

    private func place(_ frame: CGRect) { draft.frame = frame; draft.isHidden = false }

    private func moved(_ mark: Mark, by way: CGPoint) -> [CGRect] {
        let frame = pixels(mark.frame)
        let x = min(max(way.x, -frame.minX), bounds.width - frame.maxX), y = min(max(way.y, -frame.minY), bounds.height - frame.maxY)
        return mark.boxes.map { share(pixels($0).offsetBy(dx: x, dy: y)) }
    }

    private func resized(_ frame: CGRect, to point: CGPoint, _ x: Int, _ y: Int) -> CGRect {
        var (left, right, top, bottom) = (frame.minX, frame.maxX, frame.minY, frame.maxY)
        if x < 0 { left = min(point.x, right - 4) } else if x > 0 { right = max(point.x, left + 4) }
        if y < 0 { top = min(point.y, bottom - 4) } else if y > 0 { bottom = max(point.y, top + 4) }
        return CGRect(x: left, y: top, width: right - left, height: bottom - top).intersection(bounds)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect, .cursorUpdate], owner: self))
    }

    override func mouseMoved(with event: NSEvent) { updateCursor(at: convert(event.locationInWindow, from: nil)) }
    override func cursorUpdate(with event: NSEvent) { updateCursor(at: convert(event.locationInWindow, from: nil)) }

    private func updateCursor(at point: CGPoint) {
        let hovered = mark(at: point)
        toolTip = hovered.map { mark in mark.text.isEmpty ? mark.kind.title : mark.text }
        if let edge = edge(at: point) {
            let position: NSCursor.FrameResizePosition = switch (edge.x, edge.y) {
            case (-1, -1): .topLeft
            case (0, -1): .top
            case (1, -1): .topRight
            case (-1, 0): .left
            case (1, 0): .right
            case (-1, 1): .bottomLeft
            case (0, 1): .bottom
            default: .bottomRight
            }
            NSCursor.frameResize(position: position, directions: .all).set()
        } else if hovered != nil { NSCursor.pointingHand.set() } else { NSCursor.crosshair.set() }
    }

    // MARK: Keyboard and menu

    override func keyDown(with event: NSEvent) {
        let step = event.modifierFlags.contains(.shift) ? 10.0 : 1
        switch event.specialKey {
        case .tab: desk.step(1)
        case .backTab: desk.step(-1)
        case .delete, .deleteForward, .backspace: if let selection { desk.remove(selection) }
        case .carriageReturn, .enter: if let selection { desk.toggle(selection) }
        case .leftArrow: nudge(-step, 0)
        case .rightArrow: nudge(step, 0)
        case .upArrow: nudge(0, -step)
        case .downArrow: nudge(0, step)
        case .pageDown: desk.page = min(desk.pageCount - 1, desk.page + 1)
        case .pageUp: desk.page = max(0, desk.page - 1)
        default:
            if event.charactersIgnoringModifiers == " ", let selection { desk.toggle(selection) }
            else if event.charactersIgnoringModifiers == "\u{1B}" { desk.selection = nil }
            else { super.keyDown(with: event) }
        }
    }

    private func nudge(_ x: Double, _ y: Double) {
        guard let selection, let mark = marks.first(where: { $0.id == selection }) else { return }
        desk.move(selection, to: moved(mark, by: CGPoint(x: x, y: y)))
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let mark = mark(at: convert(event.locationInWindow, from: nil)) else { return nil }
        desk.selection = mark.id
        let menu = NSMenu()
        menu.addItem(item(mark.isHidden ? "Show Again" : "Hide") { [desk] in desk.toggle(mark.id) })
        if !mark.text.isEmpty {
            let short = mark.text.count > 32 ? mark.text.prefix(30) + "…" : mark.text[...]
            menu.addItem(item("Hide “\(short)” Everywhere") { [desk] in desk.hide(mark.text, kind: mark.kind) })
        }
        let styles = NSMenuItem(title: "Style", action: nil, keyEquivalent: ""), current = markup.look(of: mark)
        styles.submenu = NSMenu()
        for style in Style.allCases {
            let item = item(style.title) { [desk] in desk.look = Look(style, strength: current.strength) }
            item.state = style == current.style ? .on : .off
            styles.submenu?.addItem(item)
        }
        menu.addItem(styles)
        menu.addItem(.separator())
        menu.addItem(item("Remove Mark") { [desk] in desk.remove(mark.id) })
        return menu
    }

    private func item(_ title: String, _ run: @escaping () -> Void) -> NSMenuItem {
        let action = Action(run), item = NSMenuItem(title: title, action: #selector(Action.act), keyEquivalent: "")
        item.target = action
        // A menu item doesn't keep its target.
        item.representedObject = action
        return item
    }

    private final class Action: NSObject {
        private let run: () -> Void
        init(_ run: @escaping () -> Void) { self.run = run }
        @objc func act() { run() }
    }

    // MARK: VoiceOver

    private func updateAccessibility() {
        setAccessibilityLabel("Page \(page + 1)")
        setAccessibilityElement(true)
        setAccessibilityChildren(marks.map { mark in
            let element = Spoken()
            element.press = { [desk] in desk.selection = mark.id; desk.toggle(mark.id) }
            element.setAccessibilityParent(self)
            element.setAccessibilityRole(.checkBox)
            element.setAccessibilityLabel(mark.text.isEmpty ? mark.kind.title : "\(mark.kind.title): \(mark.text)")
            element.setAccessibilityValue(mark.isHidden ? 1 : 0)
            element.setAccessibilityHelp(mark.isHidden ? "Hidden" : "Not hidden yet")
            let frame = pixels(mark.frame)
            element.place = { [weak self] in self.flatMap { sheet in sheet.window?.convertToScreen(sheet.convert(frame, to: nil)) } ?? .zero }
            return element
        })
    }

    private nonisolated final class Spoken: NSAccessibilityElement {
        // VoiceOver asks on the main thread.
        nonisolated(unsafe) var press: @MainActor () -> Void = {}
        /// Asked for each time, because the page scrolls and zooms.
        nonisolated(unsafe) var place: @MainActor () -> NSRect = { .zero }
        override func accessibilityFrame() -> NSRect {
            let place = place
            return MainActor.assumeIsolated { place() }
        }
        override func accessibilityPerformPress() -> Bool {
            let press = press
            MainActor.assumeIsolated { press() }
            return true
        }
    }
}

/// One bar: yellow below, and the ink that sweeps over it.
private final class Bar {
    let layer = CALayer()
    private let highlight = CALayer(), clip = CALayer(), cover = CALayer()
    private struct Shown: Equatable { var frame: CGRect, look: Look, label: String?, id: UUID }
    private var shown: Shown?
    private var isCovered = false

    var edge = 1.0 { didSet { highlight.borderWidth = edge } }

    init() {
        highlight.borderColor = Theme.edge.cgColor
        clip.masksToBounds = true
        clip.anchorPoint = .zero
        clip.addSublayer(cover)
        [highlight, clip].forEach(layer.addSublayer)
    }

    func show(_ mark: Mark, box index: Int, frame: CGRect, of page: CGImage, look: Look, label: String?, animated: Bool, delay: Double) {
        let new = Shown(frame: frame, look: look, label: label, id: mark.id)
        layer.frame = frame
        if new != shown {
            let size = CGRect(origin: .zero, size: frame.size)
            if shown?.frame != frame { highlight.frame = size; highlight.contents = Self.marked(page, frame) }
            cover.frame = size
            cover.contents = Press.patch(of: page, box: index, of: mark, look: look, label: label)
            clip.position = .zero
            clip.bounds.size.height = size.height
            if isCovered { clip.bounds.size.width = size.width }
            shown = new
        }
        guard mark.isHidden != isCovered else { return }
        isCovered = mark.isHidden
        let width = isCovered ? frame.width : 0
        if animated {
            // From wherever it is right now, so a second click turns it around halfway.
            let sweep = CABasicAnimation(keyPath: "bounds.size.width")
            sweep.fromValue = clip.presentation()?.bounds.width ?? clip.bounds.width
            sweep.toValue = width
            sweep.duration = isCovered ? min(0.34, 0.16 + frame.width / Double(page.width) * 0.4) : 0.14
            sweep.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 0, 0.1, 1)
            sweep.beginTime = isCovered && delay > 0 ? CACurrentMediaTime() + delay : 0
            sweep.fillMode = .backwards
            clip.add(sweep, forKey: "sweep")
        } else { clip.removeAnimation(forKey: "sweep") }
        clip.bounds.size.width = width
    }

    /// The page through yellow ink: white turns yellow, black stays black. On a dark page the letters turn yellow.
    private static func marked(_ page: CGImage, _ frame: CGRect) -> CGImage? {
        guard let part = page.cropping(to: frame.integral), let context = CGContext(data: nil, width: part.width, height: part.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let place = CGRect(x: 0, y: 0, width: part.width, height: part.height)
        context.draw(part, in: place)
        context.setBlendMode(.multiply)
        context.setFillColor(Theme.highlighterInk.cgColor)
        context.fill(place)
        return context.makeImage()
    }
}
