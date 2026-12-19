import AppKit
import Core
import SwiftUI

#if DEBUG
@MainActor
enum WorkSuggestionCardProbe {
    private static let flag = "--work-suggestion-card-probe"

    static var isRequested: Bool { CommandLine.arguments.contains(flag) }

    static func runAndExit() -> Never {
        NSApplication.shared.setActivationPolicy(.prohibited)
        Task { await run() }
        RunLoop.main.run()
        exit(1)
    }

    private static var directory: String {
        ProbeHarness.text(flag, or: NSTemporaryDirectory() + "unifieddev-work-suggestion-card")
    }

    private static let size = CGSize(width: 680, height: 260)

    private static let suggestion = WorkSuggestion(
        id: WorkSuggestionID("probe"), workspaceID: WorkspaceID("helper"), sessionID: SessionID("chat"),
        title: "Keep the last row of every import",
        why: "The importer in this workspace reads files the parser in the other project truncates.",
        prompt: "Make the parser keep the last row, with a test that fails without the fix.",
        target: .project(RepoID("almanac")), createdAt: Date(timeIntervalSince1970: 1_750_000_000)
    )

    private static let cases: [(name: String, startedByAnAgent: Bool)] = [
        ("agent-started", true),
        ("owner-started", false),
    ]

    private static func run() async {
        do {
            try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        } catch {
            FileHandle.standardError.write(Data("\(directory): \(error)\n".utf8))
            exit(1)
        }
        var written = 0
        for scheme in [ColorScheme.light, .dark] {
            for (name, startedByAnAgent) in cases {
                let context = WorkSuggestionCard.Context(
                    projectName: "almanac", workspaceName: "Helper", workspaceWasStartedByAnAgent: startedByAnAgent
                )
                let card = WorkSuggestionCardBody(
                    suggestion: suggestion, context: context, isPressing: false, onPress: { _ in }, onOpenStarted: {}
                )
                .padding(Metrics.gutter)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Palette.surface)
                .environment(\.controlActiveState, .key)
                let file = "\(directory)/work-suggestion-\(name)-\(scheme == .dark ? "dark" : "light").png"
                guard let drawn = await OffscreenSnapshot.png(of: card, size: size, scheme: scheme, background: Palette.surface)
                else { continue }
                do {
                    try drawn.write(to: URL(filePath: file))
                    written += 1
                } catch {
                    FileHandle.standardError.write(Data("\(file): \(error)\n".utf8))
                }
            }
        }
        FileHandle.standardError.write(Data("wrote \(written) of 4 to \(directory)\n".utf8))
        exit(written == 4 ? 0 : 1)
    }
}
#endif
