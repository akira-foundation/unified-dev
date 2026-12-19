import AppKit
import Core
import SwiftUI

extension MarkdownTextView {
    #if DEBUG
    static var probeLayoutTap: ((Double) -> Void)?
    #endif

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: LinkTextView, context: Context) -> CGSize? {
        #if DEBUG
        let started = Self.probeLayoutTap == nil ? 0 : ProcessInfo.processInfo.systemUptime
        defer { Self.probeLayoutTap?(ProcessInfo.processInfo.systemUptime - started) }
        #endif
        guard let storage = nsView.textStorage, let container = nsView.textContainer,
              let layout = nsView.layoutManager, let overlay = nsView.markdown else { return nil }
        let plan = MarkdownTextMeasure.plan(
            proposed: proposal.width.map(Double.init), ideal: Double(TranscriptLayout.proseMeasure),
            shown: Double(container.containerSize.width)
        )
        let width = CGFloat(plan.reportedWidth)
        guard storage.length > 0 else { return CGSize(width: width, height: 0) }
        switch plan.layout {
        case let .apart(ideal):
            return CGSize(width: width, height: overlay.measuring.height(at: ideal, of: storage))
        case let .resized(wanted):
            container.containerSize = CGSize(width: CGFloat(wanted), height: CGFloat.greatestFiniteMagnitude)
            nsView.needsLayout = true
        case .shown:
            break
        }
        layout.ensureLayout(for: container)
        return CGSize(width: width, height: ceil(layout.usedRect(for: container).height))
    }
}
