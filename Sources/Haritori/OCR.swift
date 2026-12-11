import AppKit
import Vision

/// Offline text recognition through the system's Vision framework.
enum OCR {
    /// The text in `image`, one recognized line per line, in Vision's reading order.
    static func recognize(_ image: CGImage) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        // Vision wants Chinese first when it is mixed with other languages.
        request.recognitionLanguages = ["zh-Hans", "zh-Hant", "ja-JP", "en-US"]
        request.usesLanguageCorrection = true
        try VNImageRequestHandler(cgImage: image).perform([request])
        // shortcut: cells of one table row come out as separate lines; group by row when tables matter.
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    /// Recognize off the main thread, then copy the text or show it in the result panel beside `rect` (screen coordinates).
    static func run(_ image: CGImage, copyOnly: Bool, near rect: CGRect) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try recognize(image) }
            DispatchQueue.main.async {
                switch result {
                case .failure(let error):
                    NSApp.activate(ignoringOtherApps: true)
                    NSAlert(error: error).runModal()
                case .success(let text) where copyOnly:
                    guard !text.isEmpty else {
                        NSSound.beep()
                        Toast.show(L("No text found", "未识别到文字", "文字が見つかりません"))
                        return
                    }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    Toast.show(L("Copied \(text.count) characters", "已复制 \(text.count) 个字", "\(text.count) 文字をコピーしました"))
                case .success(let text):
                    ResultPanel.show(text, near: rect)
                }
            }
        }
    }

    static func selfTest() {
        let image = NSImage(size: CGSize(width: 400, height: 80), flipped: false) { rect in
            NSColor.white.setFill()
            rect.fill()
            NSAttributedString(string: "Hello 12345", attributes: [.font: NSFont.systemFont(ofSize: 40), .foregroundColor: NSColor.black])
                .draw(at: CGPoint(x: 20, y: 15))
            return true
        }
        let text = try! recognize(image.cgImage(forProposedRect: nil, context: nil, hints: nil)!)
        assert(text.contains("Hello") && text.contains("12345"), "OCR read: \(text)")
    }
}

/// One reusable window showing the recognized text, editable and copyable.
enum ResultPanel {
    private static var panel: NSPanel?
    private static var textView: NSTextView?

    static func show(_ text: String, near rect: CGRect) {
        if panel == nil {
            let size = CGSize(width: 380, height: 260)
            let p = NSPanel(contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled, .closable, .resizable, .utilityWindow],
                            backing: .buffered, defer: false)
            p.title = L("Recognized Text", "文字识别", "文字認識")
            p.level = .floating
            p.isReleasedWhenClosed = false
            p.hidesOnDeactivate = false
            let scroll = NSTextView.scrollableTextView()
            scroll.frame = CGRect(x: 0, y: 40, width: size.width, height: size.height - 40)
            scroll.autoresizingMask = [.width, .height]
            let view = scroll.documentView as! NSTextView
            view.font = .systemFont(ofSize: 14)
            view.isRichText = false
            view.textContainerInset = CGSize(width: 6, height: 6)
            let copy = NSButton(title: L("Copy All", "复制全部", "すべてコピー"), target: self, action: #selector(Actions.copyAll))
            copy.target = Actions.shared
            copy.keyEquivalent = "\r"
            copy.sizeToFit()
            copy.frame.origin = CGPoint(x: size.width - copy.frame.width - 10, y: 6)
            copy.autoresizingMask = [.minXMargin, .maxYMargin]
            p.contentView?.addSubview(scroll)
            p.contentView?.addSubview(copy)
            panel = p
            textView = view
        }
        guard let panel, let textView else { return }
        textView.string = text.isEmpty ? L("(No text found)", "（未识别到文字）", "（文字が見つかりません）") : text
        // Beside the selection: to its right, else to its left, always on its screen.
        let screen = (NSScreen.screens.first { $0.frame.intersects(rect) } ?? NSScreen.screens[0]).visibleFrame
        var origin = CGPoint(x: rect.maxX + 12, y: rect.maxY - panel.frame.height)
        if origin.x + panel.frame.width > screen.maxX { origin.x = rect.minX - panel.frame.width - 12 }
        origin.x = min(max(origin.x, screen.minX), screen.maxX - panel.frame.width)
        origin.y = min(max(origin.y, screen.minY), screen.maxY - panel.frame.height)
        panel.setFrameOrigin(origin)
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(textView)
    }

    private final class Actions: NSObject {
        static let shared = Actions()
        @objc func copyAll() {
            guard let text = ResultPanel.textView?.string else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            ResultPanel.panel?.close()
        }
    }
}
