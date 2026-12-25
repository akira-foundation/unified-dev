import Core
import SwiftUI

extension View {
    func splitColumn(_ limits: ColumnLimits, onWidth: @escaping (CGFloat) -> Void) -> some View {
        onGeometryChange(for: CGFloat.self) { $0.size.width } action: { onWidth($0) }
            .splitColumn(limits)
    }

    func splitColumn(_ limits: ColumnLimits) -> some View {
        navigationSplitViewColumnWidth(min: limits.minimum, ideal: limits.ideal, max: limits.maximum)
    }
}
