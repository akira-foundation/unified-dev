import AppKit
import Core
import SwiftUI

#if DEBUG
@MainActor
enum AgentSwitcherProbe {
    private static let flag = "--agent-switcher-probe"
    private static let windowSize = CGSize(width: SettingsWindowShell<SettingsTab, EmptyView>.idealSize.width, height: 700)

    static var isRequested: Bool { CommandLine.arguments.contains(flag) }

    static func runAndExit() -> Never {
        Snapshot.refuseWithoutDatabase(flag: flag)
        NSApplication.shared.setActivationPolicy(.prohibited)
        Task { await run() }
        RunLoop.main.run()
        exit(1)
    }

    private static var directory: String {
        ProbeHarness.text(flag, or: NSTemporaryDirectory() + "unifieddev-agent-switcher")
    }

    private static func run() async {
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let app = AppModel()
        await app.bootstrap()
        var failures = 0
        for round in 1...max(1, ProbeHarness.count("--rounds", or: 3)) {
            for alone in [true, false] {
                for kind in AgentKind.allCases {
                    let reading = await measure(kind, alone: alone, app: app, round: round)
                    print((alone ? "alone " : "pane ") + reading.line)
                    if !reading.fits { failures += 1 }
                }
            }
        }
        let picks = await picksEverySegment()
        print("selection follows every segment: \(picks)")
        FileHandle.standardError.write(Data("\(failures) of the readings overflowed\n".utf8))
        exit(failures == 0 && picks ? 0 : 1)
    }

    private final class Picked {
        var kind = AgentKind.claudeCode
    }

    private static func picksEverySegment() async -> Bool {
        let picked = Picked()
        let selection = Binding(get: { picked.kind }, set: { picked.kind = $0 })
        let host = NSHostingController(rootView: AgentSwitcher(selection: selection) { _ in "Connected" })
        host.view.frame = CGRect(origin: .zero, size: CGSize(width: 570, height: 40))
        host.view.layoutSubtreeIfNeeded()
        guard let control: NSSegmentedControl = first(in: host.view) else { return false }
        for (index, kind) in AgentKind.allCases.enumerated().reversed() {
            control.selectedSegment = index
            control.sendAction(control.action, to: control.target)
            try? await Task.sleep(for: .milliseconds(50))
            guard picked.kind == kind else { return false }
        }
        return true
    }

    private struct Reading {
        var kind: AgentKind
        var shift: CGFloat
        var control: CGRect
        var detail: CGRect

        var highlighted: Bool
        var labelsFit: Bool
        var spoken: Bool

        var fits: Bool {
            shift == 0 && control.width > 0 && control.minX >= detail.minX && control.maxX <= detail.maxX
                && highlighted && labelsFit && spoken
        }

        var line: String {
            "\(kind.rawValue) shift=\(shift) control=\(control.minX)...\(control.maxX) detail=\(detail.minX)...\(detail.maxX) highlighted=\(highlighted) labelsFit=\(labelsFit) spoken=\(spoken) \(fits ? "fits" : "overflows")"
        }
    }

    private static func measure(_ kind: AgentKind, alone: Bool, app: AppModel, round: Int) async -> Reading {
        let host = NSHostingController(rootView:
            SettingsWindowShell(
                navigation: .constant(SettingsNavigation(current: SettingsTab.agents)),
                sections: SettingsTab.sections,
                searchPrompt: "Search"
            ) { _ in
                if alone {
                    AnyView(Form { Section { AgentSwitcher(selection: .constant(kind)) { _ in "Connected" } } }.settingsForm())
                } else {
                    AnyView(AgentsSettingsView(selection: kind))
                }
            }
            .environment(app)
        )
        host.sizingOptions = []
        let window = NSWindow(
            contentRect: CGRect(origin: CGPoint(x: -30_000, y: -30_000), size: windowSize),
            styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false
        )
        window.contentViewController = host
        window.setContentSize(windowSize)
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        try? await Task.sleep(for: .seconds(3))
        window.setContentSize(CGSize(width: windowSize.width + 50, height: windowSize.height))
        try? await Task.sleep(for: .milliseconds(500))
        window.setContentSize(windowSize)
        try? await Task.sleep(for: .seconds(1))
        host.view.layoutSubtreeIfNeeded()

        let segmented: NSSegmentedControl? = first(in: host.view)
        let control = segmented.map { $0.convert($0.bounds, to: nil) } ?? .zero
        let split: NSSplitView? = first(in: host.view)
        let panes = split?.subviews.map { $0.convert($0.bounds, to: nil) } ?? []
        snap(host.view, name: "\(alone ? "alone" : "pane")-\(kind.rawValue)-\(round)")
        return Reading(
            kind: kind,
            shift: panes.first?.minX ?? 0,
            control: control,
            detail: CGRect(
                x: SettingsWindowShell<SettingsTab, EmptyView>.sidebarWidth.min, y: 0,
                width: host.view.bounds.maxX - SettingsWindowShell<SettingsTab, EmptyView>.sidebarWidth.min, height: 0
            ),
            highlighted: segmented?.selectedSegment == AgentKind.allCases.firstIndex(of: kind),
            labelsFit: segmented.map(labelsFit) ?? false,
            spoken: segmented.map(speaksEveryState) ?? false
        )
    }

    private static func labelsFit(_ control: NSSegmentedControl) -> Bool {
        let font = control.font ?? .systemFont(ofSize: NSFont.systemFontSize)
        let segment = control.bounds.width / CGFloat(max(1, control.segmentCount))
        return (0..<control.segmentCount).allSatisfy { index in
            let label = (control.label(forSegment: index) ?? "") as NSString
            return label.size(withAttributes: [.font: font]).width < segment
        }
    }

    private static func speaksEveryState(_ control: NSSegmentedControl) -> Bool {
        let group = control.accessibilityChildren()?.first as? NSAccessibilityProtocol
        let children = group?.accessibilityChildren() ?? []
        return children.count == control.segmentCount && children.allSatisfy { child in
            ((child as? NSAccessibilityProtocol)?.accessibilityValue() as? String)?.isEmpty == false
        }
    }

    private static func first<Found: NSView>(in view: NSView) -> Found? {
        if let found = view as? Found { return found }
        return view.subviews.lazy.compactMap { first(in: $0) }.first
    }

    private static func snap(_ view: NSView, name: String) {
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?
            .write(to: URL(filePath: directory + "/" + name + ".png"))
    }
}
#endif
