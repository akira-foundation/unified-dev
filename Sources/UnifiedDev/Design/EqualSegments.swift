import AppKit
import Core
import SwiftUI

struct EqualSegments<Value: Hashable>: NSViewRepresentable {
    struct Segment {
        var value: Value
        var title: String
        var help: String?
    }

    let accessibilityLabel: String
    let segments: [Segment]
    @Binding var selection: Value

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSSegmentedControl {
        let control = NSSegmentedControl(
            labels: [], trackingMode: .selectOne,
            target: context.coordinator, action: #selector(Coordinator.picked(_:))
        )
        control.segmentDistribution = .fillEqually
        control.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        control.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return control
    }

    func updateNSView(_ control: NSSegmentedControl, context: Context) {
        context.coordinator.parent = self
        control.setAccessibilityLabel(accessibilityLabel)
        control.segmentCount = segments.count
        for (index, segment) in segments.enumerated() {
            control.setLabel(segment.title, forSegment: index)
            control.setToolTip(segment.help, forSegment: index)
        }
        control.selectedSegment = segments.firstIndex { $0.value == selection } ?? -1
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView control: NSSegmentedControl, context: Context) -> CGSize? {
        let font = control.font ?? .systemFont(ofSize: NSFont.systemFontSize)
        let labels = segments.map { ($0.title as NSString).size(withAttributes: [.font: font]).width }.map(Double.init)
        let width = EqualSegmentsLayout.width(proposed: proposal.width.map(Double.init), labelWidths: labels)
        return CGSize(width: width, height: control.intrinsicContentSize.height)
    }

    @MainActor
    final class Coordinator: NSObject {
        var parent: EqualSegments

        init(_ parent: EqualSegments) {
            self.parent = parent
        }

        @objc func picked(_ control: NSSegmentedControl) {
            guard parent.segments.indices.contains(control.selectedSegment) else { return }
            parent.selection = parent.segments[control.selectedSegment].value
        }
    }
}
