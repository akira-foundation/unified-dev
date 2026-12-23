import Foundation
import Testing
@testable import Core

@Suite("Settings writer, a file it cannot change safely", .scratchDirectory)
struct SettingsWriterRefusalTests {
    private func makeRepo(_ files: [String: String]) throws -> String {
        let repo = TestScratch.unique("settings-refusal")
        for (path, text) in files {
            let full = repo + "/" + path
            try FileManager.default.createDirectory(
                atPath: (full as NSString).deletingLastPathComponent, withIntermediateDirectories: true
            )
            try text.write(toFile: full, atomically: true, encoding: .utf8)
        }
        return repo
    }

    private func read(_ repo: String, _ path: String) throws -> String {
        try String(contentsOfFile: repo + "/" + path, encoding: .utf8)
    }

    @Test("a setting saved into a CRLF project file changes its own line and nothing else")
    func savesIntoACRLFFile() throws {
        let original = "# ours\r\n[git]\r\nbranch_prefix = \"old/\" # agreed\r\n\r\n[scripts]\r\nsetup = \"bun install\"\r\n"
        let repo = try makeRepo([".unifieddev/settings.toml": original])

        try SettingsWriter.write(
            [.branchPrefix("new/")], repo: repo, settings: SettingsLoader.load(repo: repo)
        )

        let written = try read(repo, ".unifieddev/settings.toml")
        #expect(Array(written.utf8) == Array(original.replacingOccurrences(of: "old/", with: "new/").utf8))
    }

    @Test("a refused file stops the save before any script or settings file is written")
    func refusalWritesNothing() throws {
        let original = "[[git]]\nremote = { name = \"a\" }\n"
        let repo = try makeRepo([".unifieddev/settings.toml": original])

        let refusal = #expect(throws: SettingsWriteRefusal.self) {
            try SettingsWriter.write(
                [.setupScript("bun install\nbun run build"), .deleteBranchOnArchive(true)],
                repo: repo, settings: SettingsLoader.load(repo: repo)
            )
        }

        #expect(refusal?.readableMessage.contains(".unifieddev/settings.toml") == true)
        #expect(try read(repo, ".unifieddev/settings.toml") == original)
        #expect(!FileManager.default.fileExists(atPath: repo + "/.unifieddev/setup.sh"))
    }

    private func saveRunScripts(
        in original: String, _ change: (inout [RunScript]) -> Void
    ) throws -> (text: String, scripts: [RunScript]) {
        let repo = try makeRepo([".unifieddev/settings.toml": original])
        let settings = SettingsLoader.load(repo: repo)
        var scripts = settings.runScripts
        change(&scripts)
        try SettingsWriter.write([.runScripts(scripts)], repo: repo, settings: settings)
        return (try read(repo, ".unifieddev/settings.toml"), SettingsLoader.load(repo: repo).runScripts)
    }

    @Test("run scripts written inline keep the keys the app does not know")
    func inlineRunScriptsKeepUnknownKeys() throws {
        let saved = try saveRunScripts(
            in: "[scripts]\nrun = { dev = { command = \"x\", custom = 1 }, web = { command = \"y\" } } # ours\n"
        ) { scripts in
            scripts.removeAll { $0.id == "web" }
            scripts[0].command = "z"
        }

        #expect(saved.text.contains("custom = 1"))
        #expect(saved.text.contains("# ours"))
        #expect(saved.scripts.map(\.id) == ["dev"])
        #expect(saved.scripts.map(\.command) == ["z"])
    }

    @Test("saving one run script leaves the others as they were written")
    func otherRunScriptsAreLeftAlone() throws {
        let web = "web = \"y\" # port 3000, ask Ana\n"
        let api = "[scripts.run.api]\ncommand = 'echo \"hi\"' # quoted\n"

        let saved = try saveRunScripts(in: "[scripts.run]\ndev = \"x\"\n" + web + "\n" + api) { scripts in
            for index in scripts.indices where scripts[index].id == "dev" { scripts[index].command = "z" }
        }

        #expect(saved.text.contains(web))
        #expect(saved.text.contains(api))
        #expect(saved.scripts.first { $0.id == "dev" }?.command == "z")
        #expect(saved.scripts.count == 3)
    }

    @Test("a run script whose file is missing survives a save of something else", arguments: [
        "[scripts.run]\nweb = { file = \"w.sh\", port = 3 }\n",
        "[scripts.run]\nweb.file = \"w.sh\"\nweb.port = 3\n",
        "[scripts.run.web]\nfile = 'w.sh' # local\nport = 3\n",
    ])
    func missingScriptFileSurvives(web: String) throws {
        let repo = try makeRepo([".unifieddev/settings.toml": web + "[scripts.run.dev]\ncommand = \"x\"\n"])
        let settings = SettingsLoader.load(repo: repo)
        var draft = RepoSettingsDraft(settings)
        #expect(draft.edits(comparedTo: settings).isEmpty)
        for index in draft.runScripts.indices where draft.runScripts[index].key == "dev" {
            draft.runScripts[index].command = "z"
        }

        try SettingsWriter.write(draft.edits(comparedTo: settings), repo: repo, settings: settings)

        #expect(try read(repo, ".unifieddev/settings.toml") == web + "[scripts.run.dev]\ncommand = \"z\"\n")
        #expect(!FileManager.default.fileExists(atPath: repo + "/w.sh"))
    }

    @Test("renaming a run script whose file is missing keeps the file it names")
    func renamingKeepsTheMissingFile() throws {
        let original = "[scripts.run.web]\nfile = 'w.sh' # local\ncommand = \"fallback\"\n"

        let saved = try saveRunScripts(in: original) { $0[0].name = "Site" }

        #expect(saved.text == original + "name = \"Site\"\n")
    }

    @Test("renaming a run script leaves its command as it was written")
    func renamingKeepsTheCommand() {
        let original = "[scripts.run.web]\ncommand = \'\'\'\necho \"one\"\ntwo\n\'\'\' # both\n"
        var document = SettingsDocument(text: original)
        let before = RunScript(id: "web", name: "Web", command: "echo \"one\"\ntwo\n")
        var after = before.trimmed
        after.name = "Site"

        SettingsWriter.apply(.runScripts([after]), to: &document, runScriptsInFile: [before])

        #expect(document.text == original + "name = \"Site\"\n")
    }

    @Test("a run script whose file is missing can still be removed")
    func missingScriptFileCanBeRemoved() throws {
        let repo = try makeRepo([
            ".unifieddev/settings.toml": "[scripts.run.web]\nfile = \"w.sh\"\n[scripts.run.dev]\ncommand = \"x\"\n",
        ])
        let settings = SettingsLoader.load(repo: repo)
        var draft = RepoSettingsDraft(settings)
        draft.removeRunScript(id: draft.runScripts[0].id)

        try SettingsWriter.write(draft.edits(comparedTo: settings), repo: repo, settings: settings)

        #expect(try read(repo, ".unifieddev/settings.toml") == "[scripts.run.dev]\ncommand = \"x\"\n")
    }

    @Test("editing a run script kept in a file changes that file and not the settings")
    func editingAScriptFileLeavesTheSettings() throws {
        let original = "[scripts.run.web]\nname = \"Web\" # shown\nfile = 'w.sh'\n"
        let repo = try makeRepo([".unifieddev/settings.toml": original, "w.sh": "serve\n"])
        let settings = SettingsLoader.load(repo: repo)
        var draft = RepoSettingsDraft(settings)
        draft.runScripts[0].command = "serve --all"

        try SettingsWriter.write(draft.edits(comparedTo: settings), repo: repo, settings: settings)

        #expect(try read(repo, ".unifieddev/settings.toml") == original)
        #expect(try read(repo, "w.sh") == "serve --all\n")
    }

    @Test("a run script with a missing file is carried over from another settings file")
    func missingScriptFileIsCarriedOver() throws {
        let shared = "[scripts.run.web]\nfile = \"w.sh\"\n[scripts.run.dev]\ncommand = \"x\"\n"
        let repo = try makeRepo([".conductor/settings.toml": shared])
        let settings = SettingsLoader.load(repo: repo)
        var draft = RepoSettingsDraft(settings)
        draft.runScripts[1].command = "z"

        try SettingsWriter.write(draft.edits(comparedTo: settings), repo: repo, settings: settings)

        let reloaded = SettingsLoader.load(repo: repo)
        #expect(reloaded.scriptFiles[.run("web")]?.path == "w.sh")
        #expect(reloaded.runScripts.map(\.command) == ["", "z"])
        #expect(try read(repo, ".conductor/settings.toml") == shared)
    }

    @Test("editing one run script leaves one kept in a file or on several lines as it was")
    func longRunScriptsAreLeftAlone() throws {
        let kept = "[scripts.run.web]\nname = \"Web\" # shown\nfile = 'w.sh'\n"
            + "[scripts.run.api]\ncommand = \'\'\'\none\ntwo\n\'\'\'\n"
        let repo = try makeRepo([
            ".unifieddev/settings.toml": kept + "[scripts.run.dev]\ncommand = \"x\"\n", "w.sh": "serve\n",
        ])
        let settings = SettingsLoader.load(repo: repo)
        var draft = RepoSettingsDraft(settings)
        draft.runScripts[2].command = "z"

        try SettingsWriter.write(draft.edits(comparedTo: settings), repo: repo, settings: settings)

        #expect(try read(repo, ".unifieddev/settings.toml") == kept + "[scripts.run.dev]\ncommand = \"z\"\n")
        #expect(!FileManager.default.fileExists(atPath: repo + "/.unifieddev/run-api.sh"))
    }

    @Test("a run script written as a bare command can be saved")
    func bareCommandIsSaved() throws {
        let saved = try saveRunScripts(in: "[scripts.run]\ndev = \"x\"\n") { $0[0].command = "z" }

        #expect(saved.text == "[scripts.run]\ndev = \"z\"\n")
        #expect(saved.scripts.map(\.command) == ["z"])
    }

    @Test("the global file is refused the same way and stays as it was")
    func globalFileIsRefused() throws {
        let original = "[[git]]\nremote = { name = \"a\" }\n"
        let repo = try makeRepo(["settings.toml": original])

        #expect(throws: SettingsWriteRefusal.self) {
            try GlobalWorkspaceSettings.setArchiveOnMerge(true, in: repo + "/settings.toml")
        }

        #expect(try read(repo, "settings.toml") == original)
    }
}
