import Foundation
import Testing
@testable import Core

@Suite("Settings document, shapes that must come back byte for byte")
struct SettingsDocumentShapeTests {
    static let delete = ["git", "delete_branch_on_archive"]

    static func bytes(_ text: String) -> [UInt8] { Array(text.utf8) }

    static func setting(_ value: TOMLLiteral, at path: [String], in text: String) -> SettingsDocument {
        var document = SettingsDocument(text: text)
        document.set(value, at: path)
        return document
    }

    @Test("a new key in a CRLF file goes under the table that is there, with the file's line ending")
    func addsUnderACRLFTable() {
        let text = "# team\r\n[git]\r\narchive_on_merge = true\r\n\r\n[scripts]\r\nsetup = \"bun install\"\r\n"

        let document = Self.setting(.boolean(true), at: Self.delete, in: text)

        #expect(document.refusal == nil)
        #expect(Self.bytes(document.text) == Self.bytes(text.replacingOccurrences(
            of: "archive_on_merge = true\r\n", with: "archive_on_merge = true\r\ndelete_branch_on_archive = true\r\n"
        )))
    }

    @Test("a key in a CRLF file is replaced in place", arguments: ["", "\r\n"])
    func replacesInACRLFFile(ending: String) {
        let text = "[git]\r\ndelete_branch_on_archive = false" + ending

        let document = Self.setting(.boolean(true), at: Self.delete, in: text)

        #expect(Self.bytes(document.text) == Self.bytes("[git]\r\ndelete_branch_on_archive = true" + ending))
    }

    @Test("a new table in a CRLF file is written with CRLF, and the end of the file stays as it was", arguments: ["", "\r\n"])
    func addsATableToACRLFFile(ending: String) {
        let text = "[scripts]\r\nsetup = \"a\"" + ending

        let document = Self.setting(.boolean(true), at: Self.delete, in: text)

        let expected = "[scripts]\r\nsetup = \"a\"\r\n\r\n[git]\r\ndelete_branch_on_archive = true" + ending
        #expect(Self.bytes(document.text) == Self.bytes(expected))
    }

    @Test("lines with mixed endings each keep their own")
    func keepsMixedEndings() {
        let text = "a = 1\n[git]\r\narchive_on_merge = true\r\nz = 2\r\n"

        let document = Self.setting(.boolean(false), at: ["git", "archive_on_merge"], in: text)

        #expect(Self.bytes(document.text) == Self.bytes("a = 1\n[git]\r\narchive_on_merge = false\r\nz = 2\r\n"))
    }

    @Test("a script written into a CRLF file reads back without carriage returns")
    func scriptInACRLFFileKeepsItsNewlines() throws {
        let document = Self.setting(.string("bun install\nbun \"run\" build"), at: ["scripts", "setup"], in: "[scripts]\r\n")

        #expect(document.refusal == nil)
        #expect(try TOML.parse(document.text)["scripts.setup"]?.stringValue == "bun install\nbun \"run\" build")
        #expect(document.text.replacingOccurrences(of: "\r\n", with: "").contains("\n") == false)
    }

    @Test("an inline table in a CRLF file is opened and nothing is defined twice")
    func opensAnInlineTableInACRLFFile() {
        let document = Self.setting(
            .boolean(true), at: Self.delete, in: "name = \"ada\"\r\ngit = { archive_on_merge = true }\r\n"
        )

        #expect(Self.bytes(document.text) == Self.bytes(
            "name = \"ada\"\r\n\r\n[git]\r\narchive_on_merge = true\r\ndelete_branch_on_archive = true\r\n"
        ))
    }

    @Test("removing a key from a CRLF file takes its line and nothing else")
    func removesFromACRLFFile() {
        var document = SettingsDocument(text: "[git]\r\na = 1\r\narchive_on_merge = true\r\nz = 2\r\n")

        document.remove(at: ["git", "archive_on_merge"])

        #expect(Self.bytes(document.text) == Self.bytes("[git]\r\na = 1\r\nz = 2\r\n"))
    }

    @Test("a quoted key is found by what it says and keeps the way it is written", arguments: [
        (#""say \"hi\"""#, #"say "hi""#),
        (#""a\\b""#, #"a\b"#),
        (#""caf\u00e9""#, "caf\u{e9}"),
        (#"'say "hi"'"#, #"say "hi""#),
        (#""a=b""#, "a=b"),
        (#"'a=b'"#, "a=b"),
        (#""a.b""#, "a.b"),
        (#""a # b""#, "a # b"),
        (#""""#, ""),
    ])
    func findsQuotedKeys(written: String, key: String) {
        let text = "[scripts.run]\n\(written)   = \"old\"  # why\nother = \"kept\"\n"

        let document = Self.setting(.string("new"), at: ["scripts", "run", key], in: text)

        #expect(document.refusal == nil)
        #expect(document.text == text.replacingOccurrences(of: "\"old\"", with: "\"new\""))
    }

    @Test("a quoted part of a table header is found by what it says", arguments: [
        (#""say \"hi\"""#, #"say "hi""#), (#""a=b""#, "a=b"), (#""a]b""#, "a]b"),
    ])
    func findsQuotedHeaders(written: String, key: String) {
        let text = "[scripts.run.\(written)] # mine\ncommand = \"old\"\n"

        let document = Self.setting(.string("new"), at: ["scripts", "run", key, "command"], in: text)

        #expect(document.text == text.replacingOccurrences(of: "\"old\"", with: "\"new\""))
        #expect(document.value(at: ["scripts", "run"])?.tableValue?.keys.sorted() == [key])
    }

    @Test("a new key that needs quoting is written so that it reads back as itself", arguments: [
        #"say "hi""#, #"a\b"#, "a=b", "a.b", "", "caf\u{e9}", "two\nlines",
    ])
    func writesQuotedKeys(key: String) throws {
        let document = Self.setting(.string("x"), at: ["scripts", "run", key, "command"], in: "")

        #expect(document.refusal == nil)
        let run = try #require(try TOML.parse(document.text)["scripts.run"]?.tableValue)
        #expect(run[key]?.tableValue?["command"] == .string("x"))
        #expect(document.text.utf8.allSatisfy { $0 < 0x80 } || key == "caf\u{e9}")
        #expect(document.text.contains(".caf\u{e9}") == false)
    }

    @Test("setting a value leaves the comment after it, its spacing and its key alone")
    func keepsTheCommentAfterAValue() {
        let text = "[git]\n  archive_on_merge   =  false\t# asked by the team\nfiles = [\n  \"a\", # first\n] # end\n"

        var document = Self.setting(.boolean(true), at: ["git", "archive_on_merge"], in: text)
        #expect(document.text == text.replacingOccurrences(of: "false", with: "true"))

        document.set(.strings(["b"]), at: ["git", "files"])
        #expect(document.text.hasSuffix("files = [\"b\"] # end\n"))
    }

    @Test("a value is replaced whole and everything around it stays", arguments: [
        "\"\u{301}# x\"", "[\"\u{301}a\", \"b # c\"]", "false  ", "\"\"\"a \\\"\"\" b\nc\"\"\"",
        "\"\"\"a \"b\"\"\"\"", "\'\'\'it is \'b\'\'\'\'", "\"\"\"a \\  \n  b\"\"\" # why",
    ])
    func replacesTheWholeValue(value: String) {
        let text = "x = nan\n[git]\nk = \(value)\nz = [nan, 1]\n"
        let kept = value.hasSuffix("# why") ? " # why" : String(value.reversed().prefix { $0 == " " })

        let document = Self.setting(.boolean(true), at: ["git", "k"], in: text)

        #expect(document.refusal == nil)
        #expect(Self.bytes(document.text) == Self.bytes("x = nan\n[git]\nk = true\(kept)\nz = [nan, 1]\n"))
    }

    @Test("opening the last line's inline table leaves the endings of the other lines alone", arguments: [
        ("# team\r\ngit = { a = 1 }", "# team\r\n\r\n[git]\r\na = 1\r\nk = true"),
        ("git = { a = 1 }\r\n", "[git]\r\na = 1\r\nk = true\r\n"),
        ("# a\nx = 1\r\ngit = { a = 1 }", "# a\nx = 1\r\n\n[git]\na = 1\nk = true"),
    ])
    func openingTheLastLineKeepsEndings(text: String, expected: String) {
        let document = Self.setting(.boolean(true), at: ["git", "k"], in: text)

        #expect(Self.bytes(document.text) == Self.bytes(expected))
    }

    @Test("removing the last line and adding another keeps the file's line ending")
    func removingThenAddingKeepsTheEnding() {
        var document = SettingsDocument(text: "[scripts]\r\nsetup = \"bun install\"")

        document.remove(at: ["scripts", "setup"])
        document.set(.string("setup.sh"), at: ["scripts", "setup_file"])

        #expect(Self.bytes(document.text) == Self.bytes("[scripts]\r\nsetup_file = \"setup.sh\""))
    }

    @Test("a string that closes on a line starting with a hash is not taken for a comment")
    func stringClosingOnAHashLine() {
        let text = "[scripts]\nsetup = \'\'\'\nbun install\n# done\'\'\'\n[git]\nz = 1\n"

        let document = Self.setting(.string("a"), at: ["scripts", "archive"], in: text)

        #expect(document.text == text.replacingOccurrences(of: "[git]", with: "archive = \"a\"\n[git]"))
    }

    @Test("a new key goes above the comment that introduces the next table")
    func addsAboveTheNextTablesComment() {
        let text = "[git]\nz = 1\n# about z\n\n# Scripts\n[scripts]\na = 1\n"

        let document = Self.setting(.boolean(true), at: ["git", "k"], in: text)

        #expect(document.text == text.replacingOccurrences(of: "# about z\n", with: "# about z\nk = true\n"))
    }

    @Test("a change between two spellings of the same letter is written")
    func writesACanonicallyEqualValue() {
        let document = Self.setting(.string("caf\u{e9}"), at: ["a"], in: "a = \"cafe\u{301}\"\n")

        #expect(Self.bytes(document.text) == Self.bytes("a = \"caf\u{e9}\"\n"))
    }

    @Test("removing a table takes its own tables and leaves the comments after it", arguments: ["\n", "\r\n"])
    func removesATableAndKeepsLaterComments(newline: String) {
        let kept = "# Git rules, do not delete\n# branch_prefix = \"a\"\n[git]\nz = 1\n"
        let text = "[scripts.run.dev]\ncommand = \"x\"\n\n[scripts.run.dev.env]\nA = \"1\"\n\n" + kept
        var document = SettingsDocument(text: text.replacingOccurrences(of: "\n", with: newline))

        document.removeTable(at: ["scripts", "run", "dev"])

        #expect(document.refusal == nil)
        #expect(Self.bytes(document.text) == Self.bytes(kept.replacingOccurrences(of: "\n", with: newline)))
    }

    @Test("removing a table finds it written inline or with dotted keys", arguments: [
        "[scripts.run]\ndev = { command = \"x\" }\nweb = \"y\"\n",
        "[scripts.run]\ndev.command = \"x\"\ndev.name = \"n\"\nweb = \"y\"\n",
    ])
    func removesATableWrittenAnotherWay(text: String) {
        var document = SettingsDocument(text: text)

        document.removeTable(at: ["scripts", "run", "dev"])

        #expect(document.text == "[scripts.run]\nweb = \"y\"\n")
    }
}
