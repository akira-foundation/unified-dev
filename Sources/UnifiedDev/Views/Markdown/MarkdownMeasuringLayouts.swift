import AppKit
import Core

@MainActor
final class MarkdownMeasuringLayouts {
    private var order = MarkdownMeasureWidths(capacity: 2)
    private var layouts: [Double: NSLayoutManager] = [:]

    func height(at width: Double, of storage: NSTextStorage) -> CGFloat {
        for gone in order.use(width) {
            if let layout = layouts.removeValue(forKey: gone) { storage.removeLayoutManager(layout) }
        }
        let layout = layouts[width] ?? attach(width, to: storage)
        guard let container = layout.textContainers.first else { return 0 }
        layout.ensureLayout(for: container)
        return ceil(layout.usedRect(for: container).height)
    }

    private func attach(_ width: Double, to storage: NSTextStorage) -> NSLayoutManager {
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: width, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        layouts[width] = layout
        return layout
    }
}
