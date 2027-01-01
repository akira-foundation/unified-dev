import AppKit
import Core

#if DEBUG
@MainActor
enum ArchiveFailureProbe {
    static let harness = ProbeHarness(subject: "archive-failure")
    static var isRequested: Bool { harness.isRequested }

    static func schedule() { Task { @MainActor in await run() } }

    private static func checkBridge(app: AppModel, store: Store, root: URL) async throws -> [String] {
        var failures: [String] = []
        let repoPath = root.appendingPathComponent("bridge-project").path
        let worktree = root.appendingPathComponent("bridge-worktree").path
        try FileManager.default.createDirectory(atPath: repoPath, withIntermediateDirectories: true)
        try await Shell.check("git", ["init", "-q", "-b", "main"], cwd: repoPath)
        try await Shell.check("git", ["-c", "user.name=Unified Dev Probe", "-c", "user.email=probe@unifieddev.local",
                                      "-c", "commit.gpgsign=false", "commit", "--allow-empty", "-qm", "Fixture"], cwd: repoPath)
        try await Shell.check("git", ["worktree", "add", "-qb", "bridge-review", worktree], cwd: repoPath)
        let repo = try await store.upsert(Repo(name: "Archive bridge probe", path: repoPath))
        let workspace = try await store.upsert(Workspace(
            repoID: repo.id, name: "Finished bridge review", branch: "bridge-review",
            path: worktree, baseBranch: "main"
        ))
        let session = try await store.upsert(Session(workspaceID: workspace.id, title: "Preserved history"))
        await app.reload()
        guard let tool = app.bridgeToolbox().handler(named: "workspace_archive", for: .owner) else {
            return ["workspace_archive was not registered in the app"]
        }
        let request = MCPRequest(id: .integer(1), method: "workspace_archive",
                                 params: .object(["id": .string(workspace.id.rawValue)]))
        let localFile = URL(filePath: worktree).appendingPathComponent("local-only.txt")
        try Data("keep this file".utf8).write(to: localFile)
        app.pendingArchive = nil
        let refused = await tool.call(request, as: .owner, store: store)
        if !refused.isError { failures.append("bridge archived local-only work") }
        if app.pendingArchive != nil { failures.append("bridge refusal opened a confirmation") }
        if !FileManager.default.fileExists(atPath: localFile.path) { failures.append("bridge deleted local-only work") }
        try FileManager.default.removeItem(at: localFile)
        let completed = await tool.call(request, as: .owner, store: store)
        if completed.isError { failures.append("bridge clean archive failed: \(completed.text)") }
        if try await store.workspace(id: workspace.id)?.state != .archived {
            failures.append("bridge returned before the workspace was archived")
        }
        if FileManager.default.fileExists(atPath: worktree) { failures.append("bridge left the worktree on disk") }
        if await !Git.branchExists(workspace.branch, in: repoPath) { failures.append("bridge deleted the branch") }
        if try await store.session(id: session.id) == nil { failures.append("bridge deleted chat history") }
        let repeated = await tool.call(request, as: .owner, store: store)
        if repeated.isError { failures.append("bridge archive was not idempotent") }
        return failures
    }

    private static func run() async {
        guard Bundle.main.bundleIdentifier?.hasSuffix(".archive-failure-probe") == true,
              ProcessInfo.processInfo.environment["UD_DB_PATH"]?.isEmpty == false else {
            harness.fail("runs only in the bundle and against the database Tools/archive-failure-probe.sh makes")
        }
        let window = await harness.columnsWindow()
        guard let app = AppModel.probeInstance, let store = app.store else {
            harness.fail("no app store")
        }
        for _ in 0..<200 where !app.isLoaded { try? await Task.sleep(for: .milliseconds(100)) }
        do {
            let root = FileManager.default.temporaryDirectory
                .appendingPathComponent("unifieddev-archive-probe-\(UUID().uuidString)")
            let repo = try await makeProject(named: "Refusal", archiving: "sleep 0.3; exit 3", store: store, root: root)
            let workspace = try await ArchivedColumnsProbe.worktree(
                "Breakwater", branch: "breakwater", in: repo, at: root, store: store
            )
            let marker = URL(filePath: workspace.path).appendingPathComponent("keep.txt")
            try Data("keep this work".utf8).write(to: marker)
            let session = Session(workspaceID: workspace.id, title: "Archive probe")
            try await store.upsert(session)
            await app.reload()
            app.selection = .workspace(workspace.id)
            try? await Task.sleep(for: .milliseconds(400))
            var failures: [String] = []
            guard let model = app.existingModel(for: workspace.id) else { harness.fail("no workspace model") }
            let transcript = model.transcript(for: session)
            if await !write("Keep this draft", in: transcript) { failures.append("the draft could not be written") }
            app.hideFromSidebar(workspace.id)
            await transcript.submit("Do not start a real agent")
            if transcript.draft != "Keep this draft" { failures.append("archive accepted a new prompt") }
            let pending = try await store.pendingDeliveries(sessionID: session.id)
            if !pending.isEmpty { failures.append("archive queued a new prompt") }
            app.restoreToSidebar(workspace)
            var observations = 0
            var departures = 0
            for _ in 0..<5 {
                app.selection = .workspace(workspace.id)
                await app.archive(workspace, deleteBranch: false, alwaysConfirm: true)
                guard let request = app.pendingArchive else { harness.fail("no refusal confirmation") }
                let archive = Task { await app.confirmArchive(request) }
                while !app.isArchiving(workspace.id) { await Task.yield() }
                for _ in 0..<100 {
                    observations += 1
                    if app.selection != .workspace(workspace.id) { departures += 1 }
                    try? await Task.sleep(for: .milliseconds(2))
                }
                await archive.value
                if app.selection != .workspace(workspace.id) { departures += 1 }
                if transcript.draft != "Keep this draft" {
                    failures.append("refused archive lost the draft, which now reads \"\(transcript.draft)\"")
                }
                if model.existingTranscript(for: session.id) !== transcript {
                    failures.append("refused archive discarded its transcript model")
                }
                if app.alert == nil { failures.append("failed archive did not explain its refusal") }
                app.alert = nil
                if app.existingModel(for: workspace.id) == nil {
                    failures.append("refused archive threw away its workspace model")
                }
            }
            if departures > 0 { failures.append("a refused archive moved the window off its workspace") }
            await app.archive(workspace, deleteBranch: false, alwaysConfirm: true)
            guard let request = app.pendingArchive else { harness.fail("no second refusal") }
            let navigation = Task { await app.confirmArchive(request) }
            while !app.isArchiving(workspace.id) { await Task.yield() }
            app.selection = .ask
            await navigation.value
            if app.selection != .ask { failures.append("refusal overrode newer navigation") }
            let saved = try await store.workspace(id: workspace.id)
            if saved?.state != .active { failures.append("refused workspace was archived") }
            if try Data(contentsOf: marker) != Data("keep this work".utf8) {
                failures.append("refused archive changed the folder")
            }
            app.alert = nil
            failures += try await checkDraftsWhileLoading(in: model, store: store)
            failures += try await checkBridge(app: app, store: store, root: root)
            failures += try await checkQuestions(app: app, store: store, root: root, window: window)
            failures += try await checkAddressField(app: app, store: store, root: root, window: window)
            harness.write(.object([
                "passed": .bool(failures.isEmpty), "failures": .strings(failures),
                "observations": .integer(observations), "departures": .integer(departures),
                "fixture": .string(root.path),
            ]), echo: true)
            exit(failures.isEmpty ? 0 : 1)
        } catch { harness.fail(error.localizedDescription) }
    }
}
#endif
