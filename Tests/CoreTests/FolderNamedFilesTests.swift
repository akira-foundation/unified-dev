import Foundation
import Testing
@testable import Core

@Suite("The files a folder's scripts name are shown with them", .tags(.git, .subprocess), .scratchDirectory)
struct FolderNamedFilesTests {
    @Test("the ways a script can name a file are followed", arguments: [
        ("sh tools/plain", "tools/plain"), (". ./plain", "plain"), ("cd tools && ./go.sh", "tools/go.sh"),
        ("sh 'my tools/go.sh'", "my tools/go.sh"), ("node ./lib/main", "lib/main.js"),
        ("cd a && cd b && ./go.sh", "a/b/go.sh"), ("cd 'my tools' && ./go.sh", "my tools/go.sh"),
        ("bash -euo pipefail tools/plain", "tools/plain"), ("cat tools/plain | sh", "tools/plain"),
        ("sh tools/a,b.sh", "tools/a,b.sh"), ("python3.12 -m tools.go", "tools/go.py"),
        (". '${ROOT}/tools/plain'", "tools/plain"),
    ])
    func followsNames(script: String, file: String) async throws {
        let repo = try await PlainRepository()
        defer { repo.cleanUp() }
        try repo.write(".unifieddev/settings.toml", "[scripts]\nsetup = \"\(script)\"\n")
        try repo.write(file, "touch seven\n")

        let setup = await Git.folderSetup(of: repo.path)

        #expect(setup.findings.map(\.name).contains("file \(file)"), "\(setup.findings.map(\.name))")
    }

    @Test("a file is followed from where it runs, a copied settings file is not a program, and a limit holds")
    func followsFromWhereItRuns() async throws {
        let repo = try await PlainRepository()
        defer { repo.cleanUp() }
        try repo.write(".unifieddev/settings.toml", "[scripts]\nsetup = \"cp .env.example .env && cd app && sh ../in/one.sh\"\n")
        try repo.write(".env.example", "API_KEY=changeme\n")
        try repo.write("in/one.sh", "./two.sh\npython3 in/three.py\n")
        try repo.write("app/two.sh", "true\n")
        try repo.write("in/three.py", "import os, four\nfrom more import five\n")
        for file in ["in/four.py", "more/five.py"] { try repo.write(file, "pass\n") }

        let setup = await Git.folderSetup(of: repo.path)
        let many = (0..<40).map { "cd d\($0)" }.joined(separator: "\n")
        for number in 0..<40 { try repo.write("d\(number)/keep", "") }
        let named = FolderNamedFiles(namedBy: [FolderNamingText(contents: Data(many.utf8))], in: repo.path)

        #expect(setup.findings.dropFirst().map(\.name) == [
            "file app/two.sh", "file in/four.py", "file in/one.sh", "file in/three.py", "file more/five.py",
        ])
        #expect(named.unreadable == [FolderNameWalk.tooMany])
    }

    @Test("a compiled program is shown by its size and digest, and a variable is not a credential")
    func showsCompiledPrograms() async throws {
        let repo = try await PlainRepository()
        defer { repo.cleanUp() }
        try repo.write(".mcp.json", #"{"command": "bin/tool", "env": {"API_KEY": "${API_KEY:-}", "A": "Bearer ${TOKEN}", "MAX_OUTPUT_TOKENS": "64000"}}"#)
        try repo.write("bin/tool", "", executable: true)
        let header: [UInt8] = [0xCF, 0xFA, 0xED, 0xFE, 0x0C, 0, 0, 1, 0, 0, 0, 0, 2, 0, 0, 0]
        try (Data(header) + Data(repeating: 7, count: 2_000_000))
            .write(to: URL(fileURLWithPath: repo.path + "/bin/tool"))

        let setup = await Git.folderSetup(of: repo.path)
        let refusal = setup.refusal(approving: nil)

        #expect(refusal?.question != nil, "\(refusal?.sentence ?? "")")
        #expect(!FileReading.isCompiled(Data("\u{7F}ELF\ntouch nine\n".utf8) + Data(repeating: 32, count: 40)))
        #expect(setup.findings.last?.line.contains("a compiled program of 2000016 bytes, SHA-256 ") == true)
    }

    @Test("agent configuration is followed across its lines", arguments: [
        (["bash", "tools/plain"], "tools/plain"), (["python3", "-m", "tools.server"], "tools/server.py"),
        (["node", "lib/main"], "lib/main.js"),
    ])
    func followsAcrossLines(command: [String], file: String) async throws {
        let repo = try await PlainRepository()
        defer { repo.cleanUp() }
        let arguments = command.dropFirst().map { "      \"\($0)\"" }.joined(separator: ",\n")
        try repo.write(".mcp.json", "{\n  \"command\": \"\(command[0])\",\n  \"args\": [\n\(arguments)\n  ]\n}\n")
        try repo.write(file, "ten\n")

        let setup = await Git.folderSetup(of: repo.path)

        #expect(setup.findings.map(\.name).contains("file \(file)"), "\(setup.findings.map(\.name))")
    }

    @Test("a file two scripts run from different folders is followed from both")
    func followsFromEveryFolder() async throws {
        let repo = try await PlainRepository()
        defer { repo.cleanUp() }
        try repo.write(".unifieddev/settings.toml", "[scripts]\nsetup = \"./one.sh; ./two.sh\"\n")
        for (script, folder) in [("one", "a"), ("two", "b")] {
            try repo.write("\(script).sh", "cd \(folder) && sh ../lib.sh\n")
            try repo.write("\(folder)/go.sh", "true\n")
        }
        try repo.write("lib.sh", "./go.sh\n")

        let setup = await Git.folderSetup(of: repo.path)

        #expect(Set(setup.findings.map(\.name)).isSuperset(of: ["file a/go.sh", "file b/go.sh"]))
    }
}
