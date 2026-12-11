import AppKit

/// One thing drawn on a capture. Points are in the overlay view's coordinates (points, origin bottom-left).
struct Annotation {
    enum Kind: Int { case rect, ellipse, arrow, pen, text, number, mosaic }

    var kind: Kind
    var points: [CGPoint]
    var color: NSColor
    /// Line width; for `.text` the font size.
    var width: CGFloat
    /// For `.text`: points[0] is the top-left corner and points[1].x the width lines wrap at.
    var text = ""

    static func fontSize(forWidth width: CGFloat) -> CGFloat { 10 + width * 3 }

    private var box: CGRect {
        let a = points[0], b = points[points.count - 1]
        return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
    }

    private var attributedText: NSAttributedString {
        NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: width), .foregroundColor: color])
    }

    /// The area the annotation covers, for picking it with the mouse.
    var bounds: CGRect {
        switch kind {
        case .text:
            let size = attributedText.boundingRect(with: CGSize(width: points[1].x, height: .greatestFiniteMagnitude),
                                                   options: [.usesLineFragmentOrigin]).size
            return CGRect(x: points[0].x, y: points[0].y - ceil(size.height), width: ceil(size.width), height: ceil(size.height))
        case .number:
            let r = 8 + width * 2
            return CGRect(x: points[0].x - r, y: points[0].y - r, width: r * 2, height: r * 2)
        case .pen:
            let xs = points.map(\.x), ys = points.map(\.y)
            return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
                .insetBy(dx: -width / 2, dy: -width / 2)
        case .rect, .ellipse, .arrow, .mosaic:
            return box.insetBy(dx: -width / 2, dy: -width / 2)
        }
    }

    func moved(dx: CGFloat, dy: CGFloat) -> Annotation {
        var copy = self
        // A text's second point is its wrap width, not a place.
        for i in points.indices where !(kind == .text && i == 1) {
            copy.points[i] = CGPoint(x: points[i].x + dx, y: points[i].y + dy)
        }
        return copy
    }

    /// `ctx` must be the current NSGraphicsContext (text is drawn through AppKit).
    /// `source` is the whole screenshot the mosaic reads from; `viewHeight` and `scale` map view points to its pixels.
    func draw(in ctx: CGContext, source: CGImage, viewHeight: CGFloat, scale: CGFloat) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setStrokeColor(color.cgColor)
        ctx.setFillColor(color.cgColor)
        ctx.setLineWidth(width)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        switch kind {
        case .rect:
            ctx.stroke(box)
        case .ellipse:
            ctx.strokeEllipse(in: box)
        case .pen:
            ctx.addLines(between: points)
            ctx.strokePath()
        case .arrow:
            let a = points[0], b = points[1]
            let length = hypot(b.x - a.x, b.y - a.y)
            guard length > 0 else { return }
            let dx = (b.x - a.x) / length, dy = (b.y - a.y) / length
            let head = min(max(12, width * 4), length)
            ctx.move(to: a)
            ctx.addLine(to: CGPoint(x: b.x - dx * head * 0.8, y: b.y - dy * head * 0.8))
            ctx.strokePath()
            ctx.move(to: b)
            ctx.addLine(to: CGPoint(x: b.x - dx * head - dy * head * 0.45, y: b.y - dy * head + dx * head * 0.45))
            ctx.addLine(to: CGPoint(x: b.x - dx * head + dy * head * 0.45, y: b.y - dy * head - dx * head * 0.45))
            ctx.fillPath()
        case .text:
            let b = bounds
            attributedText.draw(with: CGRect(x: b.minX, y: b.minY, width: points[1].x, height: b.height), options: [.usesLineFragmentOrigin])
        case .number:
            let r = 8 + width * 2, c = points[0]
            ctx.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
            // Dark digits on light colors (white, yellow), white on the rest.
            let rgb = color.usingColorSpace(.sRGB)
            let light = rgb.map { 0.299 * $0.redComponent + 0.587 * $0.greenComponent + 0.114 * $0.blueComponent > 0.7 } ?? false
            let label = NSAttributedString(string: text, attributes: [
                .font: NSFont.boldSystemFont(ofSize: r * 1.1), .foregroundColor: light ? NSColor.black : NSColor.white])
            let size = label.size()
            label.draw(at: CGPoint(x: c.x - size.width / 2, y: c.y - size.height / 2))
        case .mosaic:
            // Shrink the area to one pixel per 10pt block, then blow it back up without smoothing.
            let block: CGFloat = 10
            let w = max(1, Int(box.width / block)), h = max(1, Int(box.height / block))
            guard box.width >= 1, box.height >= 1,
                  let crop = source.cropping(to: Geometry.pixelRect(box, viewHeight: viewHeight, scale: scale)),
                  let small = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            small.interpolationQuality = .medium
            small.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))
            guard let blocks = small.makeImage() else { return }
            ctx.interpolationQuality = .none
            ctx.draw(blocks, in: box)
        }
    }
}
