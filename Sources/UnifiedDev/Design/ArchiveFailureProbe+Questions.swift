import AppKit
import Core

#if DEBUG
extension ArchiveFailureProbe {
    private static let draft = "A draft nobody sent"
    private static let leavesAFile = "sleep 5; echo notes > left-by-the-script.txt"
    private static let unapproved = #"{"fingerprint":"other","items":[],"skippedScripts":[],"#
        + #""awaitsFirstStart":false,"wasHereBefore":true,"archivesWithoutScript":[]}"#

    private struct Place: Equatable {
        var selection: SidebarSelection
        var tab: PaneContent?
        var draft: String?
        var drawsCentre: Bool

        @MainActor
        init(app: AppModel, model: WorkspaceModel, chat: SessionID, window: NSWindow) {
            selection = app.selection
            tab = WorkspaceTabsStore.shared.selectedTab(in: model)
            draft = model.existingTranscript(for: chat)?.draft
            window.layoutIfNeeded()
            drawsCentre = ArchivedColumnsProbe.measure(window).centre?.onScreen == true
        }
    }

    static func checkQuestions(app: AppModel, store: Store, root: URL, window: NSWindow) async throws -> [String] {
        var failures: [String] = []
        let repo = try await makeProject(named: "Harbour", archiving: leavesAFile, store: store, root: root)
        let workspace = try await ArchivedColumnsProbe.worktree(
            "Harbour", branch: "harbour", in: repo, at: root, store: store
        )
        _ = try await store.upsert(Session(workspaceID: workspace.id, title: "First chat"))
        let second = try await store.upsert(Session(workspaceID: workspace.id, title: "Second chat"))
        await app.reload()
        app.selection = .workspace(workspace.id)
        app.isInspectorVisible = true
        try? await Task.sleep(for: .seconds(1))
        guard let model = app.existingModel(for: workspace.id) else { harness.fail("no model to archive") }
        await model.reloadSessions()
        WorkspaceTabsStore.shared.select(.chat(second.id), in: model)
        if await !write(draft, in: model.transcript(for: second)) { failures.append("the draft could not be written") }

        func place() -> Place { Place(app: app, model: model, chat: second.id, window: window) }
        let before = place()
        if before.tab != .chat(second.id) { failures.append("the second chat's tab could not be opened") }
        if before.draft != draft { failures.append("the second chat holds no draft to keep") }
        harness.photograph(window, named: "01-before-archiving")
        let readsTheScreen = canReadTheScreen(of: window)
        var painted = 0.0
        if readsTheScreen {
            painted = await paintedShare(ofCentreIn: window, named: "01-before-archiving-screen") ?? -1
            if painted < 0 { failures.append("the centre could not be read off the window server") }
            if (0..<0.02).contains(painted) { failures.append("the centre was empty before anything was archived") }
        } else {
            harness.log("the window is hidden, so whether the centre is drawn was not checked")
        }

        func settle(_ name: String, until holds: () -> Bool) async {
            for _ in 0..<600 {
                if place() != before { return failures.append("\(name): the window moved to \(place()) before the archive went through") }
                if holds() { return }
                try? await Task.sleep(for: .milliseconds(20))
            }
            failures.append("\(name): the question never came")
        }

        func cancel(_ name: String) async {
            harness.photograph(window, named: "\(name)-asked")
            app.cancelPendingArchive()
            app.alert = nil
            try? await Task.sleep(for: .milliseconds(600))
            if readsTheScreen, let problem = await emptyCentre(
                in: window, asMuchAs: painted, named: "\(name)-cancelled-screen"
            ) { failures.append(problem) }
            if place() != before { failures.append("\(name): cancelling left the window on \(place())") }
            if app.isArchiving(workspace.id) { failures.append("\(name): cancelling left the workspace being archived") }
            if !app.workspaces.contains(where: { $0.id == workspace.id }) {
                failures.append("\(name): cancelling lost the workspace from the sidebar")
            }
            harness.photograph(window, named: "\(name)-cancelled")
        }

        func checkHeld() async {
            for _ in 0..<300 where !app.isArchiving(workspace.id) { try? await Task.sleep(for: .milliseconds(10)) }
            try? await Task.sleep(for: .milliseconds(500))
            guard app.isArchiving(workspace.id) else { return failures.append("the archive ended before it could be looked at") }
            harness.photograph(window, named: "03-while-archiving")
            let held = shields(in: window.contentView)
            if held != 2 { failures.append("\(held) of the 2 panes are held while the workspace is archived") }
            if menuOffers("New Canvas") { failures.append("a canvas can be made in a workspace being archived") }
            for shown in [false, true, false, true] {
                app.isInspectorVisible = shown
                try? await Task.sleep(for: .milliseconds(500))
                guard app.isArchiving(workspace.id) else { return failures.append("the archive ended before the inspector was toggled") }
                if !(window.firstResponder is ArchiveInteractionShield.Shield) {
                    failures.append("the keyboard left the held panes with the inspector \(shown ? "shown" : "hidden")")
                }
            }
        }

        let loose = URL(filePath: workspace.path).appendingPathComponent("loose.txt")
        try Data("unsaved".utf8).write(to: loose)
        if !pressArchiveMenuItem() { failures.append("the menu has no archive command to press") }
        await settle("02-menu", until: { app.pendingArchive != nil })
        await cancel("02-menu")

        let asked = await app.archive(workspace, allowsConfirmation: false)
        if asked == .archived { failures.append("an agent archived unsaved work") }
        if place() != before { failures.append("an agent's refused archive moved the window") }
        try FileManager.default.removeItem(at: loose)

        let composer = Self.composer(in: window.contentView)
        if composer == nil || !window.makeFirstResponder(composer) { failures.append("the composer could not take the keyboard") }
        let archiving = Task { await app.archive(workspace, deleteBranch: false) }
        await checkHeld()
        if window.firstResponder === composer { failures.append("the composer kept the keyboard while archiving") }
        await settle("03-script-left-a-file", until: { app.pendingArchive != nil })
        _ = await archiving.value
        if !menuOffers("New Canvas") { failures.append("the menus did not come back after the archive was refused") }
        await cancel("03-script-left-a-file")
        if composer == nil || window.firstResponder !== composer {
            failures.append("the refused archive left the keyboard with \(String(describing: window.firstResponder))")
        }
        try? FileManager.default.removeItem(
            at: URL(filePath: workspace.path).appendingPathComponent("left-by-the-script.txt")
        )

        let approval = "suggestedFolder.approved.\(repo.id.rawValue)"
        try await store.setSetting(approval, unapproved)
        let unapprovedRun = Task { await app.archive(workspace, deleteBranch: false) }
        await settle("04-script-not-approved", until: { app.alert?.alternativeLabel == "Archive Without It" })
        _ = await unapprovedRun.value
        await cancel("04-script-not-approved")
        try await store.setSetting(approval, nil)

        await app.archive(workspace, deleteBranch: false)
        guard let request = app.pendingArchive else { harness.fail("the script's file was not asked about") }
        await app.confirmArchive(request)
        if app.selection != .home { failures.append("a finished archive left the window on \(app.selection)") }
        if try await store.workspace(id: workspace.id)?.state != .archived {
            failures.append("the confirmed archive did not go through")
        }
        harness.photograph(window, named: "05-archived")
        return failures
    }

    static func write(_ draft: String, in transcript: TranscriptModel) async -> Bool {
        for _ in 0..<20 {
            if transcript.draft != draft { transcript.draft = draft }
            try? await Task.sleep(for: .milliseconds(400))
            if transcript.draft == draft { return true }
        }
        return false
    }

    static func makeProject(named name: String, archiving script: String, store: Store, root: URL) async throws -> Repo {
        let path = root.appendingPathComponent("\(name)-project").path
        try FileManager.default.createDirectory(atPath: path + "/.conductor", withIntermediateDirectories: true)
        try Data("[scripts]\narchive = '\(script)'\n".utf8)
            .write(to: URL(filePath: path + "/.conductor/settings.toml"))
        try await Shell.check("git", ["init", "-q", "-b", "main"], cwd: path)
        try await Shell.check("git", ["add", "-A"], cwd: path)
        try await Shell.check("git", ArchivedColumnsProbe.author + ["commit", "-qm", "Chart the harbour"], cwd: path)
        return try await store.upsert(Repo(name: "\(name) project", path: path))
    }

    private static func shields(in view: NSView?) -> Int {
        guard let view else { return 0 }
        return view.subviews.reduce(view is ArchiveInteractionShield.Shield ? 1 : 0) { $0 + shields(in: $1) }
    }

    private static func composer(in view: NSView?) -> ComposerTextView? {
        guard let view else { return nil }
        if let composer = view as? ComposerTextView { return composer }
        return view.subviews.lazy.compactMap { composer(in: $0) }.first
    }

    private static func enabledItem(_ title: String) -> (menu: NSMenu, index: Int)? {
        for menu in (NSApp.mainMenu?.items ?? []).compactMap(\.submenu) {
            menu.delegate?.menuNeedsUpdate?(menu)
            menu.update()
            if let index = menu.items.firstIndex(where: { $0.title == title && $0.isEnabled }) { return (menu, index) }
        }
        return nil
    }

    private static func menuOffers(_ title: String) -> Bool { enabledItem(title) != nil }

    private static func pressArchiveMenuItem() -> Bool {
        guard let item = enabledItem("Archive Workspace") else { return false }
        item.menu.performActionForItem(at: item.index)
        return true
    }
}
#endif
