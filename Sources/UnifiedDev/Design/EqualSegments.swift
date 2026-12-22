import AppKit
import Core
import SwiftUI

struct EqualSegments<Value: Hashable>: NSViewRepresentable {
    typealias NSViewType = ValuedSegmentedControl

    struct Segment {
        var value: Value
        var title: String
        var help: String?
        var accessibilityValue: String?
    }

    let accessibilityLabel: String
    let segments: [Segment]
    @Binding var selection: Value

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> ValuedSegmentedControl {
        let control = ValuedSegmentedControl(
            labels: [], trackingMode: .selectOne,
            target: context.coordinator, action: #selector(Coordinator.picked(_:))
        )
        control.segmentDistribution = .fillEqually
        control.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        control.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return control
    }

    func updateNSView(_ control: ValuedSegmentedControl, context: Context) {
        context.coordinator.parent = self
        control.setAccessibilityLabel(accessibilityLabel)
        control.segmentCount = segments.count
        control.segmentValues = segments.map(\.accessibilityValue)
        for (index, segment) in segments.enumerated() {
            control.setLabel(segment.title, forSegment: index)
            control.setToolTip(segment.help, forSegment: index)
        }
        control.selectedSegment = segments.firstIndex { $0.value == selection } ?? -1
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView control: ValuedSegmentedControl, context: Context) -> CGSize? {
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

final class ValuedSegmentedControl: NSSegmentedControl {
    override static var cellClass: AnyClass? {
        get { ValuedSegmentedCell.self }
        set { _ = newValue }
    }

    var segmentValues: [String?] {
        get { (cell as? ValuedSegmentedCell)?.segmentValues ?? [] }
        set { (cell as? ValuedSegmentedCell)?.segmentValues = newValue }
    }
}

final class ValuedSegmentedCell: NSSegmentedCell {
    var segmentValues: [String?] = []
    private var isLabellingChildren = false

    override func accessibilityChildren() -> [Any]? {
        let children = super.accessibilityChildren()
        guard !isLabellingChildren else { return children }
        isLabellingChildren = true
        defer { isLabellingChildren = false }
        for (index, child) in (children ?? []).enumerated() where segmentValues.indices.contains(index) {
            (child as? NSAccessibilityProtocol)?.setAccessibilityValue(segmentValues[index])
        }
        return children
    }
}
