import Foundation
import Testing
@testable import Core

@Suite("The open source packages the About panel thanks")
struct AcknowledgementsTests {
    private static let resolved = Data("""
    {
      "pins" : [
        {
          "identity" : "swiftterm",
          "kind" : "remoteSourceControl",
          "location" : "https://github.com/migueldeicaza/SwiftTerm",
          "state" : { "revision" : "464df5207fc2432e16c9a23abe538187196daf5f", "version" : "1.19.0" }
        },
        {
          "identity" : "highlighterswift",
          "kind" : "remoteSourceControl",
          "location" : "https://github.com/smittytone/HighlighterSwift.git",
          "state" : { "revision" : "fe7aae9c9b31d3b296fd3d2dd575e1a207bb29e0" }
        },
        {
          "identity" : "swift-argument-parser",
          "kind" : "remoteSourceControl",
          "location" : "https://github.com/apple/swift-argument-parser",
          "state" : { "revision" : "6a52f3251125d74daf04fcbd5e6f08a75d074382", "version" : "1.8.2" }
        }
      ],
      "version" : 3
    }
    """.utf8)

    private static let licences = [
        "swiftterm": "MIT License\n\nCopyright (c) Miguel de Icaza\n",
        "highlighterswift": "  BSD 3-Clause  ",
    ]

    private let thanked = Acknowledgements.build(resolved: resolved) { licences[$0] }

    @Test("every pin is thanked once, sorted by name")
    func everyPinInOrder() {
        #expect(thanked.map(\.name) == ["HighlighterSwift", "swift-argument-parser", "SwiftTerm"])
    }

    @Test("the name and page come from where the package was fetched, without .git")
    func nameAndPageFromTheLocation() {
        #expect(thanked.first?.page == URL(string: "https://github.com/smittytone/HighlighterSwift"))
        #expect(thanked.last?.page == URL(string: "https://github.com/migueldeicaza/SwiftTerm"))
    }

    @Test("a pin carries its version, or its short revision when it has none")
    func versionOrRevision() {
        #expect(thanked.map(\.version) == ["fe7aae9", "1.8.2", "1.19.0"])
    }

    @Test("each licence is the text shipped for that identity, trimmed")
    func licenceText() {
        #expect(thanked.last?.licence == "MIT License\n\nCopyright (c) Miguel de Icaza")
        #expect(thanked.first?.licence == "BSD 3-Clause")
    }

    @Test("a package whose licence was not shipped is still thanked")
    func missingLicenceStillThanked() {
        #expect(thanked[1].name == "swift-argument-parser")
        #expect(thanked[1].licence == nil)
    }

    @Test("only a location fetched over https becomes a link, and a blank licence is no licence")
    func onlyHttpsLinksAndNoBlankLicences() {
        let resolved = Data("""
        { "pins" : [
          { "identity" : "local", "location" : "/Users/someone/local", "state" : { "version" : "1.0.0" } },
          { "identity" : "ssh", "location" : "git@github.com:someone/ssh.git", "state" : { "version" : "2.0.0" } }
        ] }
        """.utf8)
        let read = Acknowledgements.build(resolved: resolved) { _ in " \n\t " }

        #expect(read.map(\.name) == ["local", "ssh"])
        #expect(read.allSatisfy { $0.page == nil })
        #expect(read.allSatisfy { $0.licence == nil })
    }

    @Test("a file that is not a Package.resolved thanks nobody")
    func garbageThanksNobody() {
        #expect(Acknowledgements.build(resolved: Data("not json".utf8)) { _ in "x" }.isEmpty)
    }

    @Test("the bundle's copy is read from Package.resolved and one file per identity")
    func readsTheBundleLayout() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let packages = directory.appending(path: Acknowledgements.packagesDirectoryName)
        try FileManager.default.createDirectory(at: packages, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try Self.resolved.write(to: directory.appending(path: Acknowledgements.resolvedFileName))
        try Data("Apache".utf8).write(
            to: packages.appending(path: Acknowledgements.licenceFileName(for: "swift-argument-parser"))
        )

        let read = Acknowledgements.read(from: directory)

        #expect(read.map(\.name) == ["HighlighterSwift", "swift-argument-parser", "SwiftTerm"])
        #expect(read.map(\.licence) == [nil, "Apache", nil])
    }

    @Test("a bundle with no Package.resolved thanks nobody")
    func noResolvedThanksNobody() {
        let missing = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

        #expect(Acknowledgements.read(from: missing).isEmpty)
    }

    @Test("the Package.resolved this repository builds with is read in full")
    func theRealResolvedFile() throws {
        let root = URL(filePath: #filePath).resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let data = try Data(contentsOf: root.appending(path: "Package.resolved"))
        let pins = try #require(
            (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["pins"] as? [Any]
        )

        let thanked = Acknowledgements.build(resolved: data) { _ in nil }

        #expect(!pins.isEmpty)
        #expect(thanked.count == pins.count)
        #expect(thanked.allSatisfy { $0.page?.host == "github.com" && $0.version != nil })
        #expect(thanked.allSatisfy { !$0.name.isEmpty && !$0.name.hasSuffix(".git") })
        #expect(thanked.contains { $0.name == "SwiftTerm" })
    }
}
