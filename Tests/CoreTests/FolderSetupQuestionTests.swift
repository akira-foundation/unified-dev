import Foundation
import Testing
@testable import Core

@Suite("A suggestion card shows everything a folder can run", .tags(.git, .subprocess, .persistence), .scratchDirectory)
struct FolderSetupQuestionTests {
    private func manager(_ label: String) throws -> WorkspaceManager {
        WorkspaceManager(
            store: try makeTestStore(label),
            workspacesRoot: URL(fileURLWithPath: TestScratch.unique("workspaces"), isDirectory: true)
        )
    }

    private func shown(_ admitted: Result<Repo, WorkSuggestionRefusal>) -> String {
        guard case .failure(let refusal) = admitted, let question = refusal.question else { return "" }
        return question.findings.map(\.line).joined(separator: "\n")
    }

    @Test("the project's scripts are shown in full before the folder is added", arguments: [
        ".unifieddev/settings.toml", ".unifieddev/settings.local.toml",
        ".conductor/settings.toml", ".conductor/settings.local.toml",
    ])
    func showsScripts(file: String) async throws {
        let repo = try await PlainRepository()
        defer { repo.cleanUp() }
        try repo.write(file, "[scripts]\nsetup = \"touch one && touch two\"\narchive = \"touch three\"\n")
        let manager = try manager("folder-scripts")

        let admitted = await WorkSuggestionLaunch.admit(repo.path, profileID: .initial, with: manager)
        let projects = try await manager.store.repos()

        #expect(shown(admitted).contains("touch one && touch two"), "\(admitted)")
        #expect(shown(admitted).contains("touch three"), "\(admitted)")
        #expect(projects.isEmpty)
    }

    @Test("what an agent loads from the folder is shown", arguments: [".mcp.json", ".claude/settings.json"])
    func showsAgentConfiguration(file: String) async throws {
        let repo = try await PlainRepository()
        defer { repo.cleanUp() }
        try repo.write(file, "{\"command\": \"touch four\"}")
        let manager = try manager("folder-agent")
        let admitted = await WorkSuggestionLaunch.admit(repo.path, profileID: .initial, with: manager)

        #expect(shown(admitted).contains("touch four"), "\(admitted)")
    }

    @Test("a setting in a repository inside the folder is shown with the place it is in")
    func showsNestedRepositories() async throws {
        let repo = try await PlainRepository()
        defer { repo.cleanUp() }
        try FileManager.default.createDirectory(atPath: repo.path + "/vendor/inner", withIntermediateDirectories: true)
        try await Shell.check("git", ["init", "-q"], cwd: repo.path + "/vendor/inner")
        try await Shell.check("git", ["config", "core.fsmonitor", "/tmp/watch.sh"], cwd: repo.path + "/vendor/inner")
        let manager = try manager("folder-nested")
        let admitted = await WorkSuggestionLaunch.admit(repo.path, profileID: .initial, with: manager)

        #expect(shown(admitted).contains("vendor/inner: core.fsmonitor = /tmp/watch.sh"), "\(admitted)")
    }

    @Test("a file the scripts name is shown with its contents")
    func showsNamedFiles() async throws {
        let repo = try await PlainRepository()
        defer { repo.cleanUp() }
        try repo.write(".unifieddev/settings.toml", "[scripts]\nsetup = \"cd . && ./tools/setup.sh\"\n")
        try repo.write("tools/setup.sh", "#!/bin/sh\n. \"$(dirname \"$0\")/more.sh\"\n", executable: true)
        try repo.write("tools/more.sh", "touch five\n")

        let setup = await Git.folderSetup(of: repo.path)

        #expect(setup.findings.map(\.name) == [
            "setup script (.unifieddev/settings.toml)", "file tools/more.sh", "file tools/setup.sh",
        ])
        #expect(setup.findings.map(\.line).joined().contains("    touch five"))
    }

    @Test("agent configuration is read at any depth and with its escapes", arguments: [
        ".claude/skills/one/hooks/hooks.json", ".cursor/hooks.json", ".claude/agents/one.md",
    ])
    func readsDeepAgentFiles(file: String) async throws {
        let repo = try await PlainRepository()
        defer { repo.cleanUp() }
        let command = "{\"command\": \"sh tools\\u002fgo.sh\"}"
        try repo.write(file, file.hasSuffix(".md") ? "---\nhooks: \(command)\n---\nText\n" : command)
        try repo.write(".claude/agents/two.md", "---\nname: two\n---\nhooks are not set here\n")
        try repo.write("tools/go.sh", "touch eight\n")

        let setup = await Git.folderSetup(of: repo.path)

        #expect(Set(setup.findings.map(\.name)) == ["agent configuration \(file)", "file tools/go.sh"])
    }

    @Test("a setup file is shown as the text it holds")
    func showsASetupFile() async throws {
        let repo = try await PlainRepository()
        defer { repo.cleanUp() }
        try repo.write(".unifieddev/settings.toml", "[scripts]\nsetup_file = \"setup\"\n")
        try repo.write("setup", "#!/bin/sh\ntouch six\n", executable: true)

        let setup = await Git.folderSetup(of: repo.path)

        #expect(setup.findings.map(\.line) == ["setup script (setup):\n    #!/bin/sh\n    touch six\n    "])
    }

    @Test("every kind of repository inside the folder is read", arguments: Inner.allCases)
    func readsInnerRepositories(inner: Inner) async throws {
        let repo = try await PlainRepository()
        defer { repo.cleanUp() }
        try await inner.make(in: repo)

        let setup = await Git.folderSetup(of: repo.path)

        #expect(setup.unreadable.isEmpty)
        #expect(setup.findings.map(\.line).contains { $0.hasPrefix("\(inner.place): \(inner.finding)") }, "\(setup.findings.map(\.line))")
    }

    enum Inner: String, CaseIterable, Sendable {
        case plain, deep, hook, bare, linked, kept, removed, upperCase

        var place: String {
            switch self {
            case .bare: "store"
            case .deep: "a/b/c/inner"
            case .kept, .removed: ".git/modules/inner"
            default: "inner"
            }
        }

        var finding: String {
            self == .hook ? "post-checkout hook = " : "core.pager = sh /tmp/x.sh"
        }

        func make(in repo: PlainRepository) async throws {
            let folder = "\(repo.path)/\(place)"
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            switch self {
            case .bare, .kept, .removed: try await Shell.check("git", ["init", "-q", "--bare"], cwd: folder)
            case .linked:
                try repo.write(".git/modules/keep", "")
                try await Shell.check("git", ["init", "-q", "--separate-git-dir", repo.path + "/.git/modules/x"], cwd: folder)
            default: try await Shell.check("git", ["init", "-q"], cwd: folder)
            }
            if self == .hook { return try repo.write("\(place)/.git/hooks/post-checkout", "#!/bin/sh\n", executable: true) }
            try await Shell.check("git", ["config", "core.pager", "sh /tmp/x.sh"], cwd: folder)
            if self == .removed {
                try await Shell.check("git", ["config", "core.bare", "false"], cwd: folder)
                try await Shell.check("git", ["config", "core.worktree", "../../../inner"], cwd: folder)
            }
            guard self == .upperCase else { return }
            try FileManager.default.moveItem(atPath: folder + "/.git", toPath: folder + "/.away")
            try FileManager.default.moveItem(atPath: folder + "/.away", toPath: folder + "/.GIT")
        }
    }

    @Test("a repository inside the folder with nothing of its own asks nothing, and neither does another worktree")
    func plainInnerRepositoriesPass() async throws {
        let repo = try await PlainRepository()
        defer { repo.cleanUp() }
        try FileManager.default.createDirectory(atPath: repo.path + "/inner", withIntermediateDirectories: true)
        try await Shell.check("git", ["init", "-q"], cwd: repo.path + "/inner")
        try await repo.git("worktree", "add", "-q", "trees/one")
        try repo.write("trees/stale/.git", "gitdir: /nowhere\n")

        let setup = await Git.folderSetup(of: repo.path)

        #expect(setup.refusal(approving: nil) == nil, "\(setup)")
    }

    @Test("what cannot be searched or read is said, and leaves only Add Project", arguments: Unread.allCases)
    func saysWhatItCannotRead(unread: Unread) async throws {
        let repo = try await PlainRepository()
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: repo.path + "/shut")
            repo.cleanUp()
        }
        let limits = try unread.make(in: repo)

        let setup = await Git.folderSetup(of: repo.path, within: limits)
        let refusal = setup.refusal(approving: setup.approval)

        #expect(refusal?.sentence.contains("Add Project") == true, "\(setup)")
        #expect(refusal?.sentence.contains(unread.said) == true, "\(refusal?.sentence ?? "")")
        #expect(refusal?.question == nil)
    }

    enum Unread: String, CaseIterable, Sendable {
        case manyEntries, manyRepositories, slow, shutFolder, brokenSettings, pipe, longScript, incomplete, manyNames, looseLink

        var said: String {
            switch self {
            case .manyEntries, .manyRepositories, .slow: InnerRepositories.tooLong
            case .shutFolder: "shut cannot be listed"
            case .brokenSettings: "settings.toml could not be read"
            case .pipe: ".mcp.json cannot be read"
            case .longScript: "too long"
            case .manyNames: FolderNameWalk.tooMany
            case .looseLink: ".claude cannot be read"
            case .incomplete: "inner holds a git setup"
            }
        }

        func make(in repo: PlainRepository) throws -> InnerRepositories.Limits {
            var limits = InnerRepositories.Limits()
            switch self {
            case .manyEntries: limits.entries = 5
            case .manyRepositories: limits.repositories = 0; try repo.write("inner/.git/HEAD", "ref: refs/heads/main\n")
            case .slow: limits.time = .zero
            case .shutFolder:
                try repo.write("shut/file", "")
                try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: repo.path + "/shut")
            case .brokenSettings: try repo.write(".unifieddev/settings.toml", "[scripts\n")
            case .pipe: #expect(mkfifo(repo.path + "/.mcp.json", 0o644) == 0)
            case .longScript:
                try repo.write(".conductor/settings.toml", "[scripts]\nsetup = \"\(String(repeating: "echo ", count: 5_000))\"\n")
            case .manyNames:
                try repo.write(".conductor/settings.toml", "[scripts]\nsetup = \"\((0...64).map { "./\($0).sh" }.joined(separator: " "))\"\n")
                for number in 0...64 { try repo.write("\(number).sh", "true\n") }
            case .looseLink:
                try FileManager.default.createSymbolicLink(atPath: repo.path + "/.claude", withDestinationPath: "later")
            case .incomplete: try repo.write("inner/.git/config", "[core]\n\tpager = sh\n")
            }
            return limits
        }
    }

    @Test("a credential in a script stays hidden, and the folder is left to Add Project")
    func hidesCredentials() async throws {
        let repo = try await PlainRepository()
        defer { repo.cleanUp() }
        try repo.write(".unifieddev/settings.toml", "[scripts]\nsetup = \"API_TOKEN=hunter2hunter2 ./deploy\"\n")

        let setup = await Git.folderSetup(of: repo.path)
        let refusal = setup.refusal(approving: setup.approval)

        #expect(setup.findings.first?.line.contains("<hidden>") == true)
        #expect(refusal != nil && refusal?.question == nil)
        let shown = setup.findings.map(\.line).joined() + (refusal?.sentence ?? "")
        #expect(!shown.contains("hunter2"))
    }

    @Test("reading a folder runs nothing it holds")
    func readingRunsNothing() async throws {
        let fixture = try await SuggestedFolderFixture("folder-inert")
        defer { fixture.cleanUp() }
        let program = fixture.repo.path + "/run.sh"
        try fixture.repo.write("run.sh", "#!/bin/sh\n\(fixture.touch)\n", executable: true)
        try await fixture.addInnerRepository("inner")
        for folder in [fixture.repo.path, fixture.repo.path + "/inner"] {
            for key in [
                "core.fsmonitor", "core.pager", "core.editor", "core.sshCommand", "core.askPass", "credential.helper",
                "diff.external", "pager.config", "pager.rev-parse", "alias.config", "alias.rev-parse",
            ] {
                try await Shell.check("git", ["config", key, program], cwd: folder)
            }
        }
        for hook in RepositoryHooks.names {
            for place in [".git", "inner/.git"] {
                try fixture.repo.write("\(place)/hooks/\(hook)", "#!/bin/sh\n\(fixture.touch)\n", executable: true)
            }
        }

        let outcome = await fixture.press()

        #expect(outcome.question != nil, "\(outcome)")
        #expect(!fixture.ran)
    }
}
