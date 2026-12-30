import AppKit
import Core

#if DEBUG
extension ReviewNavigationProbe {
    static func checkRepeatedJump(model: WorkspaceModel, host: NSView, window: NSWindow,
                                  check: (Bool, String) -> Void) async {
        ReviewLandingReport.restart()
        FileReview.setShowsAllFiles(true, in: model)
        await settle(window) { ReviewLandingReport.isSettled }
        check(ReviewLandingReport.isSettled && !ReviewLandingReport.summary.contains("retry"),
              "a jump to a file already in place jumped again: \(ReviewLandingReport.summary)")
        await checkLanding(index: 3, host: host, window: window, check: check)
    }

    static func checkJumpWithResize(
        to jumps: [(width: CGFloat, index: Int)] = [(900, 5), (500, 1), (1000, 7), (700, 2), (600, 3)],
        model: WorkspaceModel, host: NSView, window: NSWindow, check: (Bool, String) -> Void
    ) async {
        for (width, index) in jumps {
            ReviewLandingReport.restart()
            window.setContentSize(NSSize(width: width, height: 600))
            let path = String(format: "File%02d.swift", index)
            SourceEditorState.file(model.workspace.path + "/" + path).diffRequest = nil
            model.selectedFilePath = path
            FileReview.setShowsAllFiles(true, in: model)
            await checkLanding(index: index, host: host, window: window, check: check)
            await settle(window) { ReviewLandingReport.isSettled }
            check(ReviewLandingReport.isSettled && hasLanded(index: index, host: host),
                  "the review settled at width \(width) without file \(index) in place: \(ReviewLandingReport.summary)")
        }
    }

    static func checkShortLastFile(model: WorkspaceModel, host: NSView, window: NSWindow,
                                   check: (Bool, String) -> Void) async {
        for attempt in ["first", "repeated"] {
            ReviewLandingReport.restart()
            model.selectedFilePath = "File08.swift"
            FileReview.setShowsAllFiles(true, in: model)
            await settle(window) { ReviewLandingReport.isSettled }
            check(ReviewLandingReport.isSettled && isInView("let file8Line0 =", host: host),
                  "the \(attempt) jump to a short last file did not show it: \(ReviewLandingReport.summary)")
        }
        check(!ReviewLandingReport.summary.contains("retry"),
              "a short last file already in view was jumped to again: \(ReviewLandingReport.summary)")
    }

    static func checkDefinitionWithResize(
        to jumps: [(width: CGFloat, index: Int)] = [(1000, 7), (700, 2), (950, 5), (600, 0)],
        model: WorkspaceModel, host: NSView, window: NSWindow, check: (Bool, String) -> Void
    ) async {
        for (width, index) in jumps {
            ReviewLandingReport.restart()
            window.setContentSize(NSSize(width: width, height: 600))
            let definition = CodeLocation(path: String(format: "File%02d.swift", index), line: 19, column: 5)
            await FileReview.openFromDiff(definition, in: model, newTab: false)
            await settle(window) { ReviewLandingReport.isSettled }
            check(ReviewLandingReport.isSettled && isInView("let file\(index)Line18 =", host: host),
                  "the definition in file \(index) was not in view at width \(width): \(ReviewLandingReport.summary)")
        }
    }

    static func checkBlankFile(model: WorkspaceModel, host: NSView, window: NSWindow,
                               check: (Bool, String) -> Void) async {
        ReviewLandingReport.forcedMisses = ReviewLanding.quickRetryLimit + 1
        defer { ReviewLandingReport.forcedMisses = 0 }
        await checkJumpWithResize(
            to: [(600, 3), (900, 5), (500, 1), (600, 3)], model: model, host: host, window: window, check: check
        )
    }

    static func checkForcedMisses(model: WorkspaceModel, host: NSView, window: NSWindow,
                                  check: (Bool, String) -> Void) async {
        defer { ReviewLandingReport.forcedMisses = 0 }
        for misses in [1, ReviewLanding.quickRetryLimit + 1] {
            ReviewLandingReport.forcedMisses = misses
            await checkJumpWithResize(to: [(900, 5)], model: model, host: host, window: window, check: check)
            await checkDefinitionWithResize(to: [(700, 2), (600, 0)], model: model, host: host, window: window, check: check)
        }
    }

    private static func isInView(_ prefix: String, host: NSView) -> Bool {
        guard let scroll = scrollView(in: host),
              let text = textViews(in: host).first(where: { $0.string.hasPrefix(prefix) }) else { return false }
        var visible = scroll.contentView.bounds
        visible.origin.y += InspectorLayout.reviewHeaderHeight
        visible.size.height -= InspectorLayout.reviewHeaderHeight
        return text.convert(text.bounds, to: scroll.contentView).intersects(visible)
    }
}
#endif
