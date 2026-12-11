import AppKit
import ScreenCaptureKit
import UniformTypeIdentifiers

/// One capture: a frozen screenshot of every screen with a selection overlay on top.
final class CaptureSession {
    static var current: CaptureSession?

    private var windows: [NSWindow] = []
    weak var active: OverlayView?
    /// Set for F4-style captures: done as soon as a selection is made, with no toolbar.
    private(set) var auto: Action?

    static func start(auto: Action? = nil) {
        guard current == nil else { return }
        guard CGPreflightScreenCaptureAccess() else { return askForPermission() }
        let session = CaptureSession()
        session.auto = auto
        current = session
        Task { @MainActor in
            do { try await session.show() } catch {
                current = nil
                NSLog("Haritori: capture failed: \(error)")
                NSSound.beep()
            }
        }
    }

    private static func askForPermission() {
        CGRequestScreenCaptureAccess()
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L("Haritori needs the Screen Recording permission", "Haritori 需要“屏幕录制”权限", "Haritori には「画面収録」の許可が必要です")
        alert.informativeText = L("Turn Haritori on in System Settings → Privacy & Security → Screen Recording, then start Haritori again.", "请在 系统设置 → 隐私与安全性 → 屏幕录制 中打开 Haritori，然后重新启动 Haritori。", "システム設定 → プライバシーとセキュリティ → 画面収録 で Haritori をオンにして、Haritori を再起動してください。")
        alert.addButton(withTitle: L("Open System Settings", "打开系统设置", "システム設定を開く"))
        alert.addButton(withTitle: L("Cancel", "取消", "キャンセル"))
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    @MainActor
    private func show() async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let windowRects = Self.windowRects()
        var shots: [(NSScreen, CGImage)] = []
        for screen in NSScreen.screens {
            if let image = try await Self.grab(screen, content) { shots.append((screen, image)) }
        }
        guard !shots.isEmpty else { throw CocoaError(.featureUnsupported) }

        for (screen, image) in shots {
            let window = OverlayWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            // Above the menu bar and Dock, but below the input method's candidate window (text tool).
            window.level = .popUpMenu
            window.isReleasedWhenClosed = false
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            let frame = CGRect(origin: .zero, size: screen.frame.size)
            let back = NSView(frame: frame)
            back.wantsLayer = true
            back.layer?.contents = image
            let rects = windowRects.map { $0.intersection(screen.frame).offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY) }
                .filter { !$0.isEmpty }
            let overlay = OverlayView(frame: frame, image: image, windowRects: rects, session: self)
            back.addSubview(overlay)
            window.contentView = back
            window.disableCursorRects()  // OverlayView sets the pointer itself
            window.makeFirstResponder(overlay)
            window.setFrame(screen.frame, display: true)
            window.orderFrontRegardless()
            windows.append(window)
        }
        NSApp.activate(ignoringOtherApps: true)
        let mouse = NSEvent.mouseLocation
        (windows.first { $0.frame.contains(mouse) } ?? windows[0]).makeKey()
        NSCursor.crosshair.set()
    }

    /// A screenshot of one whole screen at full pixel size; nil when ScreenCaptureKit does not list that screen.
    private static func grab(_ screen: NSScreen, _ content: SCShareableContent) async throws -> CGImage? {
        guard let display = content.display(of: screen) else { return nil }
        let config = SCStreamConfiguration()
        config.width = Int(screen.frame.width * screen.backingScaleFactor)
        config.height = Int(screen.frame.height * screen.backingScaleFactor)
        config.showsCursor = false
        return try await SCScreenshotManager.captureImage(
            contentFilter: SCContentFilter(display: display, excludingWindows: []), configuration: config)
    }

    /// The screen under the mouse straight into a PNG in the save folder.
    static func quick() {
        guard current == nil else { return }
        guard CGPreflightScreenCaptureAccess() else { return askForPermission() }
        Task { @MainActor in
            do {
                let mouse = NSEvent.mouseLocation
                let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.screens[0]
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                guard let image = try await grab(screen, content) else { throw CocoaError(.featureUnsupported) }
                let file = Output.newFile("png")
                try Output.writePNG(image, to: file)
                Toast.show(L("Saved \(file.lastPathComponent)", "已保存 \(file.lastPathComponent)", "\(file.lastPathComponent) を保存しました"))
            } catch {
                NSApp.activate(ignoringOtherApps: true)
                NSAlert(error: error).runModal()
            }
        }
    }

    /// On-screen application windows, front to back, in Cocoa screen coordinates.
    private static func windowRects() -> [CGRect] {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let pid = ProcessInfo.processInfo.processIdentifier
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        return list.compactMap { info in
            guard info[kCGWindowLayer] as? Int == 0, info[kCGWindowOwnerPID] as? Int32 != pid,
                  let dict = info[kCGWindowBounds] as? NSDictionary, let r = CGRect(dictionaryRepresentation: dict),
                  r.width > 1, r.height > 1 else { return nil }
            return Geometry.cocoaRect(r, primaryHeight: primaryHeight)
        }
    }

    func cancel() {
        windows.forEach { $0.close() }
        windows = []
        CaptureSession.current = nil
        NSCursor.arrow.set()
    }

    enum Action { case copy, save, pin, ocr, ocrCopy, long }

    func finish(_ action: Action, from view: OverlayView) {
        guard let selection = view.selection, let cropped = view.renderedSelection(),
              let screenRect = view.window?.convertToScreen(selection) else { return }
        let image = NSImage(cgImage: cropped, size: selection.size)
        cancel()
        switch action {
        case .copy: Output.copy(image)
        case .pin: Pins.add(image, at: screenRect.origin)
        case .ocr, .ocrCopy:
            // Arrows and numbers drawn over the text would only confuse the recognizer.
            OCR.run(view.renderedSelection(annotated: false) ?? cropped, copyOnly: action == .ocrCopy, near: screenRect)
        case .save: Output.save(cropped)
        case .long: LongCapture.start(rect: screenRect)
        }
    }
}

extension SCShareableContent {
    func display(of screen: NSScreen) -> SCDisplay? {
        let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        return displays.first { $0.displayID == id }
    }
}

/// Where finished images go.
enum Output {
    static func copy(_ image: NSImage) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([image])
        Toast.show(L("Image copied", "已复制图片", "画像をコピーしました"))
    }

    private static func fileName(_ ext: String) -> String {
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyyMMdd_HHmmss"
        return "haritori_\(stamp.string(from: Date())).\(ext)"
    }

    /// A new timestamped file in the save folder.
    static func newFile(_ ext: String) -> URL { Settings.saveDirectory.appendingPathComponent(fileName(ext)) }

    static func writePNG(_ image: CGImage, to url: URL) throws {
        guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try png.write(to: url)
    }

    /// Ask where to save, then write a PNG.
    static func save(_ image: CGImage) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = fileName("png")
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try writePNG(image, to: url) } catch { NSAlert(error: error).runModal() }
    }
}

/// A short message near the bottom of the screen the mouse is on, gone after a moment.
enum Toast {
    private static var panel: NSPanel?

    @discardableResult
    static func show(_ text: String) -> NSPanel {
        panel?.close()
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 14, weight: .medium)
        label.textColor = .white
        label.sizeToFit()
        let size = CGSize(width: label.frame.width + 36, height: label.frame.height + 20)
        let p = NSPanel(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.level = .statusBar
        p.ignoresMouseEvents = true
        p.isReleasedWhenClosed = false
        p.hidesOnDeactivate = false
        p.contentView?.wantsLayer = true
        p.contentView?.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.8).cgColor
        p.contentView?.layer?.cornerRadius = 10
        label.setFrameOrigin(CGPoint(x: 18, y: 10))
        p.contentView?.addSubview(label)
        let mouse = NSEvent.mouseLocation
        let screen = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.screens[0]).visibleFrame
        p.setFrameOrigin(CGPoint(x: screen.midX - size.width / 2, y: screen.minY + 120))
        p.orderFrontRegardless()
        panel = p
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
            guard panel === p else { return }  // a newer toast replaced this one
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.3; p.animator().alphaValue = 0 }, completionHandler: { p.close() })
        }
        return p
    }
}

final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}
