import SwiftUI
import Core

struct ReviewDiffBlock<Content: View>: View {
    var height: CGFloat
    @ViewBuilder var content: () -> Content

    private struct Placement: Equatable {
        var frame: CGRect
        var revision: Int
    }

    @State private var frame: CGRect?
    @Environment(\.reviewVisibleRect) private var visibleRect
    @Environment(\.reviewGeometryRevision) private var revision
    @Environment(\.isReviewDestination) private var isDestination
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled

    var body: some View {
        Color.clear
            .frame(height: height)
            .overlay(alignment: .topLeading) {
                if isDrawn { content() }
                if !isDrawn, isDestination { ReviewLandingAnchor(kind: .undrawnBlock) }
            }
            .onGeometryChange(for: Placement.self) { [revision] proxy in
                Placement(frame: proxy.frame(in: .named(ReviewDocument.space)), revision: revision)
            } action: {
                frame = $0.frame
            }
    }

    private var isDrawn: Bool { isNearViewport || voiceOverEnabled }

    private var isNearViewport: Bool {
        guard let frame, let visibleRect else { return false }
        return ReviewViewport.isNear(top: frame.minY, bottom: frame.maxY,
                                     visibleTop: visibleRect.minY, visibleHeight: visibleRect.height)
    }
}
