import Testing
import Foundation
@testable import Core

@Suite("A branch named after the workspace")
struct BranchFromNameTests {
    private let orchestratorPrompt = "Fala português com o owner. Código, commits e PRs em inglês.\n\nWork on #50."

    @Test("a slug is plain ASCII, whatever the script it was written in", arguments: [
        ("Fala português com o owner. Código", "fala-portugues-com-owner-codigo"),
        ("Corrigir a extração do ficheiro", "corrigir-extracao-do-ficheiro"),
        ("Ligar import GTFS à app", "ligar-import-gtfs-app"),
        ("Größe ändern", "grosse-andern"),
        ("Øresund crossing", "oresund-crossing"),
        ("Ｆｉｘ ｂｕｇ", "fix-bug"),
        ("Исправить баг", "ispravit-bag"),
        ("Пользователь объект", "polzovatel-obekt"),
        ("Ђорђе", "dorde"),
    ])
    func slugIsASCII(prompt: String, expected: String) {
        let slug = Git.slug(from: prompt)
        #expect(slug == expected)
        let isASCII = slug.unicodeScalars.allSatisfy { $0.isASCII }
        #expect(isASCII)
    }

    @Test("a file a prompt names keeps its accents folded too")
    func foldsTheDistinguishingToken() {
        #expect(Git.slug(from: "Rever e limpar todo o código em Módulos/Importação.swift") == "rever-limpar-todo-codigo-em-importacao")
    }

    @Test("a given name decides the branch, not the prompt's first line", arguments: [
        ("#44 Hardening import GTFS", "44-hardening-import-gtfs"),
        ("#46 Acessibilidade", "46-acessibilidade"),
        ("#50 Verificar extração Plan session", "50-verificar-extracao-plan-session"),
        ("#43 Ligar import GTFS à app", "43-ligar-import-gtfs-app"),
        ("#4 Acessibilidade", "4-acessibilidade"),
        ("Workspace", "workspace"),
    ])
    func nameDecides(name: String, expected: String) {
        #expect(Git.branchStem(prompt: orchestratorPrompt, prefix: nil, name: name) == expected)
    }

    @Test("the project's branch prefix still goes in front of a branch made from a name")
    func prefixApplies() {
        #expect(Git.branchStem(prompt: orchestratorPrompt, prefix: "kid", name: "#46 Acessibilidade") == "kid/46-acessibilidade")
    }

    @Test("a branch handed over explicitly wins over the name")
    func explicitBranchWins() {
        #expect(Git.branchStem(prompt: orchestratorPrompt, prefix: "kid", branch: "chosen", name: "#46 Acessibilidade") == "chosen")
    }

    @Test("the namer's branch is refused when it holds no word a branch can carry")
    func namerBranchWithNoWordsIsRefused() {
        #expect(WorkspaceNaming.cleanBranch("🚀✨") == nil)
        #expect(WorkspaceNaming.cleanBranch("feature/Ђорђе") == "dorde")
    }

    @Test("a name with nothing a branch can carry falls back to the prompt")
    func unusableNameFallsBack() {
        #expect(Git.branchStem(prompt: "Fix the flaky test", prefix: nil, name: "🚀✨") == "fix-flaky-test")
    }
}

@Suite("Starting a workspace under a given name", .tags(.git), .scratchDirectory)
struct WorkspaceStartBranchFromNameTests {
    private func makeManager() async throws -> (repo: TempRepo, registered: Repo, manager: WorkspaceManager) {
        let repo = try await TempRepo()
        let manager = WorkspaceManager(store: try makeTestStore("branch-from-name"))
        let registered = try await manager.addRepository(at: repo.path)
        return (repo, registered, manager)
    }

    @Test("two starts sharing a preamble get branches named after their tasks")
    func sharedPreambleStillDistinguishes() async throws {
        let (repo, registered, manager) = try await makeManager()
        defer { repo.cleanUp() }

        let preamble = "Fala português com o owner. Código, commits e PRs em inglês."
        var branches: [String] = []
        for name in ["#44 Hardening import GTFS", "#46 Acessibilidade"] {
            let started = try await manager.start(WorkspaceStartRequest(
                repo: registered, prompt: "\(preamble)\n\nDo \(name).", origin: .user, name: name, opensSession: false
            ))
            branches.append(started.workspace.branch)
        }

        #expect(branches == ["44-hardening-import-gtfs", "46-acessibilidade"])
    }

    @Test("a codename from the namer does not become the branch")
    func placeholderDoesNotNameTheBranch() async throws {
        let (repo, registered, manager) = try await makeManager()
        defer { repo.cleanUp() }

        let started = try await manager.start(
            WorkspaceStartRequest(repo: registered, prompt: "Fix the flaky test", origin: .user, opensSession: false),
            namer: { "Foxglove" }
        )

        #expect(started.workspace.name == "Foxglove")
        #expect(started.workspace.branch == "fix-flaky-test")
    }
}
