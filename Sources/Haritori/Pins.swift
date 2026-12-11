import AppKit

/// Images pinned on top of every other window.
enum Pins {
    private static var panels: [PinPanel] = []
    private static var hidden = false

    static func add(_ image: NSImage, at origin: CGPoint) {
        let panel = PinPanel(image: image, origin: origin)
        panels.append(panel)
        hidden = false
        panels.forEach { $0.orderFrontRegardless() }
    }

    /// Pin the image on the clipboard, or its text drawn as an image, at the mouse.
    static func addFromClipboard() {
        let pb = NSPasteboard.general
        guard let image = NSImage(pasteboard: pb) ?? pb.string(forType: .string).flatMap(render) else { return NSSound.beep() }
        let mouse = NSEvent.mouseLocation
        add(image, at: CGPoint(x: mouse.x, y: mouse.y - image.size.height))
    }

    static func toggleAll() {
        hidden.toggle()
        panels.forEach { hidden ? $0.orderOut(nil) : $0.orderFrontRegardless() }
    }

    fileprivate static func remove(_ panel: PinPanel) { panels.removeAll { $0 === panel } }

    private static func render(_ text: String) -> NSImage? {
        guard !text.isEmpty else { return nil }
        let string = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.black])
        let pad: CGFloat = 10
        let box = string.boundingRect(with: CGSize(width: 600, height: 4000), options: [.usesLineFragmentOrigin])
        let size = CGSize(width: ceil(box.width) + pad * 2, height: ceil(box.height) + pad * 2)
        return NSImage(size: size, flipped: false) { rect in
            NSColor(red: 1, green: 0.98, blue: 0.86, alpha: 1).setFill()
            rect.fill()
            string.draw(with: rect.insetBy(dx: pad, dy: pad), options: [.usesLineFragmentOrigin])
            return true
        }
    }
}

final class PinPanel: NSPanel {
    private let image: NSImage
    private let baseSize: CGSize
    private var zoom: CGFloat = 1

    init(image: NSImage, origin: CGPoint) {
        self.image = image
        baseSize = image.size
        super.init(contentRect: CGRect(origin: origin, size: image.size), styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        level = .floating
        hasShadow = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let view = PinView(frame: CGRect(origin: .zero, size: image.size))
        view.wantsLayer = true
        view.layer?.contents = image
        view.layer?.borderWidth = 1
        view.layer?.borderColor = NSColor.systemBlue.withAlphaComponent(0.6).cgColor
        contentView = view
    }

    override func close() {
        super.close()
        Pins.remove(self)
    }

    /// `fraction` 0.1 makes the pin 10% bigger, -0.1 smaller.
    fileprivate func zoom(by fraction: CGFloat) {
        zoom = min(max(zoom * (1 + fraction), 0.1), 8)
        let size = CGSize(width: baseSize.width * zoom, height: baseSize.height * zoom)
        setFrame(CGRect(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2, width: size.width, height: size.height), display: true)
    }

    @objc fileprivate func copyImage() { Output.copy(image) }
}

private final class PinView: NSView {
    private var panel: PinPanel? { window as? PinPanel }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { panel?.close() } else { window?.performDrag(with: event) }
    }

    override func scrollWheel(with event: NSEvent) {
        // A trackpad reports points of travel, a wheel reports notches: 5% per notch, 0.4% per point.
        panel?.zoom(by: event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 0.004 : 0.05))
    }

    override func magnify(with event: NSEvent) { panel?.zoom(by: event.magnification) }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(withTitle: L("Copy", "复制", "コピー"), action: #selector(PinPanel.copyImage), keyEquivalent: "").target = panel
        menu.addItem(withTitle: L("Close", "关闭", "閉じる"), action: #selector(NSWindow.close), keyEquivalent: "").target = panel
        return menu
    }
}
