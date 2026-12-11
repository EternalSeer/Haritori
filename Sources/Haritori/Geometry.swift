import CoreGraphics

enum Geometry {
    /// A rect in a bottom-left-origin view (points) -> the same area in the top-left-origin image (pixels).
    static func pixelRect(_ r: CGRect, viewHeight: CGFloat, scale: CGFloat) -> CGRect {
        CGRect(x: r.minX * scale, y: (viewHeight - r.maxY) * scale, width: r.width * scale, height: r.height * scale).integral
    }

    /// A CGWindow bounds rect (global, top-left origin) -> Cocoa screen coordinates (bottom-left origin).
    static func cocoaRect(_ r: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
    }

    /// Move the edges named by `edges` (minX, minY, maxX, maxY) of `r` to `p`.
    static func resize(_ r: CGRect, edges: (Bool, Bool, Bool, Bool), to p: CGPoint) -> CGRect {
        let x0 = edges.0 ? p.x : r.minX, y0 = edges.1 ? p.y : r.minY
        let x1 = edges.2 ? p.x : r.maxX, y1 = edges.3 ? p.y : r.maxY
        return CGRect(x: min(x0, x1), y: min(y0, y1), width: abs(x1 - x0), height: abs(y1 - y0))
    }

    static func selfTest() {
        // 100pt-high view at 2x: the top 10pt strip is the first 20 pixel rows.
        assert(pixelRect(CGRect(x: 5, y: 90, width: 20, height: 10), viewHeight: 100, scale: 2)
            == CGRect(x: 10, y: 0, width: 40, height: 20))
        // A window at the top of a 900pt primary screen sits at the top in Cocoa coordinates too.
        assert(cocoaRect(CGRect(x: 0, y: 0, width: 100, height: 50), primaryHeight: 900)
            == CGRect(x: 0, y: 850, width: 100, height: 50))
        // Dragging the max corner past the min corner flips the rect instead of going negative.
        assert(resize(CGRect(x: 10, y: 10, width: 10, height: 10), edges: (false, false, true, true), to: CGPoint(x: 0, y: 0))
            == CGRect(x: 0, y: 0, width: 10, height: 10))
        print("selftest ok")
    }
}
