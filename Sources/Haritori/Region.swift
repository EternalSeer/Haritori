import AppKit
import ScreenCaptureKit

/// A live (not frozen) area of one screen, set up for ScreenCaptureKit without Haritori's own windows in it.
struct RegionTarget {
    let filter: SCContentFilter
    let config: SCStreamConfiguration
    let scale: CGFloat

    /// `rect` is in Cocoa screen coordinates; it is cut to the screen it is on.
    init(rect: CGRect) async throws {
        guard let screen = NSScreen.screens.first(where: { $0.frame.intersects(rect) }) else { throw CocoaError(.featureUnsupported) }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.display(of: screen) else { throw CocoaError(.featureUnsupported) }
        let own = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
        scale = screen.backingScaleFactor
        let r = rect.intersection(screen.frame)
        config = SCStreamConfiguration()
        // sourceRect is in the display's points, origin top-left.
        config.sourceRect = CGRect(x: r.minX - screen.frame.minX, y: screen.frame.maxY - r.maxY, width: r.width, height: r.height)
        config.width = Int(r.width * scale)
        config.height = Int(r.height * scale)
    }
}

/// A red frame around the area being stitched, and a small bar of buttons under it.
final class RegionHUD {
    private let border: NSWindow
    private let bar: NSPanel
    private let status = NSTextField(labelWithString: "")
    private var handlers: [() -> Void] = []

    var text: String {
        get { status.stringValue }
        set {
            status.stringValue = newValue
            bar.setContentSize(bar.contentView?.fittingSize ?? bar.frame.size)
        }
    }

    init(rect: CGRect, buttons: [(String, () -> Void)]) {
        border = NSWindow(contentRect: rect.insetBy(dx: -3, dy: -3), styleMask: .borderless, backing: .buffered, defer: false)
        border.isOpaque = false
        border.backgroundColor = .clear
        border.ignoresMouseEvents = true
        border.level = .floating
        border.isReleasedWhenClosed = false
        border.contentView?.wantsLayer = true
        border.contentView?.layer?.borderWidth = 2
        border.contentView?.layer?.borderColor = NSColor.systemRed.cgColor

        bar = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        bar.level = .floating
        bar.isReleasedWhenClosed = false
        bar.hidesOnDeactivate = false
        bar.isMovableByWindowBackground = true
        bar.backgroundColor = NSColor.black.withAlphaComponent(0.85)
        bar.appearance = NSAppearance(named: .darkAqua)
        handlers = buttons.map(\.1)
        let views: [NSView] = [status] + buttons.enumerated().map { index, item in
            let button = NSButton(title: item.0, target: self, action: #selector(pressed))
            button.tag = index
            return button
        }
        let stack = NSStackView(views: views)
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
        bar.contentView = stack
        text = ""
        // Under the area, or over its bottom edge when the screen ends there.
        let screen = (NSScreen.screens.first { $0.frame.intersects(rect) } ?? NSScreen.screens[0]).visibleFrame
        let y = rect.minY - bar.frame.height - 10 >= screen.minY ? rect.minY - bar.frame.height - 10 : rect.minY + 10
        bar.setFrameOrigin(CGPoint(x: min(max(rect.minX, screen.minX), screen.maxX - 420), y: y))
        border.orderFrontRegardless()
        bar.orderFrontRegardless()
    }

    @objc private func pressed(_ sender: NSButton) { handlers[sender.tag]() }

    func close() {
        handlers = []
        border.close()
        bar.close()
    }
}

/// Joins screenshots of a page being scrolled down into one tall image.
/// Frames are RGBA bytes, `width` x `height` pixels, rows top to bottom.
struct Stitcher {
    static let maxRows = 20000

    let width: Int
    let height: Int
    private(set) var pixels = Data()
    private var last: [Int] = []

    init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }

    var rows: Int { pixels.count / (width * 4) }

    /// One hash per row, over the middle 80% of its width: a scroll bar moving at the edge must not break the match.
    private func signatures(_ frame: [UInt8]) -> [Int] {
        let from = width / 10 * 4, to = (width - width / 10) * 4
        return frame.withUnsafeBytes { bytes in
            (0..<height).map { y in
                var hasher = Hasher()
                hasher.combine(bytes: UnsafeRawBufferPointer(rebasing: bytes[(y * width * 4 + from)..<(y * width * 4 + to)]))
                return hasher.finalize()
            }
        }
    }

    /// Add the next frame: finds how far the page moved up since the last one and appends the new rows.
    /// A frame that does not continue the last one (scrolled too far, or something else changed) is skipped.
    mutating func add(_ frame: [UInt8]) {
        precondition(frame.count == width * height * 4)
        let sig = signatures(frame)
        guard !last.isEmpty else {
            pixels.append(contentsOf: frame)
            last = sig
            return
        }
        let same = zip(last, sig).reduce(0) { $0 + ($1.0 == $1.1 ? 1 : 0) }
        guard same * 50 < height * 49 else { return }  // nothing moved

        // Only rows that differ from the row above count as evidence: blank space and other runs of
        // identical rows match at any offset. `margin` rows at the top and bottom are left out.
        func score(_ d: Int, _ margin: Int) -> (ratio: Double, evidence: Int) {
            let lo = max(margin, 1), hi = height - margin - d
            guard hi > lo else { return (0, 0) }
            var evidence = 0, hits = 0
            for i in lo..<hi {
                let a = last[d + i], b = sig[i]
                guard a != last[d + i - 1] || b != sig[i - 1] else { continue }
                evidence += 1
                if a == b { hits += 1 }
            }
            return (evidence == 0 ? 0 : Double(hits) / Double(evidence), evidence)
        }
        // First away from the top and bottom tenth, where sticky headers and footers sit; then the whole frame.
        // shortcut: when everything the two frames share is blank, the offset cannot be told and the frame is
        // skipped; reading the scroll distance from the system would need the Accessibility permission.
        var best = (d: 0, ratio: 0.9)
        for margin in [height / 10, 0] where best.d == 0 {
            for d in 1..<height {
                let s = score(d, margin)
                if s.evidence >= 8, s.ratio > best.ratio { best = (d, s.ratio) }
            }
        }
        guard best.d > 0, rows + best.d <= Self.maxRows else { return }
        pixels.append(contentsOf: frame[((height - best.d) * width * 4)...])
        last = sig
    }

    func image() -> CGImage? {
        guard rows > 0, let provider = CGDataProvider(data: pixels as CFData) else { return nil }
        return CGImage(width: width, height: rows, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    static func selfTest() {
        // A 300-row page of distinct rows, seen through a 100-row window scrolled to 0, 37, 90, 90 and 150.
        let w = 40, h = 100
        var seed: UInt64 = 42
        let page = (0..<(300 * w * 4)).map { _ -> UInt8 in
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return UInt8(truncatingIfNeeded: seed >> 33)
        }
        var stitcher = Stitcher(width: w, height: h)
        for offset in [0, 37, 90, 90, 150] {
            stitcher.add(Array(page[(offset * w * 4)..<((offset + h) * w * 4)]))
        }
        assert(stitcher.rows == 250, "stitched \(stitcher.rows) rows")
        assert(Array(stitcher.pixels) == Array(page[..<(250 * w * 4)]), "stitched rows differ from the page")
    }
}

/// Long screenshot: the user scrolls the page, Haritori keeps capturing the area and stitches as it goes.
enum LongCapture {
    private static var hud: RegionHUD?
    private static var task: Task<Void, Never>?
    private static var stitcher: Stitcher?
    private static var scale: CGFloat = 2

    static var active: Bool { hud != nil }

    static func start(rect: CGRect) {
        guard !active else { return NSSound.beep() }
        hud = RegionHUD(rect: rect, buttons: [(L("Copy", "复制", "コピー"), { finish { Output.copy($0) } }),
                                             (L("Save", "保存", "保存"), { finish { $0.cgImage(forProposedRect: nil, context: nil, hints: nil).map(Output.save) } }),
                                             (L("Cancel", "取消", "キャンセル"), { finish { _ in } })])
        hud?.text = L("Scroll the page down", "请向下滚动页面", "ページを下へスクロールしてください")
        task = Task { @MainActor in
            do {
                let target = try await RegionTarget(rect: rect)
                target.config.showsCursor = false
                let w = target.config.width, h = target.config.height
                scale = target.scale
                stitcher = Stitcher(width: w, height: h)
                guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw CocoaError(.featureUnsupported) }
                while !Task.isCancelled {
                    let frame = try await SCScreenshotManager.captureImage(contentFilter: target.filter, configuration: target.config)
                    guard !Task.isCancelled, let data = ctx.data else { break }
                    ctx.draw(frame, in: CGRect(x: 0, y: 0, width: w, height: h))
                    stitcher?.add(Array(UnsafeRawBufferPointer(start: data, count: w * h * 4)))
                    let rows = stitcher?.rows ?? 0
                    hud?.text = rows >= Stitcher.maxRows - h ? L("Length limit reached: \(rows) px", "已到长度上限 \(rows) px", "長さの上限に達しました：\(rows) px") : L("Stitched \(rows) px · keep scrolling down slowly", "已拼接 \(rows) px · 请慢慢向下滚动", "\(rows) px をつなぎました · ゆっくり下へスクロールしてください")
                    try? await Task.sleep(nanoseconds: 100_000_000)
                }
            } catch {
                finish { _ in }
                NSApp.activate(ignoringOtherApps: true)
                NSAlert(error: error).runModal()
            }
        }
    }

    private static func finish(_ use: (NSImage) -> Void) {
        task?.cancel()
        task = nil
        hud?.close()
        hud = nil
        defer { stitcher = nil }
        guard let image = stitcher?.image() else { return }
        use(NSImage(cgImage: image, size: CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)))
    }
}
