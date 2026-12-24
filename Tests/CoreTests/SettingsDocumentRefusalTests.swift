import Foundation
import Testing
@testable import Core

@Suite("Settings document, a change it refuses rather than breaking the file", .scratchDirectory)
struct SettingsDocumentRefusalTests {
    static let path = ["git", "x", "k"]

    @Test("a key that would land in a file it cannot change safely is refused and the file stays as it was", arguments: [
        ("[[git]]\nx = { name = \"a\" }\n", "git as an array of tables"),
        ("[[git.x]]\nname = \"a\"\n", "git.x as an array of tables"),
        ("git = 1\n", "git.x twice"),
        ("[git]\nx = 1\n", "git.x twice"),
        ("[git]\nx = [{ a = 1 }]\n", "git.x twice"),
        ("[git.x]\n[git.x.k]\na = 1\n", "git.x.k twice"),
        ("[git]\r[scripts]\r", "carriage return"),
        ("[git\nx = 1\n", "not valid TOML"),
        ("[[git.x.k.y]]\na = 1\n\n[git.x]\nz = 1\n", "git.x.k twice"),
        ("[git.x]\nk = 1\n[git.x]\nk = 2\n", "git.x.k"),
    ])
    func refuses(text: String, reason: String) {
        var document = SettingsDocument(text: text)

        document.set(.boolean(true), at: Self.path)

        #expect(document.text == text)
        #expect(document.refusal?.description.contains(reason) == true, "\(String(describing: document.refusal))")
    }

    @Test("a refused document writes nothing and names the file")
    func refusedDocumentIsNotWritten() throws {
        let file = TestScratch.unique("settings") + ".toml"
        let text = "[[git]]\nx = { name = \"a\" }\n"
        try text.write(toFile: file, atomically: true, encoding: .utf8)
        var document = SettingsDocument(contentsOf: file)
        document.set(.boolean(true), at: Self.path)

        let refusal = #expect(throws: SettingsWriteRefusal.self) { try document.write(to: file) }

        #expect(refusal?.description.contains(file) == true)
        #expect(try String(contentsOfFile: file, encoding: .utf8) == text)
    }

    @Test("a file that is not UTF-8 is refused, not taken for an empty one")
    func unreadableFileIsNotReplaced() throws {
        let file = TestScratch.unique("settings") + ".toml"
        let bytes = Data([0x61, 0x20, 0x3D, 0x20, 0x22, 0xE9, 0x22, 0x0A])
        try bytes.write(to: URL(fileURLWithPath: file))
        var document = SettingsDocument(contentsOf: file)
        document.set(.boolean(true), at: Self.path)

        #expect(throws: SettingsWriteRefusal.self) { try document.write(to: file) }
        #expect(try Data(contentsOf: URL(fileURLWithPath: file)) == bytes)
    }

    @Test("a byte order mark at the start of the file is kept")
    func byteOrderMarkIsKept() throws {
        let file = TestScratch.unique("settings") + ".toml"
        let mark = Data([0xEF, 0xBB, 0xBF])
        try (mark + Data("[git]\r\narchive_on_merge = true\r\n".utf8)).write(to: URL(fileURLWithPath: file))
        var document = SettingsDocument(contentsOf: file)

        document.set(.boolean(false), at: ["git", "archive_on_merge"])
        try document.write(to: file)

        #expect(try Data(contentsOf: URL(fileURLWithPath: file))
            == mark + Data("[git]\r\narchive_on_merge = false\r\n".utf8))
    }

    @Test("a definition that was already repeated elsewhere does not stop an unrelated change")
    func olderConflictDoesNotBlock() {
        let text = "[scripts]\nsetup = \"a\"\n[scripts]\narchive = \"b\"\n[git]\nk = 1\n"
        var document = SettingsDocument(text: text)

        document.set(.boolean(true), at: ["git", "k"])

        #expect(document.text == text.replacingOccurrences(of: "k = 1", with: "k = true"))
    }

    @Test("a removal that would leave the value there is refused")
    func removalThatLeavesTheValueIsRefused() {
        let text = "[git]\nk = 1\n[git]\nk = 2\n"
        var document = SettingsDocument(text: text)

        document.remove(at: ["git", "k"])

        #expect(document.text == text)
        #expect(document.refusal == .unsafe(["git", "k"]))
    }

    @Test("a removal inside an array of tables or from an invalid file is refused", arguments: [
        ("[[git.k]]\na = 1\n", "git.k as an array of tables"),
        ("[[git]]\n[git.k]\na = 1\n", "git as an array of tables"),
        ("[git\nx = 1\n", "not valid TOML"),
    ])
    func removalIsRefused(text: String, reason: String) {
        var key = SettingsDocument(text: text)
        var table = key

        key.remove(at: ["git", "k"])
        table.removeTable(at: ["git", "k"])

        for document in [key, table] {
            #expect(document.text == text)
            #expect(document.refusal?.description.contains(reason) == true)
        }
    }

    @Test("a table that holds an array of tables is not removed")
    func removingATableOverAnArrayIsRefused() {
        let text = "[scripts.run.dev]\ncommand = \"x\"\n[[scripts.run.dev.steps]]\na = 1\n"
        var document = SettingsDocument(text: text)

        document.removeTable(at: ["scripts", "run", "dev"])

        #expect(document.text == text)
        #expect(document.refusal?.description.contains("written in a form it cannot change") == true)
    }

    @Test("a file reached through a link is written where the link points")
    func linkIsKept() throws {
        let file = TestScratch.unique("settings") + ".toml"
        let link = TestScratch.unique("link") + ".toml"
        try "[git]\nk = false\n".write(toFile: file, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: file)
        var document = SettingsDocument(contentsOf: link)
        document.set(.boolean(true), at: ["git", "k"])

        try document.write(to: link)

        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link) == file)
        #expect(try String(contentsOfFile: file, encoding: .utf8) == "[git]\nk = true\n")
    }

    @Test("removing a key that lives under an array of tables changes nothing and refuses nothing")
    func removeUnderAnArrayIsNothing() {
        let text = "[[git]]\nx = { k = \"a\" }\n"
        var document = SettingsDocument(text: text)

        document.remove(at: Self.path)

        #expect(document.text == text)
        #expect(document.refusal == nil)
    }
}
