import AppKit
import Core

@MainActor
final class MarkdownMeasuringLayouts {
    private var measuring: (width: Double, layout: NSLayoutManager)?

    func height(at width: Double, of storage: NSTextStorage) -> CGFloat {
        let layout = measuring?.width == width ? measuring?.layout : attach(width, to: storage)
        guard let layout, let container = layout.textContainers.first else { return 0 }
        layout.ensureLayout(for: container)
        return ceil(layout.usedRect(for: container).height)
    }

    private func attach(_ width: Double, to storage: NSTextStorage) -> NSLayoutManager {
        if let old = measuring?.layout { storage.removeLayoutManager(old) }
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: width, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        measuring = (width, layout)
        return layout
    }
}
