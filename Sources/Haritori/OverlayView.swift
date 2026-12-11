import AppKit
import Carbon.HIToolbox

/// Draws the dimming, the selection and the magnifier over one screen's frozen screenshot,
/// and turns mouse and keys into a selection. Coordinates are view points, origin bottom-left.
final class OverlayView: NSView, NSTextFieldDelegate {
    let image: CGImage
    let scale: CGFloat
    private let windowRects: [CGRect]
    private unowned let session: CaptureSession

    private(set) var selection: CGRect?
    private var hover: CGRect?
    private var mouse = CGPoint.zero
    private enum Drag {
        case new(CGPoint)
        case move(CGPoint, CGRect)
        case resize((Bool, Bool, Bool, Bool), CGRect)
        case draw
        /// Moving the picked annotation: where the drag began and the annotations as they were then.
        case shift(CGPoint, [Annotation])
    }
    private var drag: Drag?
    /// Dragging the selection itself, as opposed to drawing on it.
    private var selecting: Bool {
        switch drag {
        case .new, .move, .resize: return true
        case .draw, .shift, nil: return false
        }
    }

    // Annotations
    private var tool: Annotation.Kind?
    private var annotations: [Annotation] = []
    // Undo history: whole lists, so drawing, moving and deleting all undo the same way.
    private var undoStack: [[Annotation]] = []
    private var redoStack: [[Annotation]] = []
    /// The annotation picked with the mouse (no tool active): drawn with a dashed frame, movable, deletable.
    private var picked: Int?
    private var shiftSaved = false
    /// The wheel chose `hover`; keep it while the mouse stays inside it.
    private var wheelPicked = false
    private var wheelAccum: CGFloat = 0
    private var current: Annotation?
    private var textField: NSTextField?
    private let palette: [NSColor] = [.systemRed, .systemYellow, .systemGreen, .systemBlue, .white, .black]
    private let widths: [CGFloat] = [2, 4, 7]
    private var color = NSColor.systemRed
    private var width: CGFloat = 4
    /// Once something is drawn or a tool is picked, the selection no longer moves.
    private var locked: Bool { tool != nil || !annotations.isEmpty || current != nil }

    init(frame: CGRect, image: CGImage, windowRects: [CGRect], session: CaptureSession) {
        self.image = image
        self.scale = CGFloat(image.width) / frame.width
        self.windowRects = windowRects
        self.session = session
        super.init(frame: frame)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .cursorUpdate, .activeAlways, .inVisibleRect], owner: self))
        updateToolbar()
    }

    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Toolbar

    private var toolButtons: [HoverButton] = []
    private var colorButtons: [NSButton] = []
    private var widthButtons: [HoverButton] = []
    private var optionsRow = NSStackView()

    private func button(_ symbol: String, _ tip: String, size: CGFloat = 14, tag: Int = 0, _ action: Selector) -> HoverButton {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: tip)?
            .withSymbolConfiguration(.init(pointSize: size, weight: .regular)) ?? NSImage()
        let button = HoverButton(image: image, target: self, action: action)
        button.contentTintColor = .white
        button.isBordered = false
        // Not toolTip: the system's appears late, and under this window's level. showTip is immediate.
        button.tip = tip
        button.onHover = { [weak self] button, inside in self?.showTip(inside ? button : nil) }
        button.tag = tag
        return button
    }

    private lazy var tipLabel: NSTextField = {
        let label = NSTextField(labelWithString: "")
        label.font = .systemFont(ofSize: 11)
        label.textColor = .white
        label.alignment = .center
        label.wantsLayer = true
        label.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.85).cgColor
        label.layer?.cornerRadius = 4
        label.isHidden = true
        addSubview(label)
        return label
    }()

    /// The name of the toolbar button under the pointer, just below the toolbar (above it at the screen's bottom).
    private func showTip(_ button: HoverButton?) {
        guard let button, !toolbar.isHidden else { return tipLabel.isHidden = true }
        tipLabel.stringValue = button.tip
        let size = CGSize(width: tipLabel.fittingSize.width + 12, height: 18)
        let over = button.convert(button.bounds, to: self)
        let y = toolbar.frame.minY - size.height - 4 >= 0 ? toolbar.frame.minY - size.height - 4 : toolbar.frame.maxY + 4
        tipLabel.frame = CGRect(x: min(max(over.midX - size.width / 2, 0), bounds.width - size.width), y: y, width: size.width, height: size.height)
        tipLabel.isHidden = false
    }

    private func swatch(_ color: NSColor, selected: Bool) -> NSImage {
        NSImage(size: CGSize(width: 18, height: 18), flipped: false) { rect in
            color.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 3, dy: 3)).fill()
            NSColor.white.withAlphaComponent(selected ? 1 : 0.35).setStroke()
            let ring = NSBezierPath(ovalIn: rect.insetBy(dx: 1.5, dy: 1.5))
            ring.lineWidth = selected ? 2 : 1
            ring.stroke()
            return true
        }
    }

    private lazy var toolbar: NSStackView = {
        let tools: [(Annotation.Kind, String, String)] = [
            (.rect, "rectangle", L("Rectangle", "矩形", "四角形")), (.ellipse, "circle", L("Ellipse", "椭圆", "楕円")), (.arrow, "arrow.up.right", L("Arrow", "箭头", "矢印")),
            (.pen, "pencil", L("Pen", "画笔", "ペン")), (.text, "textformat", L("Text", "文字", "テキスト")), (.number, "1.circle", L("Number", "序号", "番号")),
            (.mosaic, "square.grid.3x3.fill", L("Mosaic", "马赛克", "モザイク"))]
        toolButtons = tools.map { button($0.1, $0.2, tag: $0.0.rawValue, #selector(toolPicked)) }
        func separator() -> NSView {
            let line = NSView()
            line.wantsLayer = true
            line.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.25).cgColor
            line.widthAnchor.constraint(equalToConstant: 1).isActive = true
            line.heightAnchor.constraint(equalToConstant: 18).isActive = true
            return line
        }
        let row = NSStackView(views: toolButtons + [
            separator(),
            button("arrow.uturn.backward", L("Undo ⌘Z", "撤销 ⌘Z", "取り消す ⌘Z"), #selector(undo)), button("arrow.uturn.forward", L("Redo ⇧⌘Z", "重做 ⇧⌘Z", "やり直す ⇧⌘Z"), #selector(redo)),
            separator(),
            button("text.viewfinder", L("Recognize text ⌘O (⇧⌘C copies it)", "识别文字 ⌘O（⇧⌘C 直接复制文字）", "文字を認識 ⌘O（⇧⌘C でコピー）"), #selector(toolbarOCR)),
            button("doc.on.doc", L("Copy Enter", "复制 Enter", "コピー Enter"), #selector(toolbarCopy)),
            button("square.and.arrow.down", L("Save ⌘S", "保存 ⌘S", "保存 ⌘S"), #selector(toolbarSave)),
            button("pin", L("Pin ⌘T", "贴图 ⌘T", "ピン留め ⌘T"), #selector(toolbarPin)),
            button("arrow.up.and.down.text.horizontal", L("Long screenshot ⌘L", "长截图 ⌘L", "長いスクリーンショット ⌘L"), #selector(toolbarLong)),
            button("xmark", L("Cancel Esc", "取消 Esc", "キャンセル Esc"), #selector(toolbarCancel))])
        row.spacing = 4
        colorButtons = palette.indices.map { button("circle", L("Color", "颜色", "色"), tag: $0, #selector(colorPicked)) }
        widthButtons = widths.indices.map { button("circle.fill", L("Width", "粗细", "太さ"), size: 5 + CGFloat($0) * 4, tag: $0, #selector(widthPicked)) }
        optionsRow = NSStackView(views: colorButtons + widthButtons)
        optionsRow.spacing = 4
        let stack = NSStackView(views: [row, optionsRow])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 6, left: 12, bottom: 6, right: 12)
        stack.appearance = NSAppearance(named: .darkAqua)
        stack.wantsLayer = true
        stack.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.8).cgColor
        stack.layer?.cornerRadius = 6
        stack.isHidden = true
        addSubview(stack)
        return stack
    }()

    /// Show which tool, color and width are picked; the options row only appears with a tool.
    private func updateToolbar() {
        _ = toolbar
        for b in toolButtons { b.selected = b.tag == tool?.rawValue }
        for b in colorButtons { b.image = swatch(palette[b.tag], selected: palette[b.tag] == color) }
        for b in widthButtons { b.selected = widths[b.tag] == width }
        optionsRow.isHidden = tool == nil
        refresh()
    }

    @objc private func toolPicked(_ sender: NSButton) {
        commitText()
        picked = nil
        tool = tool?.rawValue == sender.tag ? nil : Annotation.Kind(rawValue: sender.tag)
        updateToolbar()
    }

    @objc private func colorPicked(_ sender: NSButton) {
        color = palette[sender.tag]
        textField?.textColor = color
        updateToolbar()
    }

    @objc private func widthPicked(_ sender: NSButton) {
        width = widths[sender.tag]
        updateToolbar()
    }

    @objc private func undo() {
        commitText()
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(annotations)
        annotations = previous
        picked = nil
        refresh()
    }

    @objc private func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(annotations)
        annotations = next
        picked = nil
        refresh()
    }

    /// Remember the annotations as they are, before changing them.
    private func saveForUndo() {
        undoStack.append(annotations)
        redoStack = []
    }

    private func push(_ annotation: Annotation) {
        saveForUndo()
        annotations.append(annotation)
    }

    private func deletePicked() {
        guard let i = picked else { return }
        saveForUndo()
        annotations.remove(at: i)
        picked = nil
        refresh()
    }

    // MARK: Text tool

    private func beginText(at p: CGPoint, in selection: CGRect) {
        let field = NSTextField(string: "")
        field.font = .systemFont(ofSize: Annotation.fontSize(forWidth: width))
        field.textColor = color
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.delegate = self
        // Lines wrap at the selection's right edge; Shift+Return starts a new line. The field grows downward as it fills.
        field.usesSingleLineMode = false
        field.maximumNumberOfLines = 0
        field.lineBreakMode = .byWordWrapping
        field.cell?.wraps = true
        field.cell?.isScrollable = false
        let height = field.fittingSize.height
        field.frame = CGRect(x: p.x, y: p.y - height / 2, width: max(60, selection.maxX - p.x), height: height)
        addSubview(field)
        textField = field
        window?.makeFirstResponder(field)
    }

    /// Turn the text being typed into an annotation.
    private func commitText() {
        guard let field = textField, let font = field.font else { return }
        textField = nil
        let text = field.stringValue, frame = field.frame
        field.removeFromSuperview()
        window?.makeFirstResponder(self)
        guard !text.isEmpty else { return }
        // The field draws its text 2pt in from each side and from the top down.
        push(Annotation(kind: .text, points: [CGPoint(x: frame.minX + 2, y: frame.maxY), CGPoint(x: frame.width - 4, y: 0)],
                        color: field.textColor ?? color, width: font.pointSize, text: text))
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        commitText()
        refresh()
    }

    /// Grow the field downward to fit what is typed, keeping its top where it is.
    func controlTextDidChange(_ obj: Notification) {
        guard let field = textField, let font = field.font else { return }
        let text = NSAttributedString(string: field.stringValue + " ", attributes: [.font: font])
        let height = ceil(text.boundingRect(with: CGSize(width: field.frame.width - 4, height: .greatestFiniteMagnitude),
                                            options: [.usesLineFragmentOrigin]).height) + 2
        // At the selection's bottom edge the text moves up instead of running out of the picture.
        let y = max(field.frame.maxY - height, min(selection?.minY ?? 0, field.frame.minY))
        field.frame = CGRect(x: field.frame.minX, y: y, width: field.frame.width, height: height)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(insertNewline(_:)), NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
            textView.insertNewlineIgnoringFieldEditor(nil)
            return true
        }
        guard selector == #selector(cancelOperation(_:)) else { return false }
        control.stringValue = ""
        commitText()
        refresh()
        return true
    }

    /// Checks that annotations land on the right pixels of the output (view points -> crop pixels).
    static func selfTest() {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let white = CGContext(data: nil, width: 200, height: 200, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        white.setFillColor(.white)
        white.fill(CGRect(x: 0, y: 0, width: 200, height: 200))
        let session = CaptureSession()
        let view = OverlayView(frame: CGRect(x: 0, y: 0, width: 100, height: 100), image: white.makeImage()!, windowRects: [], session: session)
        view.selection = CGRect(x: 10, y: 10, width: 50, height: 50)
        // A red disc of radius 12pt centered 10pt right of and 40pt above the selection's bottom-left corner.
        view.annotations = [Annotation(kind: .number, points: [CGPoint(x: 20, y: 50)], color: .red, width: 2, text: "1")]
        let out = view.renderedSelection()!
        assert(out.width == 100 && out.height == 100)
        func rgb(_ x: Int, _ y: Int) -> [UInt8] {
            var p = [UInt8](repeating: 0, count: 4)
            let c = CGContext(data: &p, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.draw(out.cropping(to: CGRect(x: x, y: y, width: 1, height: 1))!, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return Array(p[0..<3])
        }
        // 8pt left of the disc's center: 4px from the left, 20px from the top of the crop.
        let disc = rgb(4, 20), corner = rgb(90, 90)
        assert(disc[0] > 200 && disc[1] < 80, "annotation missing at its place: \(disc)")
        assert(corner == [255, 255, 255], "annotation drawn in the wrong place: \(corner)")
    }

    // MARK: Output

    /// The selected part of the screenshot with the annotations drawn in, at full pixel size.
    func renderedSelection(annotated: Bool = true) -> CGImage? {
        commitText()
        guard let s = selection, s.width >= 1, s.height >= 1 else { return nil }
        let px = Geometry.pixelRect(s, viewHeight: bounds.height, scale: scale)
        guard let cropped = image.cropping(to: px) else { return nil }
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        func context(_ space: CGColorSpace?) -> CGContext? {
            space.flatMap { CGContext(data: nil, width: cropped.width, height: cropped.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: $0, bitmapInfo: info) }
        }
        guard annotated, !annotations.isEmpty, let ctx = context(cropped.colorSpace) ?? context(CGColorSpace(name: CGColorSpace.sRGB)) else {
            return cropped
        }
        ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: cropped.width, height: cropped.height))
        // View points -> pixels of the crop (px, not s: pixelRect rounds outward).
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: -px.minX / scale, y: -(bounds.height - px.maxY / scale))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        annotations.forEach { $0.draw(in: ctx, source: image, viewHeight: bounds.height, scale: scale) }
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage() ?? cropped
    }

    @objc private func toolbarOCR() { session.finish(.ocr, from: self) }
    @objc private func toolbarCopy() { session.finish(.copy, from: self) }
    @objc private func toolbarSave() { session.finish(.save, from: self) }
    @objc private func toolbarPin() { session.finish(.pin, from: self) }
    @objc private func toolbarLong() { session.finish(.long, from: self) }
    @objc private func toolbarCancel() { session.cancel() }

    /// Redraw, and show the toolbar under the finished selection's right corner (inside it when there is no room below).
    private func refresh() {
        needsDisplay = true
        defer { updateCursor() }
        guard let s = selection, !selecting else {
            if !toolbar.isHidden {
                toolbar.isHidden = true
                tipLabel.isHidden = true
            }
            return
        }
        let size = toolbar.fittingSize
        let y = s.minY - size.height - 6 >= 0 ? s.minY - size.height - 6 : s.minY + 6
        let frame = CGRect(x: min(max(s.maxX - size.width, 0), bounds.width - size.width), y: y, width: size.width, height: size.height)
        // Only touch the toolbar when it really moves: a layout pass makes AppKit reset the pointer to an arrow.
        if toolbar.frame != frame { toolbar.frame = frame }
        if toolbar.isHidden { toolbar.isHidden = false }
    }

    // MARK: Cursor

    /// Which edges (minX, minY, maxX, maxY) of the selection the point is close enough to drag.
    private func edges(of s: CGRect, at p: CGPoint) -> (Bool, Bool, Bool, Bool) {
        let near: CGFloat = 6
        let inX = p.x > s.minX - near && p.x < s.maxX + near, inY = p.y > s.minY - near && p.y < s.maxY + near
        return (inY && abs(p.x - s.minX) < near, inX && abs(p.y - s.minY) < near,
                inY && abs(p.x - s.maxX) < near, inX && abs(p.y - s.maxY) < near)
    }

    /// The window's cursor rects are off (CaptureSession), so the pointer is set here from what is under it.
    private func updateCursor() {
        let p = mouse
        func pick() -> NSCursor {
            if !toolbar.isHidden, toolbar.frame.contains(p) { return .arrow }
            if textField?.frame.contains(p) == true { return .iBeam }
            guard let s = selection else { return .crosshair }
            if locked {
                guard s.contains(p), let tool else { return .arrow }
                return tool == .text ? .iBeam : .crosshair
            }
            let e = edges(of: s, at: p)
            switch (e.0 || e.2, e.1 || e.3) {
            case (true, true):
                // Corners: minX+minY and maxX+maxY lie on the same diagonal.
                if #available(macOS 15.0, *) {
                    return .frameResize(position: e.0 == e.1 ? .bottomLeft : .topLeft, directions: .all)
                }
                return .crosshair
            case (true, false): return .resizeLeftRight
            case (false, true): return .resizeUpDown
            case (false, false): return .crosshair
            }
        }
        pick().set()
    }

    // MARK: Mouse

    private func point(_ event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        return CGPoint(x: min(max(p.x, 0), bounds.maxX), y: min(max(p.y, 0), bounds.maxY))
    }

    override func mouseMoved(with event: NSEvent) {
        if window?.isKeyWindow == false { window?.makeKey() }
        mouse = point(event)
        // With a selection nothing on screen follows the mouse: only the pointer may change.
        guard selection == nil else { return updateCursor() }
        if !(wheelPicked && hover?.contains(mouse) == true) {
            hover = windowRects.first { $0.contains(mouse) }
            wheelPicked = false
        }
        refresh()
    }

    /// Before selecting, the wheel walks from the window under the mouse up to bigger ones and the whole screen, and back.
    override func scrollWheel(with event: NSEvent) {
        guard selection == nil else { return }
        let dy = event.scrollingDeltaY
        // A trackpad sends many small deltas: 30pt of travel is one step. A wheel notch is one step.
        wheelAccum += event.hasPreciseScrollingDeltas ? dy / 30 : (dy > 0 ? 1 : dy < 0 ? -1 : 0)
        let steps = Int(wheelAccum)
        guard steps != 0 else { return }
        wheelAccum -= CGFloat(steps)
        let candidates = (windowRects.filter { $0.contains(mouse) } + [bounds]).sorted { $0.width * $0.height < $1.width * $1.height }
        let now = hover.flatMap { candidates.firstIndex(of: $0) } ?? -1
        hover = candidates[min(max(now + steps, 0), candidates.count - 1)]
        wheelPicked = true
        refresh()
    }

    /// AppKit asks for the pointer here when the mouse crosses a tracking area; answer instead of letting it pick the arrow.
    override func cursorUpdate(with event: NSEvent) { updateCursor() }

    override func mouseDown(with event: NSEvent) {
        let p = point(event)
        mouse = p
        // Another screen may hold the selection: starting here drops it.
        commitText()
        if let other = session.active, other !== self { other.clearSelection() }
        if let s = selection, locked {
            guard let tool else {
                // No tool: take the topmost annotation under the mouse, ready to be dragged or deleted.
                picked = annotations.indices.reversed().first { annotations[$0].bounds.insetBy(dx: -4, dy: -4).contains(p) }
                shiftSaved = false
                if picked != nil { drag = .shift(p, annotations) }
                refresh()
                return
            }
            guard s.contains(p) else { return }
            switch tool {
            case .text:
                beginText(at: p, in: s)
            case .number:
                let n = annotations.filter { $0.kind == .number }.count + 1
                push(Annotation(kind: .number, points: [p], color: color, width: width, text: "\(n)"))
            default:
                current = Annotation(kind: tool, points: [p, p], color: color, width: width)
                drag = .draw
            }
            refresh()
            return
        }
        if let s = selection {
            let edges = edges(of: s, at: p)
            if edges.0 || edges.1 || edges.2 || edges.3 {
                drag = .resize(edges, s)
            } else if s.contains(p) {
                drag = .move(p, s)
            } else {
                selection = nil
                drag = .new(p)
            }
        } else {
            drag = .new(p)
        }
        refresh()
    }

    override func mouseDragged(with event: NSEvent) {
        let p = point(event)
        mouse = p
        switch drag {
        case .new(let start):
            if selection != nil || hypot(p.x - start.x, p.y - start.y) > 3 {
                selection = CGRect(x: min(start.x, p.x), y: min(start.y, p.y), width: abs(p.x - start.x), height: abs(p.y - start.y))
            }
        case .move(let start, let original):
            selection = clamped(original.offsetBy(dx: p.x - start.x, dy: p.y - start.y))
        case .resize(let edges, let original):
            selection = Geometry.resize(original, edges: edges, to: p)
        case .shift(let start, let original):
            guard let i = picked else { break }
            if !shiftSaved {
                saveForUndo()
                shiftSaved = true
            }
            annotations[i] = original[i].moved(dx: p.x - start.x, dy: p.y - start.y)
        case .draw:
            if current?.kind == .pen { current?.points.append(p) } else { current?.points[1] = p }
        case nil:
            break
        }
        refresh()
    }

    override func mouseUp(with event: NSEvent) {
        // A click without a drag takes the window under the mouse.
        if case .new = drag, selection == nil {
            // `hover` may be the wheel's choice; without a mouse move since the overlay appeared it is not set yet.
            selection = hover.flatMap { $0.contains(mouse) ? $0 : nil } ?? windowRects.first { $0.contains(mouse) }
        }
        if case .draw = drag, let c = current {
            // Drop accidental clicks: a shape needs some size, a pen stroke some movement.
            let a = c.points[0], b = c.points[c.points.count - 1]
            if c.kind == .pen ? c.points.count > 2 : hypot(b.x - a.x, b.y - a.y) > 3 { push(c) }
            current = nil
        }
        drag = nil
        if selection != nil { session.active = self }
        if selection != nil, let auto = session.auto { return session.finish(auto, from: self) }
        refresh()
    }

    override func rightMouseDown(with event: NSEvent) {
        if selection != nil { clearSelection() } else { session.cancel() }
    }

    override func otherMouseDown(with event: NSEvent) {
        if event.buttonNumber == 2 { session.finish(.pin, from: session.active ?? self) }
    }

    func clearSelection() {
        selection = nil
        drag = nil
        tool = nil
        annotations = []
        undoStack = []
        redoStack = []
        picked = nil
        hover = nil
        wheelPicked = false
        current = nil
        textField?.removeFromSuperview()
        textField = nil
        if session.active === self { session.active = nil }
        updateToolbar()
    }

    private func clamped(_ r: CGRect) -> CGRect {
        CGRect(x: min(max(r.minX, 0), bounds.width - r.width), y: min(max(r.minY, 0), bounds.height - r.height),
               width: r.width, height: r.height)
    }

    // MARK: Keys

    override func keyDown(with event: NSEvent) {
        let target = session.active ?? self
        let command = event.modifierFlags.contains(.command)
        let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
        switch Int(event.keyCode) {
        case kVK_Escape: session.cancel()
        case kVK_ANSI_Z where command: event.modifierFlags.contains(.shift) ? target.redo() : target.undo()
        case kVK_Delete, kVK_ForwardDelete: target.deletePicked()
        case kVK_Return, kVK_ANSI_KeypadEnter: session.finish(.copy, from: target)
        case kVK_ANSI_S where command: session.finish(.save, from: target)
        case kVK_ANSI_T where command: session.finish(.pin, from: target)
        case kVK_ANSI_L where command: session.finish(.long, from: target)
        case kVK_ANSI_O where command: session.finish(.ocr, from: target)
        case kVK_ANSI_C where command && event.modifierFlags.contains(.shift): session.finish(.ocrCopy, from: target)
        case kVK_ANSI_C where target.selection == nil: copyColor()
        case kVK_LeftArrow, kVK_ANSI_A: target.nudge(dx: -step, dy: 0)
        case kVK_RightArrow, kVK_ANSI_D: target.nudge(dx: step, dy: 0)
        case kVK_UpArrow, kVK_ANSI_W: target.nudge(dx: 0, dy: step)
        case kVK_DownArrow, kVK_ANSI_S: target.nudge(dx: 0, dy: -step)
        default: break
        }
    }

    /// Move the selection, or the mouse pointer when nothing is selected yet.
    private func nudge(dx: CGFloat, dy: CGFloat) {
        if let s = selection {
            guard !locked else { return }
            selection = clamped(s.offsetBy(dx: dx, dy: dy))
            refresh()
        } else if let primary = NSScreen.screens.first {
            let p = NSEvent.mouseLocation
            // CGWarp takes global top-left coordinates; the mouse-moved event it causes redraws.
            CGWarpMouseCursorPosition(CGPoint(x: p.x + dx, y: primary.frame.height - (p.y + dy)))
            CGAssociateMouseAndMouseCursorPosition(1)
        }
    }

    private func copyColor() {
        guard let hex = hexColor(at: mouse) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(hex, forType: .string)
        session.cancel()
        Toast.show(L("Color copied: \(hex)", "已复制颜色 \(hex)", "色をコピーしました：\(hex)"))
    }

    // MARK: Drawing

    private func pixel(at p: CGPoint) -> (x: Int, y: Int) {
        (min(Int(p.x * scale), image.width - 1), min(Int((bounds.height - p.y) * scale), image.height - 1))
    }

    private func hexColor(at p: CGPoint) -> String? {
        let px = pixel(at: p)
        var rgba = [UInt8](repeating: 0, count: 4)
        guard let one = image.cropping(to: CGRect(x: px.x, y: px.y, width: 1, height: 1)),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: &rgba, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(one, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return String(format: "#%02X%02X%02X", rgba[0], rgba[1], rgba[2])
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.4).cgColor)
        ctx.fill(bounds)

        if let r = selection ?? hover {
            ctx.clear(r)
            if selection != nil {
                ctx.saveGState()
                ctx.clip(to: r)
                for a in annotations + (current.map { [$0] } ?? []) {
                    a.draw(in: ctx, source: image, viewHeight: bounds.height, scale: scale)
                }
                if let i = picked, annotations.indices.contains(i) {
                    ctx.setStrokeColor(NSColor.systemBlue.cgColor)
                    ctx.setLineWidth(1)
                    ctx.setLineDash(phase: 0, lengths: [4, 3])
                    ctx.stroke(annotations[i].bounds.insetBy(dx: -4, dy: -4))
                }
                ctx.restoreGState()
            }
            ctx.setStrokeColor(NSColor.systemBlue.cgColor)
            ctx.setLineWidth(selection == nil ? 3 : 1.5)
            ctx.stroke(r)
            if selection != nil, !locked {
                ctx.setFillColor(NSColor.systemBlue.cgColor)
                for x in [r.minX, r.midX, r.maxX] {
                    for y in [r.minY, r.midY, r.maxY] where !(x == r.midX && y == r.midY) {
                        ctx.fillEllipse(in: CGRect(x: x - 3, y: y - 3, width: 6, height: 6))
                    }
                }
            }
            if selection != nil {
                // Above the selection, or inside its top edge when there is no room above.
                let y = r.maxY + 26 < bounds.maxY ? r.maxY + 6 : r.maxY - 24
                label("\(Int(r.width * scale)) × \(Int(r.height * scale))", at: CGPoint(x: r.minX, y: y))
            }
        }
        if selection == nil || selecting { drawMagnifier(ctx) }
    }

    @discardableResult
    private func label(_ text: String, at origin: CGPoint, draw: Bool = true) -> CGSize {
        let string = NSAttributedString(string: text, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular), .foregroundColor: NSColor.white])
        let size = CGSize(width: ceil(string.size().width) + 12, height: 20)
        guard draw else { return size }
        let box = CGRect(origin: CGPoint(x: min(max(origin.x, 0), bounds.width - size.width), y: origin.y), size: size)
        NSColor.black.withAlphaComponent(0.75).setFill()
        NSBezierPath(roundedRect: box, xRadius: 4, yRadius: 4).fill()
        string.draw(at: CGPoint(x: box.minX + 6, y: box.minY + 3))
        return size
    }

    private func drawMagnifier(_ ctx: CGContext) {
        let cells = 15, cell: CGFloat = 8, side = CGFloat(cells) * cell
        let px = pixel(at: mouse)
        // Keep the box on screen: flip to the other side of the pointer near the right and bottom edges.
        var box = CGRect(x: mouse.x + 18, y: mouse.y - 18 - side, width: side, height: side)
        if box.maxX > bounds.maxX { box.origin.x = mouse.x - 18 - side }
        if box.minY - 24 < 0 { box.origin.y = mouse.y + 18 + 24 }

        ctx.setFillColor(NSColor.black.cgColor)
        ctx.fill(box)
        // Pixels outside the image stay black: draw only the part of the patch that exists.
        let want = CGRect(x: px.x - cells / 2, y: px.y - cells / 2, width: cells, height: cells)
        let have = want.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        if let patch = image.cropping(to: have) {
            ctx.saveGState()
            ctx.interpolationQuality = .none
            ctx.draw(patch, in: CGRect(x: box.minX + (have.minX - want.minX) * cell, y: box.minY + (want.maxY - have.maxY) * cell,
                                       width: have.width * cell, height: have.height * cell))
            ctx.restoreGState()
        }
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setLineWidth(1)
        ctx.stroke(box)
        ctx.stroke(CGRect(x: box.midX - cell / 2, y: box.midY - cell / 2, width: cell, height: cell))
        label("(\(px.x), \(px.y))  \(hexColor(at: mouse) ?? "")  \(L("C copies the color", "C 复制颜色", "C で色をコピー"))", at: CGPoint(x: box.minX, y: box.minY - 24))
    }
}

/// A borderless toolbar button that lights up under the pointer and shows when it is the picked one.
final class HoverButton: NSButton {
    var tip = ""
    var onHover: ((HoverButton, Bool) -> Void)?
    var selected = false { didSet { paint() } }
    private var hovered = false { didSet { paint() } }

    override var intrinsicContentSize: NSSize {
        let size = super.intrinsicContentSize
        return NSSize(width: max(size.width + 10, 28), height: max(size.height + 8, 26))
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) {
        hovered = true
        onHover?(self, true)
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
        onHover?(self, false)
    }

    private func paint() {
        wantsLayer = true
        layer?.cornerRadius = 5
        layer?.backgroundColor = selected ? NSColor.controlAccentColor.withAlphaComponent(0.75).cgColor
            : hovered ? NSColor.white.withAlphaComponent(0.18).cgColor : nil
    }
}
