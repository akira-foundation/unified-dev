import SwiftUI
import Core

enum ReviewDocument {
    nonisolated static let space = "review-document"

    nonisolated static func publishedRect(of visible: CGRect) -> CGRect {
        let top = ReviewViewport.publishedTop(visibleTop: visible.minY, visibleHeight: visible.height)
        return CGRect(x: 0, y: top, width: 0, height: visible.height)
    }
}

struct ReviewVisibleRectCorrection: Equatable {
    var rect: CGRect
    var revision: Int
}

extension EnvironmentValues {
    @Entry var reviewVisibleRect: CGRect?
    @Entry var reviewGeometryRevision = 0
}

extension View {
    func publishesReviewVisibleRect(correctedTo correction: ReviewVisibleRectCorrection? = nil) -> some View {
        modifier(ReviewVisibleRectPublisher(correction: correction))
    }
}

private struct ReviewVisibleRectPublisher: ViewModifier {
    let correction: ReviewVisibleRectCorrection?
    @State private var published: CGRect?

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: CGRect.self) { geometry in
                ReviewDocument.publishedRect(of: geometry.visibleRect)
            } action: { _, rect in
                published = rect
            }
            .onChange(of: correction) { _, correction in
                if let correction { published = correction.rect }
            }
            .environment(\.reviewVisibleRect, published)
            .environment(\.reviewGeometryRevision, correction?.revision ?? 0)
    }
}
