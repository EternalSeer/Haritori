import AppKit
import Carbon.HIToolbox

/// `--uitest <dir>`: drives the real views with synthetic mouse and key events and writes what they draw
/// as PNGs into <dir>, with a report.txt of the checks. Nothing here runs in normal use.
enum UITest {
    private static var dir = URL(fileURLWithPath: NSTemporaryDirectory())
    private static var report = ""
    private static var window: NSWindow!
    private static var view: OverlayView!

    private static func log(_ line: String) { report += line + "\n" }

    private static func check(_ ok: Bool, _ what: String) { log((ok ? "ok    " : "FAIL  ") + what) }

    private static func snapshot(_ target: NSView, _ name: String) {
        target.wantsLayer = true
        target.window?.displayIfNeeded()
        CATransaction.flush()
        let scale: CGFloat = 2
        guard let layer = target.layer,
              let ctx = CGContext(data: nil, width: Int(target.bounds.width * scale), height: Int(target.bounds.height * scale),
                                  bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return log("FAIL  snapshot \(name)") }
        ctx.scaleBy(x: scale, y: scale)
        if let background = target.window?.backgroundColor.usingColorSpace(.sRGB), target === target.window?.contentView {
            ctx.setFillColor(background.cgColor)
            ctx.fill(target.bounds)
        }
        layer.render(in: ctx)
        // Rendering this way, the area the overlay clears (the selection) wipes the screenshot under it: put it back.
        if let under = layer.contents, CFGetTypeID(under as CFTypeRef) == CGImage.typeID {
            ctx.setBlendMode(.destinationOver)
            ctx.draw(under as! CGImage, in: target.bounds)
        }
        if let image = ctx.makeImage() { try? Output.writePNG(image, to: dir.appendingPathComponent(name + ".png")) }
    }

    /// A fake 800x500pt desktop at 2x: colored blocks, a "window", and text in three languages.
    private static func desktop() -> CGImage {
        let ctx = CGContext(data: nil, width: 1600, height: 1000, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.scaleBy(x: 2, y: 2)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSColor(red: 0.2, green: 0.35, blue: 0.55, alpha: 1).setFill()
        CGRect(x: 0, y: 0, width: 800, height: 500).fill()
        NSColor.white.setFill()
        CGRect(x: 100, y: 100, width: 400, height: 300).fill()
        NSColor.systemOrange.setFill()
        CGRect(x: 540, y: 300, width: 200, height: 120).fill()
        for (i, line) in ["Haritori test 12345", "截图工具的中文测试", "日本語のテストです"].enumerated() {
            NSAttributedString(string: line, attributes: [.font: NSFont.systemFont(ofSize: 22), .foregroundColor: NSColor.black])
                .draw(at: CGPoint(x: 120, y: 340 - CGFloat(i) * 40))
        }
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()!
    }

    private static func event(_ type: NSEvent.EventType, _ p: CGPoint, clicks: Int = 1) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                           windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
    }

    private static func move(_ p: CGPoint) { view.mouseMoved(with: event(.mouseMoved, p)) }

    private static func drag(_ a: CGPoint, _ b: CGPoint, steps: Int = 6) {
        view.mouseDown(with: event(.leftMouseDown, a))
        for i in 1...steps {
            let t = CGFloat(i) / CGFloat(steps)
            // A slight curve, so pen strokes are not straight lines.
            let p = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t + sin(t * .pi) * 6)
            view.mouseDragged(with: event(.leftMouseDragged, i == steps ? b : p))
        }
        view.mouseUp(with: event(.leftMouseUp, b))
    }

    private static func click(_ p: CGPoint) {
        view.mouseDown(with: event(.leftMouseDown, p))
        view.mouseUp(with: event(.leftMouseUp, p))
    }

    private static func key(_ code: Int, _ flags: NSEvent.ModifierFlags = []) {
        view.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                                            windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "",
                                            isARepeat: false, keyCode: UInt16(code))!)
    }

    private static func all<T: NSView>(_ type: T.Type, in root: NSView) -> [T] {
        root.subviews.flatMap { ($0 as? T).map { [$0] } ?? [] + all(type, in: $0) }
    }

    private static func button(_ tip: String) -> HoverButton? { all(HoverButton.self, in: view).first { $0.tip.hasPrefix(tip) } }

    private static func press(_ tip: String) {
        guard let b = button(tip) else { return log("FAIL  no button \(tip)") }
        b.performClick(nil)
    }

    private static func cursorName() -> String {
        let c = NSCursor.current
        let known: [(NSCursor, String)] = [(.arrow, "arrow"), (.crosshair, "crosshair"), (.iBeam, "iBeam"), (.openHand, "openHand"),
                                           (.resizeLeftRight, "leftRight"), (.resizeUpDown, "upDown")]
        return known.first { $0.0 == c }?.1 ?? "other(\(c.image.size.width)x\(c.image.size.height))"
    }

    static func run(into path: String) {
        dir = URL(fileURLWithPath: path)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSApp.activate(ignoringOtherApps: true)

        // ---- Overlay: selection, toolbar, cursors
        let session = CaptureSession()
        let frame = CGRect(x: 0, y: 0, width: 800, height: 500)
        let origin = NSScreen.screens[0].visibleFrame.origin
        window = OverlayWindow(contentRect: frame.offsetBy(dx: origin.x + 40, dy: origin.y + 40), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let image = desktop()
        let back = NSView(frame: frame)
        back.wantsLayer = true
        back.layer?.contents = image
        view = OverlayView(frame: frame, image: image, windowRects: [CGRect(x: 150, y: 150, width: 200, height: 90), CGRect(x: 100, y: 100, width: 400, height: 300)],
                           session: session)
        back.addSubview(view)
        window.contentView = back
        window.disableCursorRects()
        window.makeFirstResponder(view)
        window.makeKeyAndOrderFront(nil)

        move(CGPoint(x: 300, y: 250))
        snapshot(back, "01-hover-window")
        move(CGPoint(x: 790, y: 12))
        snapshot(back, "02-magnifier-corner")

        // No mouse move first: pressing F1 and clicking right away must still pick the window.
        click(CGPoint(x: 300, y: 250))
        check(view.selection == CGRect(x: 100, y: 100, width: 400, height: 300), "click selects the window under the mouse: \(String(describing: view.selection))")
        view.rightMouseDown(with: event(.rightMouseDown, CGPoint(x: 300, y: 250)))
        check(view.selection == nil, "right click clears the selection")

        // Wheel: from the small window under the mouse to the one behind it, to the whole screen, and back.
        func wheel(_ lines: Int32) {
            if let cg = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: lines, wheel2: 0, wheel3: 0),
               let e = NSEvent(cgEvent: cg) { view.scrollWheel(with: e) }
        }
        move(CGPoint(x: 200, y: 200))
        click(CGPoint(x: 200, y: 200))
        check(view.selection == CGRect(x: 150, y: 150, width: 200, height: 90), "click takes the front window: \(String(describing: view.selection))")
        view.rightMouseDown(with: event(.rightMouseDown, CGPoint(x: 200, y: 200)))
        move(CGPoint(x: 200, y: 200))
        wheel(1)
        snapshot(back, "02b-wheel-bigger-window")
        click(CGPoint(x: 200, y: 200))
        check(view.selection == CGRect(x: 100, y: 100, width: 400, height: 300), "wheel up takes the window behind: \(String(describing: view.selection))")
        view.rightMouseDown(with: event(.rightMouseDown, CGPoint(x: 200, y: 200)))
        move(CGPoint(x: 200, y: 200))
        wheel(1); wheel(1); wheel(1)
        click(CGPoint(x: 200, y: 200))
        check(view.selection == frame, "wheel up again takes the whole screen: \(String(describing: view.selection))")
        view.rightMouseDown(with: event(.rightMouseDown, CGPoint(x: 200, y: 200)))
        move(CGPoint(x: 200, y: 200))
        wheel(1); wheel(-1)
        click(CGPoint(x: 200, y: 200))
        check(view.selection == CGRect(x: 150, y: 150, width: 200, height: 90), "wheel down comes back: \(String(describing: view.selection))")
        view.rightMouseDown(with: event(.rightMouseDown, CGPoint(x: 200, y: 200)))

        drag(CGPoint(x: 80, y: 90), CGPoint(x: 620, y: 420))
        check(view.selection == CGRect(x: 80, y: 90, width: 540, height: 330), "drag selects: \(String(describing: view.selection))")
        snapshot(back, "03-selection-toolbar")

        for (name, p) in [("inside", CGPoint(x: 300, y: 250)), ("outside", CGPoint(x: 700, y: 460)), ("left edge", CGPoint(x: 80, y: 250)),
                          ("top edge", CGPoint(x: 300, y: 420)), ("corner", CGPoint(x: 620, y: 420))] {
            move(p)
            log("      cursor \(name): \(cursorName())")
        }
        if let b = button(L("Copy", "复制", "コピー")) {
            let p = b.convert(CGPoint(x: b.bounds.midX, y: b.bounds.midY), to: view)
            move(p)
            log("      cursor on toolbar button: \(cursorName())")
            b.mouseEntered(with: event(.mouseMoved, p))
            snapshot(back, "04-button-hover-tip")
            b.mouseExited(with: event(.mouseMoved, p))
        }
        log("      toolbar buttons: \(all(HoverButton.self, in: view).map(\.tip))")

        key(kVK_RightArrow, .shift)
        check(view.selection?.minX == 90, "shift+arrow moves the selection 10pt: \(String(describing: view.selection?.minX))")
        drag(CGPoint(x: 630, y: 420), CGPoint(x: 700, y: 450))
        check(view.selection == CGRect(x: 90, y: 90, width: 610, height: 360), "corner drag resizes: \(String(describing: view.selection))")

        // ---- Annotations
        press(L("Rectangle", "矩形", "四角形"))
        drag(CGPoint(x: 110, y: 320), CGPoint(x: 360, y: 372))
        press(L("Ellipse", "椭圆", "楕円"))
        drag(CGPoint(x: 110, y: 270), CGPoint(x: 330, y: 318))
        press(L("Arrow", "箭头", "矢印"))
        drag(CGPoint(x: 600, y: 200), CGPoint(x: 420, y: 290))
        press(L("Pen", "画笔", "ペン"))
        drag(CGPoint(x: 120, y: 130), CGPoint(x: 400, y: 150), steps: 20)
        press(L("Number", "序号", "番号"))
        for x in [540, 580, 620] { click(CGPoint(x: x, y: 150)) }
        press(L("Mosaic", "马赛克", "モザイク"))
        drag(CGPoint(x: 110, y: 240), CGPoint(x: 340, y: 285))
        press(L("Text", "文字", "テキスト"))
        click(CGPoint(x: 420, y: 120))
        if let field = all(NSTextField.self, in: view).first(where: { $0.isEditable }) {
            field.currentEditor()?.insertText(L("Annotation text", "文字标注", "テキストの注釈"))  // as typing does
            (field.currentEditor() as? NSTextView)?.insertNewlineIgnoringFieldEditor(nil)  // what Shift+Return does
            field.currentEditor()?.insertText(L("Second line", "第二行", "2 行目"))
            move(CGPoint(x: 430, y: 120))
            log("      cursor on text field: \(cursorName())")
            snapshot(back, "05-annotating-text-open")
            click(CGPoint(x: 300, y: 200))  // commits; this click starts a second, empty text that the next press drops
        } else {
            log("FAIL  text tool opened no field")
        }
        press(L("Text", "文字", "テキスト"))
        move(CGPoint(x: 300, y: 250))
        log("      cursor inside, locked, no tool: \(cursorName())")
        move(CGPoint(x: 750, y: 480))
        log("      cursor outside, locked: \(cursorName())")
        snapshot(back, "06-annotated")

        // Pick the "2" marker, drag it up, then delete the arrow; undo brings both back.
        drag(CGPoint(x: 580, y: 150), CGPoint(x: 580, y: 230))
        snapshot(back, "06b-marker-moved")
        click(CGPoint(x: 510, y: 245))
        key(kVK_Delete)
        snapshot(back, "06c-arrow-deleted")
        key(kVK_ANSI_Z, .command)
        key(kVK_ANSI_Z, .command)
        snapshot(back, "06d-both-undone")
        key(kVK_ANSI_Z, .command)
        key(kVK_ANSI_Z, .command)
        snapshot(back, "07-undo-twice")
        key(kVK_ANSI_Z, [.command, .shift])
        key(kVK_ANSI_Z, [.command, .shift])

        let before = view.selection
        drag(CGPoint(x: 300, y: 250), CGPoint(x: 350, y: 300))
        check(view.selection == before, "selection is locked once annotated")

        if let out = view.renderedSelection() {
            check(out.width == 1220 && out.height == 720, "output is the selection at 2x: \(out.width)x\(out.height)")
            try? Output.writePNG(out, to: dir.appendingPathComponent("08-output.png"))
            // ---- OCR on the output (annotations cover part of the text)
            log("      OCR of annotated output: \((try? OCR.recognize(out))?.replacingOccurrences(of: "\n", with: " | ") ?? "error")")
        }
        if let clean = image.cropping(to: CGRect(x: 200, y: 200, width: 800, height: 600)) {
            let text = (try? OCR.recognize(clean)) ?? "error"
            log("      OCR of clean text: \(text.replacingOccurrences(of: "\n", with: " | "))")
            check(text.contains("12345") && text.contains("中文") && text.contains("日本語"), "OCR reads English, Chinese and Japanese")
            ResultPanel.show(text, near: window.frame)
            if let panel = NSApp.windows.first(where: { $0.title == L("Recognized Text", "文字识别", "文字認識") }), let content = panel.contentView {
                snapshot(content, "09-ocr-panel")
                panel.close()
            }
        }

        // ---- Pin
        session.finish(.pin, from: view)
        if let pin = NSApp.windows.compactMap({ $0 as? PinPanel }).first, let content = pin.contentView {
            check(pin.frame.size == CGSize(width: 610, height: 360), "pin has the selection's size: \(pin.frame.size)")
            check(pin.frame.origin == CGPoint(x: window.frame.minX + 90, y: window.frame.minY + 90), "pin sits where the selection was")
            snapshot(content, "10-pin")
            if let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 10, wheel2: 0, wheel3: 0),
               let scroll = NSEvent(cgEvent: cg) {
                content.scrollWheel(with: scroll)
                check(pin.frame.width != 610, "wheel zooms the pin: \(pin.frame.size) (delta \(scroll.scrollingDeltaY))")
            }
            content.mouseDown(with: NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                       windowNumber: pin.windowNumber, context: nil, eventNumber: 0, clickCount: 2, pressure: 1)!)
            check(!pin.isVisible, "double click closes the pin")
        } else {
            log("FAIL  no pin window")
        }
        window.close()

        // ---- Other windows
        let hud = RegionHUD(rect: CGRect(x: origin.x + 200, y: origin.y + 300, width: 400, height: 200),
                            buttons: [(L("Copy", "复制", "コピー"), {}), (L("Save", "保存", "保存"), {}), (L("Cancel", "取消", "キャンセル"), {})])
        hud.text = L("Stitched 1234 px · keep scrolling down slowly", "已拼接 1234 px · 请慢慢向下滚动", "1234 px をつなぎました · ゆっくり下へスクロールしてください")
        if let bar = NSApp.windows.first(where: { $0 is NSPanel && $0.contentView is NSStackView }), let content = bar.contentView {
            snapshot(content, "11-long-capture-bar")
        }
        hud.close()
        if let content = Toast.show(L("Copied 28 characters", "已复制 28 个字", "28 文字をコピーしました")).contentView { snapshot(content, "13-toast") }
        Preferences.shared.show()
        if let prefs = NSApp.windows.first(where: { $0.title.hasPrefix("Haritori") }), let content = prefs.contentView {
            snapshot(content, "12-preferences")
            prefs.close()
        }

        stitching()

        // ---- The real capture path, when this copy of the app has the permission
        guard CGPreflightScreenCaptureAccess() else {
            log("      real capture skipped: no Screen Recording permission")
            return finish()
        }
        CaptureSession.start()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            let overlays = NSApp.windows.filter { $0 is OverlayWindow && $0.isVisible }
            check(overlays.count == NSScreen.screens.count, "one overlay per screen: \(overlays.count) of \(NSScreen.screens.count)")
            for overlay in overlays {
                guard let screen = NSScreen.screens.first(where: { $0.frame == overlay.frame }) else {
                    log("FAIL  overlay \(overlay.frame) matches no screen")
                    continue
                }
                let contents = overlay.contentView?.layer?.contents
                guard let contents, CFGetTypeID(contents as CFTypeRef) == CGImage.typeID else { log("FAIL  overlay has no image"); continue }
                let shot = contents as! CGImage
                let want = CGSize(width: screen.frame.width * screen.backingScaleFactor, height: screen.frame.height * screen.backingScaleFactor)
                check(CGSize(width: shot.width, height: shot.height) == want,
                      "screenshot \(shot.width)x\(shot.height) matches screen \(Int(want.width))x\(Int(want.height)) at \(screen.backingScaleFactor)x")
                // Not all one color: a blank capture means the permission did not really apply.
                var px = [UInt8](repeating: 0, count: 16 * 16 * 4)
                let small = CGContext(data: &px, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 64,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                small.draw(shot, in: CGRect(x: 0, y: 0, width: 16, height: 16))
                check(Set(stride(from: 0, to: px.count, by: 4).map { [px[$0], px[$0 + 1], px[$0 + 2]] }).count > 1, "screenshot is not blank")
            }
            CaptureSession.current?.cancel()
            finish()
        }
    }

    /// Stitching on something like a web page: text lines, blank gaps, a long blank stretch, optionally a sticky header.
    private static func stitching() {
        let w = 300, h = 400, total = 3000
        var seed: UInt64 = 7
        func random() -> UInt8 {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return UInt8(truncatingIfNeeded: seed >> 33)
        }
        var page = [UInt8](repeating: 255, count: total * w * 4)
        var y = 20
        while y < total - 20 {
            if (1200..<1500).contains(y) { y += 1; continue }  // a blank stretch most of a frame tall
            for row in y..<min(y + 14, total) {
                for x in 20..<(w - 60) where random() < 90 {
                    for c in 0..<3 { page[(row * w + x) * 4 + c] = 30 }
                }
            }
            y += random() < 40 ? 120 : 24
        }
        for header in [false, true] {
            var stitcher = Stitcher(width: w, height: h)
            var offset = 0, i = 0
            let steps = [60, 120, 30, 200, 90, 150, 45, 230]
            while offset + h <= total {
                var frame = Array(page[(offset * w * 4)..<((offset + h) * w * 4)])
                if header { for k in 0..<(36 * w * 4) where k % 4 != 3 { frame[k] = 60 } }
                stitcher.add(frame)
                offset += steps[i % steps.count]
                i += 1
            }
            let seen = offset - steps[(i - 1) % steps.count] + h
            var same = stitcher.rows == seen
            if same {
                let from = header ? 36 : 0
                same = Array(stitcher.pixels[(from * w * 4)...]) == Array(page[(from * w * 4)..<(seen * w * 4)])
            }
            check(same, "stitching a page\(header ? " with a sticky header" : ""): \(stitcher.rows) rows, expected \(seen)")
        }
    }

    private static func finish() {
        try? report.write(to: dir.appendingPathComponent("report.txt"), atomically: true, encoding: .utf8)
        exit(0)
    }
}
