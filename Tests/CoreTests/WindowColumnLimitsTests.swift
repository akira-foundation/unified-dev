import CoreGraphics
import Testing
@testable import Core

@Suite("Window column limits")
struct WindowColumnLimitsTests {
    private static let widths = WindowWidths(
        sidebar: 420, sidebarMinimum: 200, detail: 420, inspector: 280, divider: 1
    )

    private static let limits = widths.limits(
        sidebarCeiling: 420, idealSidebar: 260, idealCentre: 520, idealInspector: 380, inspectorCeiling: 760
    )

    private enum Step: CaseIterable {
        case showSidebar, hideSidebar, widenSidebar, narrowSidebar
        case showInspector, hideInspector, widenInspector, narrowInspector
        case shrinkWindow, widenWindow
    }

    private struct Window {
        var limits: WindowColumnLimits
        var width: CGFloat = 1_440
        var showsSidebar = true
        var showsInspector = true
        var sidebar: CGFloat = 260
        var inspector: CGFloat = 380

        var floor: CGFloat {
            WindowColumnLimitsTests.widths.minimum(withInspector: showsInspector, hidesSidebar: !showsSidebar)
        }

        private var dividers: CGFloat { (showsSidebar ? 1 : 0) + (showsInspector ? 1 : 0) }

        private var centre: CGFloat {
            width - dividers - (showsSidebar ? sidebar : 0) - (showsInspector ? inspector : 0)
        }

        var split: ColumnSplit {
            ColumnSplit(
                window: width, sidebar: showsSidebar ? sidebar : nil, centre: centre,
                inspector: showsInspector ? inspector : nil, divider: 1
            )
        }

        mutating func take(_ step: Step) {
            switch step {
            case .showSidebar: showsSidebar = true
            case .hideSidebar: showsSidebar = false
            case .widenSidebar: sidebar = limits.sidebar.maximum
            case .narrowSidebar: sidebar = limits.sidebar.minimum
            case .showInspector: showsInspector = true
            case .hideInspector: showsInspector = false
            case .widenInspector: inspector = limits.inspector.maximum
            case .narrowInspector: inspector = limits.inspector.minimum
            case .shrinkWindow: width = 0
            case .widenWindow: width = 1_800
            }
            width = max(width, floor)
            giveTheCentreItsMinimum()
        }

        private mutating func giveTheCentreItsMinimum() {
            if showsInspector {
                inspector = max(limits.inspector.minimum, inspector - max(0, limits.centre.minimum - centre))
            }
            if showsSidebar {
                sidebar = max(limits.sidebar.minimum, sidebar - max(0, limits.centre.minimum - centre))
            }
        }
    }

    private static let orders: [[Step]] = Step.allCases.flatMap { first in
        Step.allCases.flatMap { second in
            Step.allCases.flatMap { third in Step.allCases.map { [first, second, third, $0] } }
        }
    }

    private static func complaint(taking order: [Step], under limits: WindowColumnLimits) -> String? {
        var window = Window(limits: limits)
        for step in order {
            window.take(step)
            if let complaint = Self.limits.complaint(about: window.split) { return "\(order) at \(step): \(complaint)" }
        }
        return nil
    }

    @Test("no order of showing, hiding and resizing the columns squeezes the centre")
    func everyOrderKeepsTheCentre() {
        #expect(Self.orders.compactMap { Self.complaint(taking: $0, under: Self.limits) }.isEmpty)
    }

    @Test("a centre held to the framework's own minimum is squeezed as the sidebar comes back")
    func aLostMinimumSqueezesTheCentre() {
        let lost = WindowColumnLimits(
            sidebar: Self.limits.sidebar,
            centre: ColumnLimits(minimum: 200, ideal: 200, maximum: .infinity),
            inspector: Self.limits.inspector
        )
        let order: [Step] = [.hideSidebar, .widenInspector, .shrinkWindow, .showSidebar]
        #expect(Self.complaint(taking: order, under: lost)?.contains("under its minimum of 420") == true)
    }

    @Test("every column is held to the widths the window reserves for it")
    func limitsMatchTheFloors() {
        #expect(Self.limits.sidebar.minimum == Self.widths.sidebarMinimum)
        #expect(Self.limits.sidebar.maximum == Self.widths.sidebar)
        #expect(Self.limits.centre.minimum == Self.widths.detail)
        #expect(Self.limits.inspector.minimum == Self.widths.inspector)
        let narrowest = ColumnSplit(
            window: Self.widths.minimum(withInspector: true), sidebar: Self.limits.sidebar.maximum,
            centre: Self.limits.centre.minimum, inspector: Self.limits.inspector.minimum, divider: 1
        )
        #expect(Self.limits.complaint(about: narrowest) == nil)
    }

    @Test("an ideal width never falls outside the limits around it")
    func theIdealStaysInside() {
        #expect(ColumnLimits(minimum: 300, ideal: 260, maximum: 420).ideal == 300)
        #expect(ColumnLimits(minimum: 200, ideal: 260, maximum: 220).ideal == 220)
        let held = Self.widths.holding(sidebarContent: [312]).limits(
            sidebarCeiling: 200, idealSidebar: 260, idealCentre: 520, idealInspector: 380, inspectorCeiling: 760
        )
        #expect(held.sidebar == ColumnLimits(minimum: 312, ideal: 312, maximum: 312))
    }

    @Test("a split names the column that broke its limits", arguments: [
        (ColumnSplit(window: 1_122, sidebar: 260, centre: 200, inspector: 660, divider: 1), "the centre is 200.0"),
        (ColumnSplit(window: 1_122, sidebar: 140, centre: 560, inspector: 420, divider: 1), "the sidebar is 140.0"),
        (ColumnSplit(window: 1_400, sidebar: nil, centre: 500, inspector: 899, divider: 1), "the inspector is 899.0"),
        (ColumnSplit(window: 1_400, sidebar: nil, centre: 900, inspector: nil, divider: 1), "the columns add up to 900.0"),
    ])
    func aBrokenSplitIsNamed(split: ColumnSplit, complaint: String) {
        #expect(Self.limits.complaint(about: split)?.hasPrefix(complaint) == true)
    }
}
