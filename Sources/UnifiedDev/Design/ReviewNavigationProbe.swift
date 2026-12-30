import AppKit
import Core
import SwiftUI

#if DEBUG
@MainActor
enum ReviewNavigationProbe {
    static func run(directory: String, check: (Bool, String) -> Void) async {
        let app = AppModel()
        let model = WorkspaceModel(
            workspace: Workspace(repoID: .new(), name: "Navigation", branch: "main",
                                 path: directory + "/navigation", baseBranch: "main"),
            app: app
        )
        await model.refreshChanges()
        check(model.reviewFiles.count == 9, "navigation fixture did not load its nine files")
        model.selectedFilePath = "File00.swift"
        FileReview.setShowsAllFiles(true, in: model)
        let host = NSHostingView(rootView: Fixture(model: model))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host

        for index in [6, 2, 7, 0, 6, 6, 3] {
            let path = String(format: "File%02d.swift", index)
            ReviewLandingReport.restart()
            model.selectedFilePath = path
            FileReview.setShowsAllFiles(true, in: model)
            await checkLanding(index: index, host: host, window: window, check: check)
            check(model.selectedFilePath == path,
                  "requested \(path), but the inspector selected \(model.selectedFilePath ?? "nil")")
        }
        for width: CGFloat in [420, 1100, 600] {
            ReviewLandingReport.restart()
            window.setContentSize(NSSize(width: width, height: 600))
            await checkLanding(index: 3, host: host, window: window, check: check)
        }
        await checkBlankFile(model: model, host: host, window: window, check: check)
        await checkRepeatedJump(model: model, host: host, window: window, check: check)
        await checkJumpWithResize(model: model, host: host, window: window, check: check)
        await checkKeyboardScrolling(host: host, window: window, check: check)
        ReviewLandingReport.restart()
        model.selectedFilePath = "File03.swift"
        FileReview.setShowsAllFiles(true, in: model)
        await checkLanding(index: 3, host: host, window: window, check: check)
        await checkDefinitionNavigation(model: model, host: host, window: window, check: check)
        await checkSettledDestination(model: model, host: host, window: window, check: check)
        await checkShortLastFile(model: model, host: host, window: window, check: check)
        await checkDefinitionWithResize(model: model, host: host, window: window, check: check)
        await checkForcedMisses(model: model, host: host, window: window, check: check)
        await checkFileTreeRestoration(model: model, check: check)
        check(!window.isVisible && !window.isKeyWindow, "navigation probe activated its window")
        window.contentView = nil
        withExtendedLifetime(app) {}
    }

    private static func checkFileTreeRestoration(model: WorkspaceModel, check: (Bool, String) -> Void) async {
        let key = "fileTree.expanded." + model.workspace.id.rawValue
        defer { UserDefaults.standard.removeObject(forKey: key) }
        do {
            let parent = model.workspace.path + "/Sources/Nested"
            try FileManager.default.createDirectory(atPath: parent, withIntermediateDirectories: true)
            try "let active = 1\n".write(toFile: parent + "/Active.swift", atomically: true, encoding: .utf8)
            await model.refreshFileTree(force: true)
            UserDefaults.standard.set(["Remembered", "Remembered/Child"], forKey: key)
            FileReview.openInNewTab(path: "Sources/Nested/Active.swift", in: model)
            check(FileReview.activePath(in: model) == "Sources/Nested/Active.swift", "file tree chose a different file than the active pinned tab")
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 500),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = NSHostingView(rootView: FileTreeView(model: model, query: .constant("")))
            await settle(window)
            let expanded = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
            check(expanded.isSuperset(of: ["Sources", "Sources/Nested", "Remembered", "Remembered/Child"]),
                  "opening the file tree did not reveal the active file or preserve previous folders")
            window.contentView = nil
            let notes = CenterTabStore.shared.showNotes(workspaceID: model.workspace.id)
            WorkspaceTabsStore.shared.reveal(.tool(notes.id), in: model)
            check(FileReview.activePath(in: model) == nil, "a hidden file tab was treated as active")
            window.contentView = NSHostingView(rootView: FileTreeView(model: model, query: .constant("")))
            await settle(window)
            check(Set(UserDefaults.standard.stringArray(forKey: key) ?? []) == expanded,
                  "opening the file tree without an active file lost its expanded folders")
            check(!window.isVisible && !window.isKeyWindow, "file tree probe activated its window")
            window.contentView = nil
        } catch { check(false, "file tree fixture failed: \(error)") }
    }

    private static func checkSettledDestination(model: WorkspaceModel, host: NSView, window: NSWindow,
                                                check: (Bool, String) -> Void) async {
        ReviewLandingReport.restart()
        model.selectedFilePath = "File03.swift"
        FileReview.setShowsAllFiles(true, in: model)
        await settle(window) { hasLanded(index: 3, host: host) }
        guard let scroll = scrollView(in: host), let text = firstLine(index: 3, in: host) else {
            let reviews = CenterTabStore.shared.tabs(for: model.workspace.id).filter { $0.kind == .review }
                .map { "\($0.path) all=\($0.showsAllFiles) pinned=\($0.isPinnedToPath)" }
            let details = textViews(in: host).map { String($0.string.prefix(24)) }
            check(false, "settled destination fixture is missing its views: scroll=\(scrollView(in: host) != nil) "
                + "selected=\(model.selectedFilePath ?? "nil") reviews=\(reviews) texts=\(details) "
                + "prepared \(ReviewRunProbe.preparedLayouts); \(ReviewLandingReport.summary)")
            return
        }
        let landed = scroll.contentView.bounds.origin.y
        var reading = landed
        for _ in 0..<10 where reading <= landed + 100 {
            try? await Task.sleep(for: .milliseconds(1200))
            text.scrollToVisible(NSRect(x: 0, y: 900, width: 10, height: 18))
            await settle(window)
            reading = scroll.contentView.bounds.origin.y
        }
        check(reading > landed + 100, "a settled destination pulled the review back from \(reading) to \(landed)")
        let additions = model.changedFiles.first { $0.path == "File05.swift" }?.additions
        do {
            let path = model.workspace.path + "/File05.swift"
            let body = try String(contentsOfFile: path, encoding: .utf8)
            try (body + "let file5Appended = 1\nlet file5AppendedAgain = 2\n")
                .write(toFile: path, atomically: true, encoding: .utf8)
        } catch { check(false, "could not edit the settled destination fixture: \(error)") }
        await model.refreshChanges()
        await settle(window)
        check(model.changedFiles.first { $0.path == "File05.swift" }?.additions != additions,
              "the changes refresh did not pick up the edit to File05.swift")
        check(abs(scroll.contentView.bounds.origin.y - reading) < 2,
              "a changes refresh pulled a settled review from \(reading) to \(scroll.contentView.bounds.origin.y)")
        ReviewLandingReport.restart()
        window.setContentSize(NSSize(width: 800, height: 600))
        await checkLanding(index: 3, host: host, window: window, check: check)
    }

    private static func checkDefinitionNavigation(model: WorkspaceModel, host: NSView, window: NSWindow,
                                                  check: (Bool, String) -> Void) async {
        let destination = CodeLocation(path: "File06.swift", line: 19, column: 5)
        ReviewLandingReport.restart()
        await FileReview.openFromDiff(destination, in: model, newTab: false)
        await settle(window) { textViews(in: host).contains { $0.string.hasPrefix("let file6Line18 =") } }
        check(CenterTabStore.shared.review(for: model.workspace.id)?.showsAllFiles == true, "definition left the all-files diff")
        if let text = textViews(in: host).first(where: { $0.string.hasPrefix("let file6Line18 =") }),
           let scroll = scrollView(in: host) {
            let rect = text.convert(text.bounds, to: scroll.contentView)
            check(rect.intersects(scroll.contentView.bounds), "definition token landed outside the visible diff")
            check(text.onDefinition != nil && text.onReferences != nil, "diff code has no definition or usage actions")
            let offset = (text.string as NSString).range(of: "file6Line18").location
            if let manager = text.layoutManager, let container = text.textContainer {
                let glyphs = manager.glyphRange(forCharacterRange: NSRange(location: offset, length: 1), actualCharacterRange: nil)
                let glyph = manager.boundingRect(forGlyphRange: glyphs, in: container)
                let point = text.convert(NSPoint(x: glyph.midX + text.textContainerOrigin.x, y: glyph.midY + text.textContainerOrigin.y), to: nil)
                if let event = NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [.command, .shift],
                                                  timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                                  eventNumber: 0, clickCount: 1, pressure: 1) {
                    var clicked: (Int, Bool)?
                    text.onNavigateSymbol = { clicked = ($0, $1) }
                    text.mouseDown(with: event)
                    check(clicked?.1 == true && abs((clicked?.0 ?? -100) - offset) <= 1, "Cmd-Shift-click lost its diff offset or tab intent")
                    let titles = text.menu(for: event)?.items.map(\.title) ?? []
                    check(titles.contains("Go to Definition") && titles.contains("Find Usages"), "diff context menu lost navigation actions")
                }
            }
        } else {
            check(false, "definition target did not render as its own diff row: \(textViews(in: host).map { String($0.string.prefix(28)) }), request=\(String(describing: SourceEditorState.file(model.workspace.path + "/File06.swift").diffRequest)), layouts=\(ReviewRunProbe.preparedLayouts)")
        }
        await FileReview.openFromDiff(destination, in: model, newTab: true)
        await settle(window)
        check(textViews(in: host).contains { $0.string.hasPrefix("let file6Line18 =") },
              "opening a source tab switched the existing diff into edit mode")
        check(CenterTabStore.shared.tabs(for: model.workspace.id).contains { $0.isPinnedToPath && $0.path == destination.path },
              "forced new-tab navigation reused the diff")
        let outside = CodeLocation(path: "Outside.swift", line: 2, column: 5)
        do {
            try "// outside the loaded diff\nlet outside = 1\n".write(toFile: model.workspace.path + "/Outside.swift", atomically: true, encoding: .utf8)
            await FileReview.openFromDiff(outside, in: model, newTab: false)
            check(CenterTabStore.shared.tabs(for: model.workspace.id).contains { $0.isPinnedToPath && $0.path == outside.path },
                  "a definition outside the diff did not open a new tab")
            check(SourceEditorState.file(model.workspace.path + "/Outside.swift").request == outside,
                  "new-tab navigation lost the destination position")
        } catch { check(false, "could not create the outside-diff fixture: \(error)") }
    }

    static func checkLanding(index: Int, host: NSView, window: NSWindow,
                             check: (Bool, String) -> Void) async {
        await settle(window) { hasLanded(index: index, host: host) }
        guard !hasLanded(index: index, host: host) else { return check(true, "") }
        let missed = missedLanding(index: index, host: host)
        ReviewRunProbe.save(host, name: "missed-file\(index)")
        let arrival = await lateArrival(index: index, host: host, window: window)
        check(false, "\(missed); \(arrival); \(ReviewLandingReport.summary)")
    }

    private static func missedLanding(index: Int, host: NSView) -> String {
        if let top = firstLineTop(index: index, host: host) {
            return "file \(index) landed with its first line at \(top), expected just below header \(InspectorLayout.reviewHeaderHeight)"
        }
        let details = textViews(in: host).map { String($0.string.prefix(24)) }
        let offset = scrollView(in: host)?.contentView.bounds.origin.y ?? -1
        return "file \(index) did not render its first line at offset \(offset): \(details), prepared \(ReviewRunProbe.preparedLayouts)"
    }

    private static func lateArrival(index: Int, host: NSView, window: NSWindow) async -> String {
        let missedAt = Date.now
        while Date.now.timeIntervalSince(missedAt) < 10 {
            await settle(window)
            if hasLanded(index: index, host: host) {
                return String(format: "it arrived %.1fs after the check gave up", Date.now.timeIntervalSince(missedAt))
            }
        }
        return "it had not arrived 10s after the check gave up"
    }

    static func hasLanded(index: Int, host: NSView) -> Bool {
        guard let top = firstLineTop(index: index, host: host) else { return false }
        let header = InspectorLayout.reviewHeaderHeight
        return top >= header - 1 && top <= header + 2 * CodeMetrics.rowHeight
    }

    private static func firstLineTop(index: Int, host: NSView) -> CGFloat? {
        guard let scroll = scrollView(in: host), let text = firstLine(index: index, in: host) else { return nil }
        return text.convert(text.bounds, to: scroll.contentView).minY - scroll.contentView.bounds.minY
    }

    private static func firstLine(index: Int, in view: NSView) -> WrappedCodeText.TextView? {
        if let text = view as? WrappedCodeText.TextView, text.string.hasPrefix("let file\(index)Line0 =") {
            return text
        }
        return view.subviews.lazy.compactMap { firstLine(index: index, in: $0) }.first
    }

    static func textViews(in view: NSView) -> [WrappedCodeText.TextView] {
        if let text = view as? WrappedCodeText.TextView { return [text] }
        return view.subviews.flatMap { textViews(in: $0) }
    }

    private static func checkKeyboardScrolling(host: NSView, window: NSWindow, check: (Bool, String) -> Void) async {
        guard let input = inputView(in: host), let scroll = scrollView(in: host),
              let text = firstLine(index: 3, in: host),
              let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                          timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                          characters: "", charactersIgnoringModifiers: "", isARepeat: false,
                                          keyCode: 125) else {
            check(false, "keyboard navigation fixture is missing its views")
            return
        }
        check(input.enclosingScrollView === scroll, "input observer is outside the review scroll view")
        check(window.makeFirstResponder(text), "could not focus the offscreen code view")
        input.handle(event)
        await settle(window)
        let before = scroll.contentView.bounds.origin.y
        text.scrollToVisible(NSRect(x: 0, y: 900, width: 10, height: 18))
        await settle(window)
        check(scroll.contentView.bounds.origin.y > before + 100, "navigation anchor undid keyboard scrolling")
    }

    private static func inputView(in view: NSView) -> ReviewNavigationInput.InputView? {
        if let input = view as? ReviewNavigationInput.InputView { return input }
        return view.subviews.lazy.compactMap { inputView(in: $0) }.first
    }

    static func scrollView(in view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView { return scroll }
        return view.subviews.lazy.compactMap { scrollView(in: $0) }.first
    }

    private static func settle(_ window: NSWindow) async {
        for _ in 0..<30 {
            window.contentView?.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .milliseconds(30))
        }
    }

    static func settle(_ window: NSWindow, until done: () -> Bool) async {
        await settle(window)
        let hang = Date.now.addingTimeInterval(30)
        var settledAt: Date?
        while !done(), Date.now < hang, Date.now.timeIntervalSince(settledAt ?? .now) < 5 {
            await settle(window)
            settledAt = ReviewLandingReport.isSettled ? settledAt ?? .now : nil
        }
    }

    private struct Fixture: View {
        let model: WorkspaceModel

        var body: some View {
            if let tab = CenterTabStore.shared.review(for: model.workspace.id) {
                AllFilesReviewView(model: model, selectedPath: tab.path,
                                   navigationRevision: tab.reviewNavigationRevision)
            }
        }
    }
}
#endif
