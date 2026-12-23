import CoreGraphics

public enum MarkdownChromeHit {
    public static func keeps(hitIsHost: Bool, point: CGPoint, controls: CGRect) -> Bool {
        !hitIsHost || controls.contains(point)
    }

    public static func trailingControls(row: CGSize, controls: CGSize, inset: CGSize) -> CGRect {
        guard row != .zero, controls != .zero else { return .null }
        return CGRect(
            origin: CGPoint(
                x: inset.width + row.width - controls.width,
                y: inset.height + (row.height - controls.height) / 2
            ),
            size: controls
        )
    }

    public static func visibleText(frame: CGRect, scrollBounds: CGRect?) -> CGRect {
        let whole = CGRect(origin: .zero, size: frame.size)
        let visible = scrollBounds.map(whole.intersection) ?? whole
        return visible.offsetBy(dx: frame.minX, dy: frame.minY)
    }
}
