import AppKit
import Core
import SwiftUI

#if DEBUG
@MainActor
enum ReviewBandProbe {
    static let hunkCount = 60

    static func run(directory: String, check: (Bool, String) -> Void) async -> JSONValue {
        let app = AppModel()
        let model = WorkspaceModel(
            workspace: Workspace(repoID: .new(), name: "Bands", branch: "main",
                                 path: directory + "/hunks", baseBranch: "main"),
            app: app
        )
        await model.refreshChanges()
        guard let file = model.changedFiles.first(where: { $0.path == "Sources/ManyHunks.swift" }) else {
            check(false, "band fixture did not load its modified file")
            return .null
        }
        let eager = await measure(model: model, file: file, deferred: false, check: check)
        let deferred = await measure(model: model, file: file, deferred: true, check: check)
        check(eager.bands.first == hunkCount,
              "the eager diff drew \(eager.bands.first ?? -1) bands, expected one per hunk, \(hunkCount)")
        check((eager.expanders.first ?? 0) >= hunkCount - 1,
              "the eager diff drew \(eager.expanders.first ?? -1) expanders, expected one between every two hunks")
        check(abs(deferred.height - eager.height) < 1,
              "the deferred diff is \(deferred.height) tall, the drawn one \(eager.height)")
        for (index, offset) in deferred.offsets.enumerated() {
            let count = deferred.bands[index]
            check(count > 0, "no band was drawn near offset \(offset)")
            check(count < hunkCount / 4, "\(count) of \(hunkCount) bands were drawn at offset \(offset)")
            check(deferred.expanders[index] < hunkCount / 4,
                  "\(deferred.expanders[index]) expanders were drawn at offset \(offset)")
        }
        withExtendedLifetime(app) {}
        return .object([
            "hunks": .integer(hunkCount),
            "eager": .array(eager.bands.map(JSONValue.integer)),
            "deferred": .array(deferred.bands.map(JSONValue.integer)),
            "eagerExpanders": .array(eager.expanders.map(JSONValue.integer)),
            "deferredExpanders": .array(deferred.expanders.map(JSONValue.integer)),
            "eagerHeight": .number(Double(eager.height)),
            "deferredHeight": .number(Double(deferred.height)),
        ])
    }

    private struct Measurement {
        var height: CGFloat = 0
        var offsets: [CGFloat] = []
        var bands: [Int] = []
        var expanders: [Int] = []
    }

    private static func measure(
        model: WorkspaceModel, file: ChangedFile, deferred: Bool, check: (Bool, String) -> Void
    ) async -> Measurement {
        model.forgetHeldDiff(for: file.path)
        let host = NSHostingView(rootView: Fixture(model: model, file: file, deferred: deferred))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 600),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        defer { window.contentView = nil }
        var result = Measurement()
        for _ in 0..<40 {
            await settle(window)
            if count(DiffBandIdentifier.hunk, in: host) > 0 { break }
        }
        if count(DiffBandIdentifier.hunk, in: host) == 0 {
            var tally: [String: Int] = [:]
            roles(in: host, into: &tally)
            check(false, "no band in the accessibility tree, deferred: \(deferred), tree: \(tally)")
        }
        guard let scroll = scrollView(in: host) else {
            check(false, "band fixture has no scroll view")
            return result
        }
        result.height = scroll.documentView?.bounds.height ?? 0
        let bottom = max(0, result.height - scroll.contentView.bounds.height)
        for fraction in [0, 0.5, 1, 0.25] as [CGFloat] {
            let target = (bottom * fraction).rounded()
            scroll.contentView.scroll(to: NSPoint(x: 0, y: target))
            scroll.reflectScrolledClipView(scroll.contentView)
            await settle(window)
            let landed = scroll.contentView.bounds.origin.y
            check(abs(landed - target) < 1, "the diff jumped from \(target) to \(landed), deferred: \(deferred)")
            let height = scroll.documentView?.bounds.height ?? 0
            check(abs(height - result.height) < 1,
                  "the diff height moved from \(result.height) to \(height) at \(target), deferred: \(deferred)")
            result.offsets.append(target)
            result.bands.append(count(DiffBandIdentifier.hunk, in: host))
            result.expanders.append(count(DiffBandIdentifier.expander, in: host))
        }
        check(!window.isVisible && !window.isKeyWindow, "band probe activated its window")
        return result
    }

    private static func count(_ identifier: String, in root: Any?) -> Int {
        guard let element = root as? any NSAccessibilityProtocol else { return 0 }
        let own = element.accessibilityIdentifier() == identifier ? 1 : 0
        return (element.accessibilityChildren() ?? []).reduce(own) { $0 + count(identifier, in: $1) }
    }

    private static func roles(in root: Any?, into tally: inout [String: Int]) {
        guard let element = root as? any NSAccessibilityProtocol else { return }
        let role = element.accessibilityRole()?.rawValue ?? "none"
        tally[role + ":" + (element.accessibilityIdentifier() ?? ""), default: 0] += 1
        for child in element.accessibilityChildren() ?? [] { roles(in: child, into: &tally) }
    }

    private static func settle(_ window: NSWindow) async {
        for _ in 0..<3 {
            window.contentView?.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .milliseconds(30))
        }
    }

    private static func scrollView(in view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView { return scroll }
        return view.subviews.lazy.compactMap { scrollView(in: $0) }.first
    }
}

private struct Fixture: View {
    let model: WorkspaceModel
    let file: ChangedFile
    let deferred: Bool

    var body: some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: 0) {
                DiffView(model: model, file: file, embeddedWidth: 1000, defersDistantBlocks: deferred,
                         onToggleCollapsed: {})
            }
            .coordinateSpace(.named(ReviewDocument.space))
        }
        .defaultScrollAnchor(.topLeading)
        .publishesReviewVisibleRect()
    }
}
#endif
