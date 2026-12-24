import AppKit
import Core

#if DEBUG
extension WindowFoldProbe {
    struct ColumnReading {
        var split: ColumnSplit
        var minimums: [CGFloat]

        @MainActor
        init?(_ window: NSWindow) {
            window.layoutIfNeeded()
            guard let view = window.contentView?.mainSplitView(),
                  let items = (view.delegate as? NSSplitViewController)?.splitViewItems, items.count == 3 else { return nil }
            let frames = items.map { $0.viewController.view.convert($0.viewController.view.bounds, to: view) }
            let sidebar = items[0].isCollapsed ? nil : frames[0].maxX
            split = ColumnSplit(
                window: window.contentRect(forFrameRect: window.frame).width,
                sidebar: sidebar,
                centre: frames[1].maxX - (sidebar.map { $0 + view.dividerThickness } ?? 0),
                inspector: items[2].isCollapsed ? nil : frames[2].width,
                divider: view.dividerThickness
            )
            minimums = items.map(\.minimumThickness)
        }

        var json: JSONValue {
            .object([
                "window": .number(Double(split.window)),
                "sidebar": split.sidebar.map { .number(Double($0)) } ?? .null,
                "centre": .number(Double(split.centre)),
                "inspector": split.inspector.map { .number(Double($0)) } ?? .null,
                "minimums": .numbers(minimums),
            ])
        }
    }

    static var limits: WindowColumnLimits {
        UnifiedDevApp.columnLimits(UnifiedDevApp.widths, sidebarCeiling: UnifiedDevApp.widths.sidebar)
    }

    static func checkOrders(
        window: NSWindow, app: AppModel, showing workspaces: [(name: String, id: WorkspaceID)]
    ) async -> (report: JSONValue, failures: [String]) {
        var readings: [String: JSONValue] = [:]
        var failures: [String] = []

        for workspace in workspaces {
            app.selection = .workspace(workspace.id)
            for (number, order) in orders.enumerated() {
                var taken: [String] = []
                await start(window: window, app: app)
                for step in order {
                    take(step, window: window, app: app)
                    taken.append(step.rawValue)
                    try? await Task.sleep(for: .milliseconds(650))
                    let name = "\(workspace.name)-\(number)-" + taken.joined(separator: "-")
                    guard let reading = ColumnReading(window) else {
                        failures.append("\(name): the window has no three columns to read")
                        continue
                    }
                    readings[name] = reading.json
                    if let complaint = limits.complaint(about: reading.split) { failures.append("\(name): \(complaint)") }
                    if reading.minimums[0] < limits.sidebar.minimum {
                        failures.append("\(name): the window holds the sidebar to \(reading.minimums[0]), not \(limits.sidebar.minimum)")
                    }
                    if reading.minimums[1] != limits.centre.minimum {
                        failures.append("\(name): the window holds the centre to \(reading.minimums[1]), not \(limits.centre.minimum)")
                    }
                }
                harness.photograph(window, named: "order-\(workspace.name)-\(number)")
            }
        }
        return (.object(readings), failures)
    }

    private enum Step: String {
        case toggleSidebar, toggleInspector, shrink, widen, dragInspectorWide, dragSidebarWide
    }

    private static let orders: [[Step]] = [
        [.toggleSidebar, .shrink, .toggleSidebar],
        [.toggleSidebar, .dragInspectorWide, .shrink, .toggleSidebar],
        [.dragSidebarWide, .toggleInspector, .shrink, .toggleInspector],
        [.toggleInspector, .toggleSidebar, .shrink, .toggleInspector, .toggleSidebar],
        [.shrink, .dragInspectorWide, .dragSidebarWide, .widen, .shrink],
    ]

    private static func start(window: NSWindow, app: AppModel) async {
        app.isSidebarHidden = false
        app.isInspectorVisible = true
        resize(window, to: 1_440)
        try? await Task.sleep(for: .milliseconds(800))
    }

    private static func take(_ step: Step, window: NSWindow, app: AppModel) {
        let split = window.contentView?.mainSplitView()
        switch step {
        case .toggleSidebar: NotificationCenter.default.post(name: .unifieddevToggleSidebar, object: nil)
        case .toggleInspector: app.isInspectorVisible.toggle()
        case .shrink: resize(window, to: UnifiedDevApp.windowFloor(for: app))
        case .widen: resize(window, to: 1_600)
        case .dragInspectorWide:
            split?.setPosition((split?.bounds.width ?? 0) - limits.inspector.maximum, ofDividerAt: 1)
        case .dragSidebarWide: split?.setPosition(limits.sidebar.maximum, ofDividerAt: 0)
        }
    }

    static func resize(_ window: NSWindow, to width: CGFloat) {
        var frame = window.frame
        frame.size.width = width
        window.setFrame(frame, display: true)
    }
}
#endif
