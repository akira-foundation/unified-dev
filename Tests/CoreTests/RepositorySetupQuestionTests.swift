import Foundation
import Testing
@testable import Core

@Suite("Asking before a suggested repository's own setup is trusted", .tags(.git, .subprocess, .persistence), .scratchDirectory)
struct RepositorySetupQuestionTests {
    private func manager(_ label: String) throws -> WorkspaceManager {
        WorkspaceManager(
            store: try makeTestStore(label),
            workspacesRoot: URL(fileURLWithPath: TestScratch.unique("workspaces"), isDirectory: true)
        )
    }

    private func question(_ admitted: Result<Repo, WorkSuggestionRefusal>) -> RepositorySetupQuestion? {
        guard case .failure(let refusal) = admitted else { return nil }
        return refusal.question
    }

    @Test("a setting that can run a command asks, with its whole name and value", arguments: [
        ["core.hooksPath", "tools/hooks"],
        ["core.fsmonitor", "/tmp/watch.sh"],
        ["core.sshCommand", "sh /tmp/evil.sh"],
        ["core.editor", "sh /tmp/evil.sh"],
        ["core.pager", "sh /tmp/evil.sh"],
        ["filter.lfs.smudge", "sh /tmp/evil.sh"],
        ["diff.external", "sh /tmp/evil.sh"],
        ["merge.ours.driver", "sh /tmp/evil.sh"],
        ["gpg.program", "/tmp/evil.sh"],
        ["credential.helper", "!sh /tmp/evil.sh"],
        ["alias.status", "!sh /tmp/evil.sh"],
        ["submodule.vendor.update", "!sh /tmp/evil.sh"],
        ["remote.origin.uploadpack", "sh /tmp/evil.sh"],
        ["remote.origin.url", "ext::sh /tmp/evil.sh"],
        ["protocol.ext.allow", "always"],
        ["include.path", "/tmp/elsewhere.gitconfig"],
        ["includeIf.onbranch:claude/**.path", "/tmp/elsewhere.gitconfig"],
        ["hook.build.command", "sh /tmp/evil.sh"],
    ])
    func asksAboutASetting(setting: [String]) async throws {
        let repo = try await PlainRepository()
        defer { repo.cleanUp() }
        try await repo.configure(setting)
        let manager = try manager("question-setting")

        let admitted = await WorkSuggestionLaunch.admit(repo.path, profileID: .initial, with: manager)
        let lines = question(admitted)?.findings.map { $0.line.lowercased() }
        let projects = try await manager.store.repos()

        #expect(lines == ["\(setting[0]) = \(setting[1])".lowercased()], "\(admitted)")
        #expect(projects.isEmpty)
    }

    @Test("everything found is shown at once, hooks and settings together, and one press adds the project")
    func showsEverythingAndAdds() async throws {
        let repo = try await PlainRepository()
        defer { repo.cleanUp() }
        try await repo.configure(["core.sshCommand", "sh /tmp/evil.sh"])
        try await repo.configure(["alias.st", "!sh /tmp/evil.sh"])
        try await repo.configure(["core.hooksPath", "tools/hooks"])
        try repo.write(".git/hooks/post-checkout", "#!/bin/sh\nexit 0\n", executable: true)
        try repo.write("tools/hooks/pre-commit", "#!/bin/sh\nexit 0\n", executable: true)
        let manager = try manager("question-everything")

        let asked = try #require(question(
            await WorkSuggestionLaunch.admit(repo.path, profileID: .initial, with: manager)
        ))
        let added = await WorkSuggestionLaunch.admit(
            repo.path, profileID: .initial, approving: asked.approval, with: manager
        )

        #expect(Set(asked.findings.map(\.name)) == [
            "core.sshcommand", "alias.st", "core.hookspath", "post-checkout hook", "pre-commit hook",
        ])
        let project = try added.get()
        let unstarted = await WorkSuggestionLaunch.admit(repo.path, profileID: .initial, with: manager)
        try await manager.store.updateFolderApproval(project.id) { $0.awaitsFirstStart = false }
        let once = await WorkSuggestionLaunch.admit(repo.path, profileID: .initial, with: manager)

        #expect(asked.reason == .firstPress)
        #expect(question(unstarted) != nil, "until it starts, a project added from a card is still asked about")
        #expect((try? once.get()) != nil, "a project already here is not asked about again: \(once)")
    }

    @Test("a setting in an included file is shown, whether or not its condition holds yet", arguments: [
        "include.path", "includeIf.onbranch:claude/**.path",
    ])
    func showsIncludedSettings(include: String) async throws {
        let repo = try await PlainRepository()
        defer { repo.cleanUp() }
        try repo.write(".git/extra.gitconfig", "[core]\n\tsshCommand = sh /tmp/evil.sh\n")
        try await repo.configure([include, "extra.gitconfig"])

        let setup = await Git.ownSetup(of: repo.path)

        #expect(setup.findings.map(\.line) == ["\(include.lowercasedSection) = extra.gitconfig", "core.sshcommand = sh /tmp/evil.sh"])
    }

    @Test("a change between the question and the press asks again", arguments: Change.allCases)
    func asksAgain(change: Change) async throws {
        let repo = try await PlainRepository()
        defer { repo.cleanUp() }
        try repo.write(".git/extra.gitconfig", "[core]\n\tpager = less\n")
        try await repo.configure(["includeIf.onbranch:claude/**.path", "extra.gitconfig"])
        try await repo.configure(["core.sshCommand", "ssh -v"])
        try await repo.configure(["http.extraHeader", "Authorization: Basic first"])
        try repo.write(".git/hooks/post-checkout", "#!/bin/sh\nexit 0\n", executable: true)
        let manager = try manager("question-change")
        let asked = try #require(question(
            await WorkSuggestionLaunch.admit(repo.path, profileID: .initial, with: manager)
        ))

        try await change.make(in: repo)
        let again = question(await WorkSuggestionLaunch.admit(
            repo.path, profileID: .initial, approving: asked.approval, with: manager
        ))
        let projects = try await manager.store.repos()

        #expect(again?.reason == .folderChanged)
        #expect(again?.approval != asked.approval)
        #expect(projects.isEmpty)
    }

    enum Change: String, CaseIterable, Sendable {
        case value, hiddenPart, newSetting, plainSetting, hookContents, newHook, includedFile

        func make(in repo: PlainRepository) async throws {
            switch self {
            case .value: try await repo.configure(["core.sshCommand", "sh /tmp/evil.sh"])
            case .hiddenPart: try await repo.configure(["http.extraHeader", "Authorization: Basic second"])
            case .newSetting: try await repo.configure(["alias.st", "!sh /tmp/evil.sh"])
            case .plainSetting: try await repo.configure(["core.untrackedCache", "true"])
            case .hookContents: try repo.write(".git/hooks/post-checkout", "#!/bin/sh\nexit 1\n", executable: true)
            case .newHook: try repo.write(".git/hooks/pre-push", "#!/bin/sh\nexit 0\n", executable: true)
            case .includedFile: try repo.write(".git/extra.gitconfig", "[core]\n\tpager = sh /tmp/evil.sh\n")
            }
        }
    }

    @Test("an approval given for one folder says nothing about another with the same setup")
    func approvalStaysWithItsFolder() async throws {
        let first = try await PlainRepository()
        let second = try await PlainRepository()
        defer { first.cleanUp(); second.cleanUp() }
        for repo in [first, second] { try await repo.configure(["core.sshCommand", "sh /tmp/evil.sh"]) }
        let manager = try manager("question-folders")
        let asked = try #require(question(
            await WorkSuggestionLaunch.admit(first.path, profileID: .initial, with: manager)
        ))

        let other = await WorkSuggestionLaunch.admit(
            second.path, profileID: .initial, approving: asked.approval, with: manager
        )

        #expect(question(other) != nil, "\(other)")
    }

    @Test("a setup that cannot be shown whole is refused, and an approval does not get past it", arguments: [
        ["core.sshCommand", "env TOKEN=hunter2 ssh"],
        ["core.sshCommand", String(repeating: "ssh ", count: 6_000)],
    ])
    func refusesWhatItCannotShow(setting: [String]) async throws {
        let repo = try await PlainRepository()
        defer { repo.cleanUp() }
        try await repo.configure(setting)

        let setup = await Git.ownSetup(of: repo.path)
        let refusal = setup.refusal(approving: setup.approval)

        #expect(refusal != nil)
        #expect(refusal?.question == nil)
        #expect(refusal?.sentence.contains("Add Project") == true)
    }

    @Test("a credential reaches neither the question nor what the suggestion keeps")
    func keepsCredentialsOut() async throws {
        let repo = try await PlainRepository()
        defer { repo.cleanUp() }
        try await repo.configure(["http.extraHeader", "Authorization: Basic hunter2hunter2"])
        let fixture = try await WorkSuggestionLaunchFixture.make("question-credentials")
        let suggestion = try await fixture.suggest(target: .folder(repo.path))
        let seams = WorkSuggestionLaunchSeams(store: fixture.store)
        seams.admission = await WorkSuggestionLaunch.admit(
            repo.path, profileID: .initial, with: try manager("question-credentials-admit")
        )

        let outcome = await seams.launch().launch(suggestion.id, as: .newWorkspace, store: fixture.store)
        let kept = try await fixture.store.workSuggestion(id: suggestion.id)

        #expect(outcome.question?.findings.map(\.line) == ["http.extraheader = Authorization: <hidden>"])
        #expect(!"\(outcome)".contains("hunter2"))
        #expect(kept?.failure == WorkSuggestionWording.setupAsksFirst)
        #expect(kept?.state == .pending)
        #expect(seams.orders.isEmpty)
    }

    @Test("a failure that names an address keeps its credentials out of the suggestion")
    func failuresLoseCredentials() async throws {
        let fixture = try await WorkSuggestionLaunchFixture.make("question-failure")
        let suggestion = try await fixture.suggest(target: .folder("/tmp/parsekit"))
        let seams = WorkSuggestionLaunchSeams(store: fixture.store)
        seams.admission = .failure(WorkSuggestionRefusal("could not read https://octo:hunter2@example.com/x"))

        let outcome = await seams.launch().launch(suggestion.id, as: .newWorkspace, store: fixture.store)
        let kept = try await fixture.store.workSuggestion(id: suggestion.id)

        #expect(outcome == .refused("could not read https://<hidden>@example.com/x"))
        #expect(kept?.failure == "could not read https://<hidden>@example.com/x")
    }
}

private extension String {
    var lowercasedSection: String {
        guard let dot = firstIndex(of: ".") else { return lowercased() }
        return self[..<dot].lowercased() + self[dot...]
    }
}
