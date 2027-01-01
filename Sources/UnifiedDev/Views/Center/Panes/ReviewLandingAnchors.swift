import AppKit
import Core
import SwiftUI

@MainActor
final class ReviewLandingAnchors {
    private let views = NSHashTable<ReviewLandingAnchor.AnchorView>.weakObjects()

    func add(_ view: ReviewLandingAnchor.AnchorView) { views.add(view) }

    func isPresent(_ kind: ReviewLandingAnchor.Kind) -> Bool {
        present(kind) != nil
    }

    func align(_ kind: ReviewLandingAnchor.Kind) -> Bool {
        guard let anchor = present(kind), let place = kind.place, let reading = anchor.reading,
              let scroll = anchor.enclosingScrollView else { return false }
        let clip = scroll.contentView
        let target = clip.bounds.offsetBy(dx: 0, dy: reading.distance(to: place))
        clip.scroll(to: clip.constrainBoundsRect(target).origin)
        scroll.reflectScrolledClipView(clip)
        return true
    }

    private func present(_ kind: ReviewLandingAnchor.Kind) -> ReviewLandingAnchor.AnchorView? {
        views.allObjects.first { $0.kind == kind && $0.reading != nil }
    }

    func sight(of kind: ReviewLandingAnchor.Kind) -> ReviewLanding.Sight {
        let inPlace = views.allObjects.filter { $0.kind == kind && $0.isInPlace }
        guard !inPlace.isEmpty else { return .missed }
        guard undrawnBlock == nil else { return .undrawn }
        return inPlace.allSatisfy(\.isLoading) ? .loading : .landed
    }

    var rectOverUndrawnBlock: CGRect? {
        undrawnBlock?.enclosingScrollView.map { ReviewDocument.publishedRect(of: $0.contentView.bounds) }
    }

    private var undrawnBlock: ReviewLandingAnchor.AnchorView? {
        views.allObjects.first { $0.kind == .undrawnBlock && $0.reading?.isInView == true }
    }
}

extension EnvironmentValues {
    @Entry var reviewLandingAnchors: ReviewLandingAnchors?
    @Entry var isReviewDestination = false
}

struct ReviewLandingAnchor: NSViewRepresentable {
    enum Kind: Equatable {
        case file(String)
        case line(String)
        case undrawnBlock

        var place: ReviewDestinationReading.Anchor? {
            switch self {
            case .file: .fileTop
            case .line: .line
            case .undrawnBlock: nil
            }
        }
    }

    var kind: Kind
    var isLoading = false
    @Environment(\.reviewLandingAnchors) private var anchors

    func makeNSView(context: Context) -> AnchorView { AnchorView(kind: kind) }

    func updateNSView(_ view: AnchorView, context: Context) {
        view.kind = kind
        view.isLoading = isLoading
        anchors?.add(view)
    }

    final class AnchorView: NSView {
        var kind: Kind
        var isLoading = false

        init(kind: Kind) {
            self.kind = kind
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        override var isFlipped: Bool { true }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        var isInPlace: Bool {
            guard let place = kind.place else { return false }
            return reading?.isInPlace(place) == true
        }

        var reading: ReviewDestinationReading? {
            guard window != nil, !isHiddenOrHasHiddenAncestor, let scroll = enclosingScrollView,
                  let document = scroll.documentView else { return nil }
            let clip = scroll.contentView
            let frame = convert(bounds, to: clip)
            return ReviewDestinationReading(
                top: frame.minY - clip.bounds.minY,
                bottom: frame.maxY - clip.bounds.minY,
                headerBottom: clip.contentInsets.top + InspectorLayout.reviewHeaderHeight,
                viewportHeight: clip.bounds.height,
                isAtDocumentEnd: clip.bounds.maxY >= document.frame.height + clip.contentInsets.bottom - 1
            )
        }
    }
}
